"""Khoi Camera: doc RTSP, YOLO-Pose + ByteTrack de NHAN DIEN va DEM NGUOI, Re-ID giua cac camera.

Theo thiet ke v2: camera KHONG quyet dinh canh bao te nga (viec do do node ESP32-C3 lam).
Server chi dung module nay de: phat video MJPEG, dem nguoi, chup anh tai thoi diem node bao te.
"""
import os, time, json, math, queue, uuid, threading
from collections import deque
from datetime import datetime
from urllib.parse import quote, unquote, urlparse

import cv2
import numpy as np
from ultralytics import YOLO

MODEL_PATH = os.environ.get("MODEL_PATH", "yolo26n-pose.pt")   # yolo26n/s/m/l/x-pose.pt
TRACKER_CFG = "bytetrack.yaml"          
CONF_THRES = 0.45
IOU_THRES = 0.5
TARGET_FPS = 15                          
RESIZE_TO = (960, 540)                   

TRACK_TIMEOUT_SEC    = 5.0    # qua thoi gian nay khong thay ID -> xoa khoi bo nho


RTSP_CONNECT_TIMEOUT_SEC = int(os.environ.get("RTSP_CONNECT_TIMEOUT_SEC", "6"))
PTZ_DEFAULT_SPEED = 0.5
MAX_DIGITAL_ZOOM = 4.0
ZOOM_STEP = 0.2
ENCODE_PARAMS = [int(cv2.IMWRITE_JPEG_QUALITY), 78]
FRAME_INTERVAL = 1.0 / TARGET_FPS

BASE_DIR = os.path.dirname(os.path.abspath(__file__))
CAMERAS_FILE = os.environ.get("CAMERAS_FILE") or os.path.join(BASE_DIR, "cameras.json")

os.environ["OPENCV_FFMPEG_CAPTURE_OPTIONS"] = (
    "rtsp_transport;tcp"
    f"|stimeout;{RTSP_CONNECT_TIMEOUT_SEC * 1_000_000}"
    "|fflags;nobuffer"
)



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


def _geometry(bbox, keypoints):
    """Ti le khung (rong/cao) va goc than so voi phuong thang dung — chi de hien thi tu the."""
    x1, y1, x2, y2 = bbox
    aspect = max(x2 - x1, 1) / max(y2 - y1, 1)
    angle = None
    if keypoints is not None:
        sh = _midpoint_if_visible(keypoints[5], keypoints[6])
        hp = _midpoint_if_visible(keypoints[11], keypoints[12])
        if sh and hp:
            angle = _angle_from_vertical(sh, hp)
    return round(aspect, 2), (round(angle, 1) if angle is not None else None)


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
    if aspect >= 1.35 or (angle is not None and angle >= 55):
        return "Nam"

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

            aspect, angle = _geometry(bbox, kp)
            posture = _classify_posture(False, aspect, angle, bbox, kp)

            persons.append({
                "id": tid,
                "bbox": list(bbox),
                "keypoints": kp,
                "fallen": False,                 # camera khong quyet dinh te nga (v2)
                "posture": posture,
                "aspect": aspect,
                "angle": angle,
                "det_conf": round(float(confs[i]), 2) if confs is not None else None,
                "gid": None,
            })

        _finalize(cam, persons, img)

    except Exception as e:
        print(f"[YOLO] Loi khi inference/tracking: {e}")

    return persons


# =====================================================================
# CAI DAT THUAT TOAN — chinh tren web, luu settings.json
# =====================================================================
SETTINGS_FILE = os.environ.get("SETTINGS_FILE") or os.path.join(BASE_DIR, "settings.json")
CFG = {"reid_thresh": 0.30, "max_gap_sec": 30.0, "global_on": True}
LIMITS = {"reid_thresh": (0.05, 1), "max_gap_sec": (1, 600)}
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
    """Sau khi nhan dien 1 frame: gan ID toan cuc (dem 1 nguoi du di qua nhieu camera)."""
    if CFG["global_on"]:
        for p in persons:
            p["emb"] = _embed(img, p, persons)
        gt.update(cam.id, persons, time.time())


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
        self.last_jpeg = None                       # anh moi nhat (co ve khung) de chup luc node bao te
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
                print(f"[{c['name']}] FPS {fps} | Nguoi {len(persons)}")
                last_log = now
            ret, buf = cv2.imencode(".jpg", _draw_overlay(img, persons, fps), ENCODE_PARAMS)
            if ret:
                jpeg = buf.tobytes()
                with self.lock:
                    self.last_jpeg = jpeg
                self._broadcast(jpeg)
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
                "fall_count": 0, "suspect_count": 0}, persons

    def snapshot(self):
        """JPEG moi nhat (<= 3 giay) hoac None neu camera dang mat hinh."""
        with self.lock:
            fresh = self.last_frame_time and time.time() - self.last_frame_time < 3
            return self.last_jpeg if fresh else None

    def public(self):
        d = {k: v for k, v in self.cfg.items() if k != "password"}
        d["has_password"] = bool(self.cfg["password"])
        return d


cams = {}
cams_lock = threading.RLock()


def load_cameras():
    """Nap camera tu cameras.json (hoac bien moi truong lan dau) va khoi dong luong xu ly."""
    with cams_lock:
        for cfg in _load_cfgs():
            cams[cfg["id"]] = Camera(cfg)
        if cams and not os.path.exists(CAMERAS_FILE):
            _save_cfgs()
    return cams


def save_cameras():
    with cams_lock:
        _save_cfgs()


def total_people():
    """So nguoi duy nhat tren tat ca camera (da gop Re-ID)."""
    if CFG["global_on"]:
        return gt.snapshot()["unique_count"]
    with cams_lock:
        return sum(c.summary()[0]["person_count"] for c in cams.values())
