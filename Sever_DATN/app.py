import os, time, json, math, hmac, queue, uuid, threading, functools
from collections import deque
from datetime import datetime
from urllib.parse import quote, unquote, urlparse

import cv2
import numpy as np
from flask import Flask, Response, request, jsonify, send_from_directory, abort
from flask_cors import CORS
from ultralytics import YOLO

MODEL_PATH = os.environ.get("MODEL_PATH", "yolo26n-pose.pt")   # yolo26n/s/m/l/x-pose.pt
TRACKER_CFG = "bytetrack.yaml"          
CONF_THRES = 0.45
IOU_THRES = 0.5
TARGET_FPS = 15                          
RESIZE_TO = (960, 540)                   

# Nguong phat hien te nga
FALL_ASPECT_RATIO   = 1.35   # bbox.width / bbox.height >= nguong -> nam ngang
FALL_ANGLE_DEG       = 55     # goc than (vai-hong) so voi phuong thang dung >= nguong -> nam
FALL_CONFIRM_FRAMES  = 6     # so frame lien tiep thoa dieu kien moi bao "TE NGA" (chong bao gia)
FALL_RECOVER_FRAMES  = 20     # so frame lien tiep KHONG thoa dieu kien moi go trang thai
TRACK_TIMEOUT_SEC    = 5.0    # qua thoi gian nay khong thay ID -> xoa khoi bo nho


RTSP_CONNECT_TIMEOUT_SEC = int(os.environ.get("RTSP_CONNECT_TIMEOUT_SEC", "6"))
ADMIN_TOKEN = os.environ.get("ADMIN_TOKEN", "")   # neu dat: them/sua/xoa camera phai gui kem ma nay
VEL_WINDOW_SEC = 0.8      # cua so do van toc roi (giay)
FAST_LOOKBACK_SEC = 3.0   # roi nhanh trong vong N giay truoc khi nam
STILL_MOVE_RATIO = 0.35   # dich chuyen > 35% chieu cao nguoi = coi la dang di chuyen
PTZ_DEFAULT_SPEED = 0.5
MAX_DIGITAL_ZOOM = 4.0
ZOOM_STEP = 0.2
ENCODE_PARAMS = [int(cv2.IMWRITE_JPEG_QUALITY), 78]
FRAME_INTERVAL = 1.0 / TARGET_FPS

BASE_DIR = os.path.dirname(os.path.abspath(__file__))
WEB_DIR = os.path.join(BASE_DIR, "web") if os.path.isdir(os.path.join(BASE_DIR, "web")) else BASE_DIR
ALERT_DIR = os.path.join(BASE_DIR, "alerts")
ALERTS_LOG = os.path.join(ALERT_DIR, "alerts.json")
CAMERAS_FILE = os.path.join(BASE_DIR, "cameras.json")
os.makedirs(ALERT_DIR, exist_ok=True)

os.environ["OPENCV_FFMPEG_CAPTURE_OPTIONS"] = (
    "rtsp_transport;tcp"
    f"|stimeout;{RTSP_CONNECT_TIMEOUT_SEC * 1_000_000}"
    "|fflags;nobuffer"
)

app = Flask(__name__, static_folder=None)
CORS(app)


# =====================================================================
# CAU HINH CAMERA — luu trong cameras.json, them/sua/xoa ngay tren web
# =====================================================================
def _norm(d, old=None):
    old = old or {}
    def pick(k, dflt=""):
        v = d.get(k)
        if v is None:
            v = old.get(k, dflt)
        return str(v).strip()
    path = pick("path", "/live/ch00_0") or "/live/ch00_0"
    return {
        "id": old.get("id") or "cam" + uuid.uuid4().hex[:6],
        "name": pick("name") or "Camera",
        "ip": pick("ip"),
        "port": pick("port", "554") or "554",
        "user": pick("user", "admin"),
        "password": str(d.get("password") or "").strip() or old.get("password", ""),
        "path": path if path.startswith("/") else "/" + path,
        "onvif_enabled": bool(d.get("onvif_enabled", old.get("onvif_enabled", True))),
        "onvif_port": int(d.get("onvif_port") or old.get("onvif_port") or 8899),
    }


def rtsp_url(c):
    cred = f"{quote(c['user'], safe='')}:{quote(c['password'], safe='')}@" if c["user"] else ""
    return f"rtsp://{cred}{c['ip']}:{c['port']}{c['path']}"


def _load_cfgs():
    if os.path.exists(CAMERAS_FILE):
        try:
            with open(CAMERAS_FILE, encoding="utf-8") as f:
                return json.load(f)
        except Exception as e:
            print(f"[CFG] Khong doc duoc cameras.json: {e}")
            return []
    env = os.environ   # lan dau chay: tao camera tu bien moi truong cu (neu co)
    extra = {"name": "Camera 1", "onvif_port": env.get("ONVIF_PORT", "8899"),
             "onvif_enabled": env.get("ONVIF_ENABLED", "true").lower() in ("1", "true", "yes")}
    if env.get("RTSP_URL"):
        u = urlparse(env["RTSP_URL"])
        return [_norm({**extra, "ip": u.hostname, "port": u.port or 554, "user": unquote(u.username or ""),
                       "password": unquote(u.password or ""), "path": (u.path or "/") + ("?" + u.query if u.query else "")})]
    if env.get("RTSP_IP"):
        return [_norm({**extra, "ip": env["RTSP_IP"], "port": env.get("RTSP_PORT", "554"),
                       "user": env.get("RTSP_USER", "admin"), "password": env.get("RTSP_PASS", ""),
                       "path": env.get("RTSP_PATH", "/live/ch00_0")})]
    return []


def _save_cfgs():
    tmp = CAMERAS_FILE + ".tmp"
    with open(tmp, "w", encoding="utf-8") as f:
        json.dump([c.cfg for c in cams.values()], f, ensure_ascii=False, indent=2)
    os.replace(tmp, CAMERAS_FILE)


KP_NAMES = [
    "nose", "l_eye", "r_eye", "l_ear", "r_ear",
    "l_shoulder", "r_shoulder", "l_elbow", "r_elbow",
    "l_wrist", "r_wrist", "l_hip", "r_hip",
    "l_knee", "r_knee", "l_ankle", "r_ankle",
]
SKELETON = [
    (5, 6), (5, 7), (7, 9), (6, 8), (8, 10),
    (5, 11), (6, 12), (11, 12),
    (11, 13), (13, 15), (12, 14), (14, 16),
    (0, 5), (0, 6),
]
KP_CONF_MIN = 0.30


def _angle_from_vertical(p_top, p_bottom):
    """Goc (do) cua doan thang p_top->p_bottom so voi phuong thang dung.
    ~0 do = dung thang, ~90 do = nam ngang."""
    dx = p_bottom[0] - p_top[0]
    dy = p_bottom[1] - p_top[1]
    if dx == 0 and dy == 0:
        return None
    return math.degrees(math.atan2(abs(dx), abs(dy) + 1e-6))


def _midpoint_if_visible(a, b):
    if a[2] >= KP_CONF_MIN and b[2] >= KP_CONF_MIN:
        return ((a[0] + b[0]) / 2.0, (a[1] + b[1]) / 2.0)
    return None


def _evaluate_fall(cam, track_id, bbox, keypoints):
    """Tra ve (is_fallen, newly_triggered, aspect, angle, info).
    Nam (tu the) + roi nhanh (van toc hong/dau) + nam bat dong X giay -> moi bao."""
    x1, y1, x2, y2 = bbox
    w, h = max(x2 - x1, 1), max(y2 - y1, 1)
    aspect = w / h
    angle = hip_y = head_y = None
    if keypoints is not None:
        sh = _midpoint_if_visible(keypoints[5], keypoints[6])
        hp = _midpoint_if_visible(keypoints[11], keypoints[12])
        if sh and hp:
            angle = _angle_from_vertical(sh, hp)
        if hp:
            hip_y = hp[1]
        hv = [k[1] for k in keypoints[:5] if k[2] >= KP_CONF_MIN]
        if hv:
            head_y = sum(hv) / len(hv)
    hip_y = (y1 + y2) / 2 if hip_y is None else hip_y
    head_y = y1 if head_y is None else head_y
    cx, cy = (x1 + x2) / 2, (y1 + y2) / 2
    lying = (aspect >= FALL_ASPECT_RATIO) or (angle is not None and angle >= FALL_ANGLE_DEG)
    now = time.time()
    with cam.track_lock:
        st = cam.tracks.setdefault(track_id, {
            "lying": 0, "rec": 0, "fallen": False, "pending": False, "fast": False, "fast_t": -1e9,
            "hist": deque(maxlen=40), "ref_h": h, "anchor": (cx, cy), "still_since": now})
        st["last_seen"] = now
        if not lying:                                   # chieu cao tham chieu luc dung (de chuan hoa van toc)
            st["ref_h"] = max(h, st["ref_h"] * 0.995)
        ref = max(st["ref_h"], 1.0)
        hist = st["hist"]
        hist.append((now, hip_y, head_y))
        vel = 0.0                                       # van toc roi (chieu cao nguoi / giay), duong = di xuong
        old = next((p for p in hist if now - p[0] <= VEL_WINDOW_SEC), None)
        if old is not None and now - old[0] >= 0.3:
            vel = max(hip_y - old[1], head_y - old[2]) / ref / (now - old[0])
        if vel >= CFG["vel_thresh"]:
            st["fast_t"] = now
        if lying:
            st["lying"] += 1
            st["rec"] = 0
        else:
            st["rec"] += 1
            st["lying"] = 0
        newly, left = False, None
        if st["rec"] >= FALL_RECOVER_FRAMES:            # dung day -> huy nghi ngo / go trang thai te nga
            st["fallen"] = st["pending"] = False
        elif not st["fallen"]:
            if not st["pending"] and st["lying"] >= FALL_CONFIRM_FRAMES:
                st.update(pending=True, fast=(now - st["fast_t"]) <= FAST_LOOKBACK_SEC,
                          anchor=(cx, cy), still_since=now)
            if st["pending"]:
                if math.hypot(cx - st["anchor"][0], cy - st["anchor"][1]) / ref > STILL_MOVE_RATIO:
                    st["anchor"], st["still_since"] = (cx, cy), now     # dang di chuyen -> dem lai
                need = CFG["still_sec"] if st["fast"] else CFG["long_lying_sec"]
                if need > 0:
                    left = max(0.0, need - (now - st["still_since"]))
                    if left <= 0:
                        st["fallen"], newly = True, True
        suspect = st["pending"] and st["fast"] and not st["fallen"]
        return st["fallen"], newly, round(aspect, 2), (round(angle, 1) if angle is not None else None), {
            "suspect": suspect, "slow": st["pending"] and not st["fast"] and not st["fallen"],
            "left": round(left, 1) if (left is not None and suspect) else None, "vel": round(vel, 2)}


def _purge_stale_tracks(cam):
    now = time.time()
    with cam.track_lock:
        stale = [tid for tid, st in cam.tracks.items() if now - st.get("last_seen", now) > TRACK_TIMEOUT_SEC]
        for tid in stale:
            del cam.tracks[tid]



def _classify_posture(is_fallen: bool, aspect: float, angle, bbox, keypoints):
    """Phan loai dang nguoi de hien thi chi tiet tren web.
    is_fallen: ket qua da qua debounce (dung de bao dong, giu nguyen).
    Ham nay chi phuc vu HIEN THI, khong anh huong logic canh bao."""
    if is_fallen:
        return "Nam / Te nga"

    if angle is not None and angle >= 35:
        return "Cui / Nghieng nguoi"

    # Uoc luong Ngoi: hong va goi gan nhau theo truc doc (dui gap lai)
    # so voi chieu cao khung — dac trung cua tu the ngoi.
    if keypoints is not None:
        x1, y1, x2, y2 = bbox
        h = max(y2 - y1, 1)
        hip_mid = _midpoint_if_visible(keypoints[11], keypoints[12])
        knee_mid = _midpoint_if_visible(keypoints[13], keypoints[14])
        if hip_mid and knee_mid:
            vertical_gap = abs(knee_mid[1] - hip_mid[1])
            if vertical_gap < 0.28 * h:
                return "Ngoi"

    if angle is None and aspect < 0.9:
 
        return "Dung"

    return "Dung"





_alerts_lock = threading.Lock()
_alerts: deque = deque(maxlen=300)


def _load_alerts():
    global _alerts
    if os.path.exists(ALERTS_LOG):
        try:
            with open(ALERTS_LOG, "r", encoding="utf-8") as f:
                _alerts = deque(json.load(f), maxlen=300)
        except Exception as e:
            print(f"[ALERTS] Khong doc duoc log cu: {e}")


def _save_alerts():
    try:
        with open(ALERTS_LOG, "w", encoding="utf-8") as f:
            json.dump(list(_alerts), f, ensure_ascii=False, indent=2)
    except Exception as e:
        print(f"[ALERTS] Khong ghi duoc log: {e}")


_load_alerts()


def _record_alert(cam, track_id, frame_bgr):
    ts = datetime.now()
    filename = f"fall_{cam.id}_id{track_id}_{ts.strftime('%Y%m%d_%H%M%S')}.jpg"
    cv2.imwrite(os.path.join(ALERT_DIR, filename), frame_bgr, [cv2.IMWRITE_JPEG_QUALITY, 90])
    entry = {"id": int(track_id), "cam": cam.id, "cam_name": cam.cfg["name"],
             "time": ts.strftime("%Y-%m-%d %H:%M:%S"), "filename": filename}
    with _alerts_lock:
        _alerts.appendleft(entry)
        _save_alerts()
    print(f"[ALERT] TE NGA — {cam.cfg['name']} ID {track_id} luc {entry['time']}")
    return entry


def apply_zoom(img, zoom):
    if zoom <= 1.0:
        return img
    h, w = img.shape[:2]
    nw = max(int(w / zoom), 10)
    nh = max(int(h / zoom), 10)
    x1 = (w - nw) // 2
    y1 = (h - nh) // 2
    return cv2.resize(img[y1:y1 + nh, x1:x1 + nw], (w, h))


def _draw_overlay(img, persons, fps):
    for p in persons:
        x1, y1, x2, y2 = p["bbox"]
        color = (0, 0, 255) if p["fallen"] else ((0, 165, 255) if p.get("suspect") else (0, 200, 90))   # BGR: do neu te nga

        cv2.rectangle(img, (x1, y1), (x2, y2), color, 2)

        who = f'G{p["gid"]}' if p.get("gid") else f'ID {p["id"]}'
        label = who + ("  TE NGA!" if p["fallen"] else
                       (f'  Xac nhan {p["suspect_left"]}s' if p.get("suspect") and p.get("suspect_left") is not None
                        else f'  {p.get("posture","")}'))
        (tw, th), _ = cv2.getTextSize(label, cv2.FONT_HERSHEY_SIMPLEX, 0.55, 2)
        ly1 = max(y1 - th - 8, 0)
        cv2.rectangle(img, (x1, ly1), (x1 + tw + 8, ly1 + th + 8), color, -1)
        cv2.putText(img, label, (x1 + 4, ly1 + th + 2), cv2.FONT_HERSHEY_SIMPLEX,
                    0.55, (255, 255, 255), 2, cv2.LINE_AA)

        kpts = p.get("keypoints")
        if kpts:
            for a, b in SKELETON:
                if kpts[a][2] >= KP_CONF_MIN and kpts[b][2] >= KP_CONF_MIN:
                    pa = (int(kpts[a][0]), int(kpts[a][1]))
                    pb = (int(kpts[b][0]), int(kpts[b][1]))
                    cv2.line(img, pa, pb, (255, 180, 0), 2, cv2.LINE_AA)
            for kp in kpts:
                if kp[2] >= KP_CONF_MIN:
                    cv2.circle(img, (int(kp[0]), int(kp[1])), 3, (0, 255, 255), -1, cv2.LINE_AA)

    # HUD goc tren trai
    cv2.putText(img, f"FPS: {fps:.1f}", (10, 24), cv2.FONT_HERSHEY_SIMPLEX, 0.62, (0, 255, 0), 2, cv2.LINE_AA)
    cv2.putText(img, f"Nguoi: {len(persons)}", (10, 48), cv2.FONT_HERSHEY_SIMPLEX, 0.62, (0, 255, 0), 2, cv2.LINE_AA)
    if any(p["fallen"] for p in persons):
        cv2.putText(img, "CANH BAO TE NGA", (10, 74), cv2.FONT_HERSHEY_SIMPLEX, 0.68, (0, 0, 255), 2, cv2.LINE_AA)
    return img


def _run_yolo_track(cam, img):
    """Chay YOLO26-Pose + tracking tren 1 frame, tra ve list persons (dict)."""
    persons = []
    if not cam.model_ok:
        return persons
    try:
        results = cam.model.track(
            img, persist=True, tracker=TRACKER_CFG,
            conf=CONF_THRES, iou=IOU_THRES, verbose=False,
        )
        r = results[0]
        if r.boxes is None or r.boxes.id is None:
            return persons

        ids = r.boxes.id.cpu().numpy().astype(int)
        boxes = r.boxes.xyxy.cpu().numpy().astype(int)
        confs = r.boxes.conf.cpu().numpy() if r.boxes.conf is not None else None

        kpts_xy = r.keypoints.xy.cpu().numpy() if r.keypoints is not None else None
        kpts_conf = (r.keypoints.conf.cpu().numpy()
                     if (r.keypoints is not None and r.keypoints.conf is not None) else None)

        for i, tid in enumerate(ids):
            tid = int(tid)
            bbox = tuple(int(v) for v in boxes[i])

            kp = None
            if kpts_xy is not None:
                n = kpts_xy.shape[1]
                conf_arr = kpts_conf[i] if kpts_conf is not None else np.ones(n)
                kp = [(float(kpts_xy[i][j][0]), float(kpts_xy[i][j][1]), float(conf_arr[j]))
                      for j in range(n)]

            is_fallen, newly, aspect, angle, info = _evaluate_fall(cam, tid, bbox, kp)
            posture = ("Nghi te nga" if info["suspect"] else "Nam (cham)" if info["slow"]
                       else _classify_posture(is_fallen, aspect, angle, bbox, kp))

            persons.append({
                "id": tid,
                "bbox": list(bbox),
                "keypoints": kp,
                "fallen": is_fallen,
                "posture": posture,
                "aspect": aspect,
                "angle": angle,
                "det_conf": round(float(confs[i]), 2) if confs is not None else None,
                "suspect": info["suspect"], "suspect_left": info["left"], "vel": info["vel"],
                "gid": None, "newly": newly,
            })

        _finalize(cam, persons, img)

    except Exception as e:
        print(f"[YOLO] Loi khi inference/tracking: {e}")

    return persons


# =====================================================================
# CAI DAT THUAT TOAN — chinh tren web, luu settings.json
# =====================================================================
SETTINGS_FILE = os.path.join(BASE_DIR, "settings.json")
CFG = {"still_sec": 5.0, "long_lying_sec": 60.0, "vel_thresh": 0.9, "reid_thresh": 0.30,
       "max_gap_sec": 30.0, "global_on": True}
_LIM = {"still_sec": (1, 300), "long_lying_sec": (0, 3600), "vel_thresh": (0.1, 5),
        "reid_thresh": (0.05, 1), "max_gap_sec": (1, 600)}
try:
    with open(SETTINGS_FILE, encoding="utf-8") as _f:
        CFG.update({k: v for k, v in json.load(_f).items() if k in CFG})
except Exception:
    pass


# =====================================================================
# ID TOAN CUC — cung 1 nguoi di qua nhieu camera chi tinh 1 nguoi
# Dac trung = histogram mau HSV cua ao + quan; rang buoc = thoi gian + khong trung camera/cung luc
# =====================================================================
LINK_MIN_FRAMES, LINK_MAX_FRAMES, GID_TTL = 8, 45, 180.0


def _hsv_hist(img, box):
    x1, y1, x2, y2 = (max(int(round(v)), 0) for v in box)
    if x2 - x1 < 4 or y2 - y1 < 4:
        return None
    hsv = cv2.cvtColor(img[y1:y2, x1:x2], cv2.COLOR_BGR2HSV)
    hst = cv2.calcHist([hsv], [0, 1, 2], None, [8, 3, 3], [0, 180, 0, 256, 0, 256]).flatten()
    return np.sqrt(hst / hst.sum()) if hst.sum() > 0 else None


def _embed(img, p, persons):
    """Vector mau ao+quan. Chi lay khi nguoi dung thang, ro, khong bi che; nguoc lai tra None
    (nguoi dang nga/nghi nga bi 'dong bang' dac trung)."""
    kp = p["keypoints"]
    x1, y1, x2, y2 = p["bbox"]
    W = img.shape[1]
    if kp is None or p["fallen"] or p.get("suspect") or p["aspect"] >= 1.0 or y2 - y1 < 80 or x1 < 4 or x2 > W - 4:
        return None
    sh = _midpoint_if_visible(kp[5], kp[6])
    hp = _midpoint_if_visible(kp[11], kp[12])
    if not (sh and hp):
        return None
    for q in persons:                                   # bi nguoi khac che
        if q is not p:
            ix = max(0, min(x2, q["bbox"][2]) - max(x1, q["bbox"][0]))
            iy = max(0, min(y2, q["bbox"][3]) - max(y1, q["bbox"][1]))
            if ix * iy > 0.1 * (x2 - x1) * (y2 - y1):
                return None
    kn = _midpoint_if_visible(kp[13], kp[14])
    ly2 = kn[1] if kn else hp[1] + 0.9 * (hp[1] - sh[1])
    bl, br = x1 + 0.2 * (x2 - x1), x2 - 0.2 * (x2 - x1)
    up = _hsv_hist(img, (bl, sh[1] + 0.1 * (hp[1] - sh[1]), br, hp[1]))
    lo = _hsv_hist(img, (bl, hp[1] + 0.1 * (ly2 - hp[1]), br, ly2))
    if up is None or lo is None:
        return None
    return np.concatenate([up, lo]) / math.sqrt(2)


class GlobalTracker:
    def __init__(self):
        self.lock = threading.RLock()
        self.gs, self.tracks, self.next_id, self._clean_t = {}, {}, 1, 0.0

    def forget_cam(self, cam_id):
        with self.lock:
            for k in [k for k in self.tracks if k[0] == cam_id]:
                del self.tracks[k]
            for g in self.gs.values():
                g["live"].pop(cam_id, None)

    def _touch(self, gid, cam_id, p, now):
        g = self.gs[gid]
        g["last_seen"], g["last_cam"] = now, cam_id
        g["live"][cam_id] = (p["id"], now)
        if p["fallen"]:
            g["fallen"][cam_id] = now
        if p.get("emb") is not None and now - g["last_gal"] > 1.0:
            g["gallery"].append(p["emb"])
            g["last_gal"] = now
        if g["alert_open"] and now - max(g["fallen"].values(), default=0) > 5:
            g["alert_open"] = False

    def _link(self, cam_id, pend, now):
        from scipy.optimize import linear_sum_assignment
        cands = []
        for gid, g in self.gs.items():
            lv = g["live"].get(cam_id)
            if (lv and now - lv[1] < 0.7) or not g["gallery"] or now - g["last_seen"] > CFG["max_gap_sec"]:
                continue        # cung camera dang co track khac mang ID nay / het han / chua co dac trung
            cands.append(gid)
        M = np.full((len(pend), max(len(cands), 1)), 1e6)
        for i, (p, tr) in enumerate(pend):
            if not tr["samples"]:
                continue
            v = np.mean(tr["samples"], axis=0)
            v = v / (np.linalg.norm(v) + 1e-9)
            for j, gid in enumerate(cands):
                g = self.gs[gid]
                d = min(1.0 - float(np.dot(v, e)) for e in g["gallery"])
                gap = max(now - g["last_seen"] - 1.0, 0.0)
                other_live = any(c != cam_id and now - t[1] < 1.0 for c, t in g["live"].items())
                cost = d + 0.15 * gap / CFG["max_gap_sec"]
                if cost <= CFG["reid_thresh"] * (0.8 if other_live else 1.0):   # dang thay o camera khac: chat hon
                    M[i, j] = cost
        match = {}
        if cands:
            for i, j in zip(*linear_sum_assignment(M)):
                if M[i, j] < 1e6:
                    match[i] = cands[j]
        for i, (p, tr) in enumerate(pend):
            if i in match:
                gid = match[i]
                self.gs[gid]["gallery"].extend(tr["samples"][::3][-2:])
            else:                                       # khong chac -> tao ID moi (thieu hon bo sot)
                gid = self.next_id
                self.next_id += 1
                self.gs[gid] = {"id": gid, "gallery": deque(tr["samples"][::3][-4:], maxlen=6), "last_seen": now,
                                "last_cam": cam_id, "live": {}, "fallen": {}, "alert_open": False, "last_gal": now}
            tr["gid"] = gid
            self._touch(gid, cam_id, p, now)

    def update(self, cam_id, persons, now):
        with self.lock:
            pend = []
            for p in persons:
                tr = self.tracks.setdefault((cam_id, p["id"]), {"frames": 0, "samples": [], "gid": None})
                tr["last"] = now
                tr["frames"] += 1
                if p.get("emb") is not None:
                    tr["samples"].append(p["emb"])
                    del tr["samples"][:-8]
                if tr["gid"] is not None and tr["gid"] in self.gs:
                    self._touch(tr["gid"], cam_id, p, now)
                elif (len(tr["samples"]) >= 3 and tr["frames"] >= LINK_MIN_FRAMES) or tr["frames"] >= LINK_MAX_FRAMES:
                    tr["gid"] = None
                    pend.append((p, tr))
            if pend:
                self._link(cam_id, pend, now)
            for p in persons:
                p["gid"] = self.tracks[(cam_id, p["id"])]["gid"]
            if now - self._clean_t > 5:
                self._clean_t = now
                for k in [k for k, t in self.tracks.items() if now - t["last"] > 10]:
                    del self.tracks[k]
                for i in [i for i, g in self.gs.items() if now - g["last_seen"] > GID_TTL]:
                    del self.gs[i]

    def claim_fall(self, gid):
        """Moi nguoi te nga chi 1 canh bao du nhieu camera cung thay."""
        if gid is None:
            return True
        with self.lock:
            g = self.gs.get(gid)
            if g is None or not g["alert_open"]:
                if g is not None:
                    g["alert_open"] = True
                return True
            return False

    def snapshot(self):
        now = time.time()
        with self.lock:
            people = [{"gid": g["id"],
                       "cams": [cams[c].cfg["name"] for c, (_, t) in list(g["live"].items()) if c in cams and now - t < 3.0],
                       "fallen": any(now - t < 3.0 for t in g["fallen"].values())}
                      for g in self.gs.values() if now - g["last_seen"] < 3.0]
            unlinked = sum(1 for t in self.tracks.values() if t["gid"] is None and now - t["last"] < 1.0)
        return {"unique_count": len(people) + unlinked, "unlinked": unlinked, "people": people}


gt = GlobalTracker()


def _finalize(cam, persons, img):
    """Sau khi nhan dien 1 frame: gan ID toan cuc, roi moi ghi canh bao (1 lan / nguoi)."""
    if CFG["global_on"]:
        for p in persons:
            p["emb"] = _embed(img, p, persons)
        gt.update(cam.id, persons, time.time())
    for p in persons:
        if p.pop("newly", False) and gt.claim_fall(p.get("gid") if CFG["global_on"] else None):
            _record_alert(cam, p.get("gid") or p["id"], img.copy())


# =====================================================================
# MOI CAMERA = 1 DOI TUONG RIENG (luong RTSP, model YOLO + tracker, PTZ, zoom)
# =====================================================================
class Camera:
    def __init__(self, cfg):
        self.cfg, self.id = cfg, cfg["id"]
        gt.forget_cam(self.id)
        self.stop_ev = threading.Event()
        self.lock = threading.Lock()
        self.cap_lock, self.cap = threading.Lock(), None
        self.connected, self.last_frame_time = False, 0.0
        self.stamps, self.persons = deque(maxlen=60), []
        self.zoom, self.speed = 1.0, PTZ_DEFAULT_SPEED
        self.model, self.model_ok = None, False     # moi camera 1 model rieng de tracker khong lan ID
        self.tracks, self.track_lock = {}, threading.Lock()
        self.clients, self.clients_lock = [], threading.Lock()
        self.ptz, self.token, self.ptz_ok = None, None, False
        self.vx = self.vy = 0.0
        self.ptz_ev = threading.Event()
        for fn in (self._load_model, self._onvif_connect, self._ptz_worker, self._loop):
            threading.Thread(target=fn, daemon=True, name=f"{self.id}-{fn.__name__}").start()

    def _load_model(self):
        try:
            self.model = YOLO(MODEL_PATH)
            self.model.predict(np.zeros((640, 640, 3), dtype=np.uint8), verbose=False)
            self.model_ok = True
        except Exception as e:
            print(f"[{self.cfg['name']}] Loi nap model: {e}")

    def _onvif_connect(self):
        c = self.cfg
        if not c["onvif_enabled"]:
            return
        try:
            from onvif import ONVIFCamera
            import onvif as _o
            wsdl = os.path.join(os.path.dirname(_o.__file__), "wsdl")
            kw = {"wsdl_dir": wsdl} if os.path.isdir(wsdl) else {}
            cam = ONVIFCamera(c["ip"], c["onvif_port"], c["user"], c["password"], **kw)
            self.ptz = cam.create_ptz_service()
            self.token = cam.create_media_service().GetProfiles()[0].token
            self.ptz_ok = True
            print(f"[{c['name']}] Da ket noi PTZ {c['ip']}:{c['onvif_port']}")
        except ImportError:
            print("[ONVIF] Chua cai onvif-zeep: pip install onvif-zeep")
        except Exception as e:
            print(f"[{c['name']}] Khong ket noi duoc PTZ ({c['ip']}:{c['onvif_port']}): {e}")

    def ptz_set(self, vx, vy):
        self.vx, self.vy = float(vx), float(vy)
        self.ptz_ev.set()

    def _ptz_worker(self):
        sent = (0.0, 0.0)
        while not self.stop_ev.is_set():
            self.ptz_ev.wait(timeout=0.3)
            self.ptz_ev.clear()
            v = (self.vx, self.vy)
            if not self.ptz_ok or v == sent:
                continue
            try:
                if v == (0.0, 0.0):
                    self.ptz.Stop({"ProfileToken": self.token})
                else:
                    req = self.ptz.create_type("ContinuousMove")
                    req.ProfileToken = self.token
                    req.Velocity = {"PanTilt": {"x": v[0], "y": v[1]}}
                    self.ptz.ContinuousMove(req)
                sent = v
            except Exception as e:
                print(f"[{self.cfg['name']}] Loi PTZ: {e}")

    def _broadcast(self, jpeg):
        with self.clients_lock:
            for q in list(self.clients):
                if q.full():
                    try:
                        q.get_nowait()
                    except queue.Empty:
                        pass
                try:
                    q.put_nowait(jpeg)
                except queue.Full:
                    self.clients.remove(q)

    def fps(self):
        with self.lock:
            ts = list(self.stamps)
        return round((len(ts) - 1) / (ts[-1] - ts[0]), 1) if len(ts) >= 2 and ts[-1] > ts[0] else 0.0

    def reconnect(self):
        with self.cap_lock:
            if self.cap:
                self.cap.release()
            self.cap = None

    def stop(self):
        self.stop_ev.set()
        self.ptz_ev.set()
        self.reconnect()
        gt.forget_cam(self.id)

    def _loop(self):
        c, url, n, last_log, was = self.cfg, rtsp_url(self.cfg), 0, 0.0, False
        safe = url.replace(quote(c["password"], safe=""), "****") if c["password"] else url
        while not self.stop_ev.is_set():
            with self.cap_lock:
                need = self.cap is None or not self.cap.isOpened()
            if need:
                self.connected = was = False
                print(f"[{c['name']}] Dang ket noi RTSP: {safe}")
                cap = cv2.VideoCapture(url, cv2.CAP_FFMPEG)
                cap.set(cv2.CAP_PROP_BUFFERSIZE, 1)
                with self.cap_lock:
                    self.cap = cap
                if not cap.isOpened():
                    print(f"[{c['name']}] Khong mo duoc RTSP. Kiem tra IP/port/tai khoan/mat khau/duong dan "
                          "va camera phai cung mang voi may chay app.py.")
                    self.stop_ev.wait(2)
                continue

            have = grabbed = ok = False
            img = None
            with self.cap_lock:                       # xa buffer cu de giam tre
                if self.cap is not None:
                    have = True
                    for _ in range(4):
                        if self.cap.grab():
                            grabbed = True
                        else:
                            break
                    if grabbed:
                        ok, img = self.cap.retrieve()
            if not have:
                continue
            if not grabbed:
                print(f"[{c['name']}] Grab that bai — ket noi lai...")
                self.connected = False
                self.reconnect()
                self.stop_ev.wait(1)
                continue
            if not ok or img is None:
                continue

            t0, now = time.monotonic(), time.time()
            with self.lock:
                self.connected, self.last_frame_time = True, now
                self.stamps.append(now)
                zl = self.zoom
            if not was:
                print(f"[{c['name']}] Da nhan frame dau tien.")
                was = True
            img = apply_zoom(img, zl)
            if RESIZE_TO:
                img = cv2.resize(img, RESIZE_TO, interpolation=cv2.INTER_LINEAR)
            persons = _run_yolo_track(self, img)
            with self.lock:
                self.persons = persons
            fps = self.fps()
            if now - last_log >= 10:
                print(f"[{c['name']}] FPS {fps} | Nguoi {len(persons)} | Te nga {sum(p['fallen'] for p in persons)}")
                last_log = now
            ret, buf = cv2.imencode(".jpg", _draw_overlay(img, persons, fps), ENCODE_PARAMS)
            if ret:
                self._broadcast(buf.tobytes())
            n += 1
            if n % 30 == 0:
                _purge_stale_tracks(self)
            self.stop_ev.wait(max(0.0, FRAME_INTERVAL - (time.monotonic() - t0)))
        self.reconnect()

    def summary(self):
        fps = self.fps()
        with self.lock:
            age = (time.time() - self.last_frame_time) if self.last_frame_time else None
            persons, zoom, speed, conn = list(self.persons), self.zoom, self.speed, self.connected
        return {"id": self.id, "name": self.cfg["name"], "online": bool(conn and age is not None and age < 3),
                "model_ok": self.model_ok, "ptz_ok": self.ptz_ok, "zoom": zoom, "speed": speed, "fps": fps,
                "frame_age_ms": round(age * 1000) if age else None, "person_count": len(persons),
                "fall_count": sum(1 for p in persons if p["fallen"]),
                "suspect_count": sum(1 for p in persons if p.get("suspect"))}, persons

    def public(self):
        d = {k: v for k, v in self.cfg.items() if k != "password"}
        d["has_password"] = bool(self.cfg["password"])
        return d


cams = {}
cams_lock = threading.RLock()


# =====================================================================
# ROUTES
# =====================================================================
def get_cam():
    cid = request.args.get("cam")
    with cams_lock:
        cam = cams.get(cid) if cid else next(iter(cams.values()), None)
    if cam is None:
        abort(Response('{"error":"camera not found"}', 404, mimetype="application/json"))
    return cam


def admin(fn):
    @functools.wraps(fn)
    def wrapper(*a, **k):
        if ADMIN_TOKEN and not hmac.compare_digest(request.headers.get("X-Admin-Token", ""), ADMIN_TOKEN):
            return jsonify(error="Can ma quan tri (ADMIN_TOKEN) de chinh sua camera"), 401
        return fn(*a, **k)
    return wrapper


@app.route("/")
def index():
    return send_from_directory(WEB_DIR, "index.html")


@app.route("/config.js")
def config_js():
    return send_from_directory(WEB_DIR, "config.js")


@app.route("/cameras")
def cameras_list():
    with cams_lock:
        lst = list(cams.values())
    return jsonify([{**c.public(), **c.summary()[0]} for c in lst])


@app.route("/cameras", methods=["POST"])
@admin
def cameras_add():
    try:
        cfg = _norm(request.get_json(force=True) or {})
    except (ValueError, TypeError):
        return jsonify(error="Du lieu khong hop le"), 400
    if not cfg["ip"]:
        return jsonify(error="Thieu dia chi IP"), 400
    with cams_lock:
        cams[cfg["id"]] = Camera(cfg)
        _save_cfgs()
    return jsonify(id=cfg["id"]), 201


@app.route("/cameras/<cid>", methods=["PUT"])
@admin
def cameras_edit(cid):
    with cams_lock:
        old = cams.get(cid)
        if not old:
            return jsonify(error="Khong tim thay camera"), 404
        try:
            cfg = _norm(request.get_json(force=True) or {}, old.cfg)
        except (ValueError, TypeError):
            return jsonify(error="Du lieu khong hop le"), 400
        if not cfg["ip"]:
            return jsonify(error="Thieu dia chi IP"), 400
        old.stop()
        cams[cid] = Camera(cfg)
        _save_cfgs()
    return jsonify(id=cid)


@app.route("/cameras/<cid>", methods=["DELETE"])
@admin
def cameras_del(cid):
    with cams_lock:
        cam = cams.pop(cid, None)
        if cam:
            cam.stop()
            _save_cfgs()
    return jsonify(status="ok")


def generate(cam):
    q = queue.Queue(maxsize=3)
    with cam.clients_lock:
        cam.clients.append(q)
    try:
        while not cam.stop_ev.is_set():
            try:
                jpeg = q.get(timeout=1.0)
            except queue.Empty:
                continue
            yield (b"--frame\r\nContent-Type: image/jpeg\r\n\r\n" + jpeg + b"\r\n")
    finally:
        with cam.clients_lock:
            if q in cam.clients:
                cam.clients.remove(q)


@app.route("/video_feed")
def video_feed():
    resp = Response(generate(get_cam()), mimetype="multipart/x-mixed-replace; boundary=frame")
    resp.headers["Cache-Control"] = "no-cache, no-store, must-revalidate"
    resp.headers["Pragma"] = "no-cache"
    resp.headers["X-Accel-Buffering"] = "no"
    return resp


@app.route("/status")
def status():
    s, persons = get_cam().summary()
    s["persons"] = [{"id": p["id"], "bbox": p["bbox"], "fallen": p["fallen"], "posture": p.get("posture", "Khong ro"),
                     "aspect_ratio": p["aspect"], "torso_angle": p["angle"], "det_conf": p["det_conf"],
                     "keypoints": p["keypoints"], "gid": p.get("gid"), "suspect": p.get("suspect", False),
                     "suspect_left": p.get("suspect_left"), "vel": p.get("vel", 0)} for p in persons]
    return jsonify(s)


@app.route("/reconnect")
def reconnect():
    cid = request.args.get("cam")
    with cams_lock:
        targets = [cams[cid]] if cid in cams else list(cams.values())
    for c in targets:
        c.reconnect()
        if not c.ptz_ok:
            threading.Thread(target=c._onvif_connect, daemon=True).start()
    return jsonify(status="reconnecting")


@app.route("/joystick")
def joystick():
    cam = get_cam()
    try:
        x = max(-1.0, min(1.0, float(request.args.get("x", 0))))
        y = max(-1.0, min(1.0, float(request.args.get("y", 0))))
    except (TypeError, ValueError):
        x = y = 0.0
    cam.ptz_set(x * cam.speed, y * cam.speed)
    return "", 204


@app.route("/stop")
def stop_ptz():
    get_cam().ptz_set(0.0, 0.0)
    return "", 204


@app.route("/set_speed")
def set_speed():
    cam = get_cam()
    try:
        v = float(request.args.get("value", PTZ_DEFAULT_SPEED))
    except (TypeError, ValueError):
        v = PTZ_DEFAULT_SPEED
    cam.speed = max(0.05, min(v, 1.0))
    return jsonify({"speed": cam.speed})


@app.route("/zoom_<action>")
def zoom(action):
    cam = get_cam()
    if action not in ("in", "out", "reset"):
        abort(404)
    with cam.lock:
        if action == "reset":
            cam.zoom = 1.0
        elif action == "in":
            cam.zoom = min(round(cam.zoom + ZOOM_STEP, 2), MAX_DIGITAL_ZOOM)
        else:
            cam.zoom = max(round(cam.zoom - ZOOM_STEP, 2), 1.0)
        z = cam.zoom
    return jsonify({"zoom": z})


@app.route("/alerts")
def list_alerts():
    cid = request.args.get("cam")
    with _alerts_lock:
        return jsonify([a for a in _alerts if not cid or a.get("cam") == cid])


@app.route("/alerts/<path:filename>")
def get_alert_image(filename):
    return send_from_directory(ALERT_DIR, filename)


@app.route("/alerts/<path:filename>/delete", methods=["DELETE"])
def delete_alert(filename):
    global _alerts
    if os.path.basename(filename) != filename:
        abort(400)
    path = os.path.join(ALERT_DIR, filename)
    if os.path.exists(path):
        os.remove(path)
    with _alerts_lock:
        _alerts = deque([a for a in _alerts if a["filename"] != filename], maxlen=300)
        _save_alerts()
    return jsonify({"status": "ok"})


@app.route("/global")
def global_info():
    if not CFG["global_on"]:
        with cams_lock:
            n = sum(c.summary()[0]["person_count"] for c in cams.values())
        return jsonify(unique_count=n, people=[])
    return jsonify(gt.snapshot())


@app.route("/settings")
def settings_get():
    return jsonify(CFG)


@app.route("/settings", methods=["POST"])
@admin
def settings_set():
    d = request.get_json(force=True, silent=True) or {}
    new = dict(CFG)
    try:
        for k, (lo, hi) in _LIM.items():
            if k in d:
                new[k] = max(lo, min(hi, float(d[k])))
    except (TypeError, ValueError):
        return jsonify(error="Gia tri khong hop le"), 400
    if "global_on" in d:
        new["global_on"] = bool(d["global_on"])
    CFG.update(new)
    with open(SETTINGS_FILE, "w", encoding="utf-8") as f:
        json.dump(CFG, f, indent=2)
    return jsonify(CFG)


for _cfg in _load_cfgs():
    cams[_cfg["id"]] = Camera(_cfg)
if cams and not os.path.exists(CAMERAS_FILE):
    _save_cfgs()

if __name__ == "__main__":
    if not ADMIN_TOKEN:
        print("[CANH BAO] Chua dat ADMIN_TOKEN — ai truy cap duoc URL deu them/sua/xoa duoc camera.")
    try:
        from waitress import serve
        print("[SERVER] Chay voi waitress tren port 5000...")
        serve(app, host="0.0.0.0", port=5000, threads=32, channel_timeout=300, cleanup_interval=30)
    except ImportError:
        print("[SERVER] waitress chua cai — chay Flask dev server (pip install waitress de on dinh hon)")
        app.run(host="0.0.0.0", port=5000, threaded=True)
