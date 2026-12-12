"""Server trung tam — He thong phat hien te nga (thiet ke v2).

Vai tro (theo tai lieu tom tat do an v2):
  * Nhan canh bao te nga tu node ESP32-C3 qua /api/node/fall. Moi cu te la MOT canh bao;
    cac goi sau (bat dong sau 10 s, tinh trang sau 30 s) duoc ghep vao timeline cua canh bao do.
  * Chup anh tat ca camera tai thoi diem te, dem so nguoi bang YOLO (khong quyet dinh canh bao).
  * Theo doi ket noi node: ping 5 s; qua 15 s khong ping (90 s ngay sau 1 cu te) -> bao mat ket noi.
  * Dong bo canh bao, trang thai node, danh ba khan cap, dia chi IP server len Firebase.
  * Bao mat: dang nhap mat khau -> token co thoi han; token ngan han cho luong camera;
    ma quan tri cho thao tac quan tri; khoa rieng cho node; gioi han CORS.

Chay:  python appv2.py   (cong HTTP 5000, UDP 5005 de node tim server trong mang noi bo)
Bien moi truong: xem README.md trong thu muc nay.
"""
import base64
import functools
import hashlib
import hmac
import json
import os
import re
import secrets
import socket
import threading
import time
from datetime import datetime

from flask import Flask, Response, abort, jsonify, request, send_from_directory
from flask_cors import CORS

import vision
from firebase_sync import FirebaseSync

# =====================================================================
# CAU HINH
# =====================================================================
BASE_DIR = os.path.dirname(os.path.abspath(__file__))
WEB_DIR = os.path.join(BASE_DIR, "web")
DATA_DIR = os.environ.get("DATA_DIR") or os.path.join(BASE_DIR, "data")
ALERT_DIR = os.path.join(DATA_DIR, "alerts")
ALERTS_FILE = os.path.join(DATA_DIR, "alerts.json")
CONTACTS_FILE = os.path.join(DATA_DIR, "contacts.json")
os.makedirs(ALERT_DIR, exist_ok=True)

HTTP_PORT = int(os.environ.get("PORT", "5000"))
UDP_PORT = int(os.environ.get("UDP_PORT", "5005"))
SERVER_PASSWORD = os.environ.get("SERVER_PASSWORD", "")
ADMIN_CODE = os.environ.get("ADMIN_CODE", "")
NODE_KEY = os.environ.get("NODE_KEY", "")
TOKEN_TTL = int(float(os.environ.get("TOKEN_TTL_HOURS", "12")) * 3600)
STREAM_TOKEN_TTL = 120
ALLOWED_ORIGINS = [o.strip() for o in os.environ.get("ALLOWED_ORIGINS", "*").split(",") if o.strip()]
PUBLIC_BASE_URL = os.environ.get("PUBLIC_BASE_URL", "").rstrip("/")
SECRET = (os.environ.get("TOKEN_SECRET") or secrets.token_hex(32)).encode()   # doi moi lan chay neu khong dat

PING_TIMEOUT_SEC = 15          # qua thoi gian nay khong co ping -> node mat ket noi
PING_TIMEOUT_AFTER_FALL = 90   # ngay sau 1 cu te node ban goi dien / nhan SMS
AFTER_FALL_WINDOW = 120
OFFLINE_REWRITE_SEC = 10       # khi mat ket noi, server ghi lai trang thai moi 10 s
STATUS_WRITE_SEC = 10          # khi node con ket noi, cap nhat "con song" len Firebase moi 10 s
MAX_CONTACTS = 3
PHONE_RE = re.compile(r"^\+?\d{9,15}$")

app = Flask(__name__, static_folder=None)
CORS(app, origins=ALLOWED_ORIGINS if ALLOWED_ORIGINS != ["*"] else "*",
     allow_headers=["Content-Type", "Authorization", "X-Admin-Code", "X-Node-Key"])
fb = FirebaseSync().start()


def now_ms():
    return int(time.time() * 1000)


def _load_json(path, default):
    try:
        with open(path, encoding="utf-8") as f:
            return json.load(f)
    except Exception:
        return default


def _save_json(path, data):
    tmp = path + ".tmp"
    with open(tmp, "w", encoding="utf-8") as f:
        json.dump(data, f, ensure_ascii=False, indent=2)
    os.replace(tmp, path)


# =====================================================================
# TOKEN (HMAC-SHA256, khong can thu vien ngoai)
# =====================================================================
def make_token(scope, ttl, **extra):
    body = {"s": scope, "exp": int(time.time()) + ttl, **extra}
    raw = base64.urlsafe_b64encode(json.dumps(body, separators=(",", ":")).encode()).decode().rstrip("=")
    sig = hmac.new(SECRET, raw.encode(), hashlib.sha256).hexdigest()[:32]
    return f"{raw}.{sig}"


def read_token(tok, scope):
    try:
        raw, sig = tok.split(".", 1)
        if not hmac.compare_digest(sig, hmac.new(SECRET, raw.encode(), hashlib.sha256).hexdigest()[:32]):
            return None
        body = json.loads(base64.urlsafe_b64decode(raw + "=" * (-len(raw) % 4)))
        if body.get("s") != scope or body.get("exp", 0) < time.time():
            return None
        return body
    except Exception:
        return None


def _bearer():
    h = request.headers.get("Authorization", "")
    return h[7:].strip() if h.lower().startswith("bearer ") else request.args.get("token", "")


def require_user(fn):
    """Web/app: can token dang nhap (header Authorization: Bearer ... hoac ?token=)."""
    @functools.wraps(fn)
    def wrapper(*a, **k):
        if not SERVER_PASSWORD:              # chua dat mat khau: che do thu nghiem, mo tu do
            return fn(*a, **k)
        if read_token(_bearer(), "user") is None:
            return jsonify(error="Can dang nhap (token het han hoac khong hop le)"), 401
        return fn(*a, **k)
    return wrapper


def require_admin(fn):
    @functools.wraps(fn)
    def wrapper(*a, **k):
        if ADMIN_CODE and not hmac.compare_digest(request.headers.get("X-Admin-Code", ""), ADMIN_CODE):
            return jsonify(error="Can ma quan tri (X-Admin-Code)"), 403
        return fn(*a, **k)
    return require_user(wrapper)


def require_node(fn):
    @functools.wraps(fn)
    def wrapper(*a, **k):
        if NODE_KEY and not hmac.compare_digest(request.headers.get("X-Node-Key", ""), NODE_KEY):
            return jsonify(error="Sai khoa node"), 401
        return fn(*a, **k)
    return wrapper


# =====================================================================
# DANH BA KHAN CAP — Firebase la ban goc, server giu ban sao
# =====================================================================
_contacts_lock = threading.Lock()
_contacts = _load_json(CONTACTS_FILE, {"numbers": [], "ver": 0, "updated": 0, "by": "server"})


def normalize_numbers(nums):
    out = []
    for n in nums or []:
        n = re.sub(r"[\s.\-()]", "", str(n))
        if PHONE_RE.match(n) and n not in out:
            out.append(n)
    return out[:MAX_CONTACTS]


def set_contacts(numbers, by, push=True):
    numbers = normalize_numbers(numbers)
    with _contacts_lock:
        if numbers == _contacts["numbers"]:
            return dict(_contacts)
        _contacts.update(numbers=numbers, ver=_contacts.get("ver", 0) + 1, updated=now_ms(), by=by)
        _save_json(CONTACTS_FILE, _contacts)
        snap = dict(_contacts)
    if push:
        fb.set("system/contacts", snap)
    print(f"[CONTACTS] Cap nhat tu {by}: {numbers}")
    return snap


def _on_firebase_contacts(data):
    if isinstance(data, dict) and isinstance(data.get("numbers"), list):
        set_contacts(data["numbers"], data.get("by") or "firebase", push=False)


# =====================================================================
# CANH BAO TE NGA — gop theo event_id cua node
# =====================================================================
_alerts_lock = threading.Lock()
_alerts = _load_json(ALERTS_FILE, {})          # id -> alert
MAX_ALERTS = 300
STAGE_TEXT = {
    "fall": "Phát hiện té ngã",
    "still": "Bất động sau té (10 giây)",
    "status": "Tình trạng sau 30 giây",
}


def _alert_id(event_id):
    eid = re.sub(r"[^A-Za-z0-9_-]", "_", str(event_id or ""))[:48]
    return eid or "evt_" + datetime.now().strftime("%Y%m%d_%H%M%S")


def _trim_alerts():
    if len(_alerts) > MAX_ALERTS:
        for k in sorted(_alerts, key=lambda k: _alerts[k]["created"])[:len(_alerts) - MAX_ALERTS]:
            _alerts.pop(k, None)


def _capture_images(aid):
    """Chup anh tat ca camera tai thoi diem te (camera chi la 'mat nhin')."""
    files = []
    with vision.cams_lock:
        cams = list(vision.cams.values())
    for cam in cams:
        jpeg = cam.snapshot()
        if not jpeg:
            continue
        name = f"{aid}_{cam.id}.jpg"
        with open(os.path.join(ALERT_DIR, name), "wb") as f:
            f.write(jpeg)
        files.append({"file": name, "cam": cam.id, "camName": cam.cfg["name"]})
    return files


def _fall_summary(a):
    kind = "bất động" if a.get("kind") == "still" else "còn cử động"
    impact = {"strong": "va đập mạnh", "light": "va đập nhẹ"}.get(a.get("impact"), "")
    return ", ".join(x for x in (kind, impact) if x)


def record_fall(payload, via):
    """Nhan 1 goi te nga tu node. Tra ve (alert, la_canh_bao_moi)."""
    aid = _alert_id(payload.get("event_id"))
    stage = payload.get("stage") if payload.get("stage") in STAGE_TEXT else "fall"
    entry = {"ts": now_ms(), "text": STAGE_TEXT[stage]}
    for k in ("kind", "impact", "angle", "standing", "a_min", "a_max"):
        if payload.get(k) is not None:
            entry[k] = payload[k]

    with _alerts_lock:
        a = _alerts.get(aid)
        is_new = a is None
        if is_new:
            a = _alerts[aid] = {
                "id": aid, "type": "fall", "created": now_ms(), "kind": "moving", "impact": "none",
                "timeline": {}, "images": [], "persons": None, "via": via,
                "acknowledged": False, "acknowledgedBy": None, "falseAlarm": False,
            }
        a["timeline"][stage] = entry
        if payload.get("kind") in ("moving", "still"):
            a["kind"] = payload["kind"]
        if stage == "still":
            a["kind"] = "still"
        if payload.get("impact") in ("none", "light", "strong"):
            a["impact"] = payload["impact"]
        if stage == "status":
            a["standing"] = bool(payload.get("standing"))
        a["updated"] = now_ms()
        _trim_alerts()
        _save_json(ALERTS_FILE, _alerts)
        snap = json.loads(json.dumps(a))

    if is_new:
        # chup anh + dem nguoi o luong rieng de tra loi node ngay (node con phai goi dien / SMS)
        threading.Thread(target=_finish_new_alert, args=(aid,), daemon=True).start()
        fb.set(f"system/alerts/{aid}", {**snap, "notified": True})
        fb.push_notification("⚠️ PHÁT HIỆN TÉ NGÃ",
                             f"Lúc {datetime.now():%H:%M:%S} — {_fall_summary(snap)}. Mở app để xem camera.",
                             {"type": "fall", "alertId": aid})
    else:
        fb.update(f"system/alerts/{aid}", {f"timeline/{stage}": entry, "kind": snap["kind"],
                                            "impact": snap["impact"], "updated": snap["updated"],
                                            **({"standing": snap["standing"]} if "standing" in snap else {})})
        if stage == "still":
            fb.push_notification("🚨 Người bệnh BẤT ĐỘNG sau té ngã",
                                 "Đã bất động hơn 10 giây. Kiểm tra ngay!", {"type": "fall", "alertId": aid})
        elif stage == "status" and not snap.get("standing"):
            fb.push_notification("⚠️ Chưa đứng dậy sau 30 giây",
                                 "Người bệnh vẫn chưa đứng thẳng lại.", {"type": "fall", "alertId": aid})
    node_state["last_fall"] = time.time()
    return snap, is_new


def _finish_new_alert(aid):
    images = _capture_images(aid)
    try:
        persons = vision.total_people() if vision.cams else None
    except Exception:
        persons = None
    with _alerts_lock:
        a = _alerts.get(aid)
        if not a:
            return
        a["images"], a["persons"] = images, persons
        _save_json(ALERTS_FILE, _alerts)
    fb.update(f"system/alerts/{aid}", {"images": images, "persons": persons})


def _on_firebase_alerts(data):
    """Canh bao do node ghi THANG len Firebase (khong gap server) -> server luu ban sao khi doc duoc,
    dong thoi dong bo trang thai 'da xu ly' do app/web ghi."""
    if not isinstance(data, dict):
        return
    with _alerts_lock:
        changed = False
        for aid, remote in data.items():
            if not isinstance(remote, dict):
                continue
            local = _alerts.get(aid)
            if local is None:
                _alerts[aid] = {**remote, "id": aid, "timeline": remote.get("timeline") or {},
                                "images": remote.get("images") or []}
                changed = True
            elif remote.get("acknowledged") and not local.get("acknowledged"):
                local.update(acknowledged=True, acknowledgedBy=remote.get("acknowledgedBy"),
                             falseAlarm=bool(remote.get("falseAlarm")))
                changed = True
        if changed:
            _trim_alerts()
            _save_json(ALERTS_FILE, _alerts)


# =====================================================================
# TRANG THAI NODE
# =====================================================================
node_state = {"last_ping": 0.0, "last_fall": 0.0, "online": False, "status": {}, "ip": None,
              "heartbeats": 0, "last_status_write": 0.0, "last_offline_write": 0.0}
_node_lock = threading.Lock()


def _write_node_status(force=False):
    st = node_state
    if not force and time.time() - st["last_status_write"] < STATUS_WRITE_SEC:
        return
    st["last_status_write"] = time.time()
    fb.set("system/node/status", {**st["status"], "via": "server", "net": "wifi",
                                  "ts": now_ms(), "period_s": STATUS_WRITE_SEC})


def node_seen(ip):
    with _node_lock:
        was_online = node_state["online"]
        node_state.update(last_ping=time.time(), online=True, ip=ip)
    if not was_online:
        print(f"[NODE] Node ket noi lai tu {ip}")
        fb.set("system/node/link", {"state": "online", "ts": now_ms(), "ip": ip})
        _write_node_status(force=True)
    else:
        _write_node_status()


def _node_monitor():
    while True:
        time.sleep(1)
        st = node_state
        if not st["last_ping"]:
            continue
        grace = PING_TIMEOUT_AFTER_FALL if time.time() - st["last_fall"] < AFTER_FALL_WINDOW else PING_TIMEOUT_SEC
        silent = time.time() - st["last_ping"]
        if silent <= grace:
            continue
        with _node_lock:
            newly_offline = st["online"]
            st["online"] = False
        if newly_offline or time.time() - st["last_offline_write"] >= OFFLINE_REWRITE_SEC:
            st["last_offline_write"] = time.time()
            fb.set("system/node/link", {"state": "offline", "ts": now_ms(),
                                        "last_seen": int(st["last_ping"] * 1000)})
        if newly_offline:
            print(f"[NODE] Mat ket noi node ({silent:.0f} s khong co ping)")
            fb.push_notification("📴 Node té ngã mất kết nối với Server",
                                 "Node có thể đang gửi qua Wi-Fi/4G trực tiếp. Kiểm tra pin và mạng.",
                                 {"type": "node_offline"}, high=False)


# =====================================================================
# DIA CHI SERVER + UDP TIM SERVER
# =====================================================================
def lan_ip():
    s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
    try:
        s.connect(("8.8.8.8", 80))
        return s.getsockname()[0]
    except Exception:
        return "127.0.0.1"
    finally:
        s.close()


def _publish_server_address():
    last = None
    while True:
        ip = lan_ip()
        if ip != last:
            last = ip
            fb.set("system/server", {"lan_ip": ip, "port": HTTP_PORT, "udp_port": UDP_PORT,
                                     "public_url": PUBLIC_BASE_URL, "updated": now_ms()})
            print(f"[SERVER] Dia chi noi bo: http://{ip}:{HTTP_PORT}")
        time.sleep(60)


def _udp_discovery():
    """Node gui broadcast 'FALLNODE?' toi cong 5005 -> server tra loi 'FALLSERVER <ip> <port>'."""
    try:
        sock = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
        sock.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
        sock.bind(("0.0.0.0", UDP_PORT))
    except OSError as e:
        print(f"[UDP] Khong mo duoc cong {UDP_PORT}: {e}")
        return
    print(f"[UDP] Lang nghe tim server tren cong {UDP_PORT}")
    while True:
        try:
            data, addr = sock.recvfrom(256)
            if data.strip().startswith(b"FALLNODE?"):
                sock.sendto(f"FALLSERVER {lan_ip()} {HTTP_PORT}".encode(), addr)
        except Exception as e:
            print(f"[UDP] {e}")
            time.sleep(1)


# =====================================================================
# ROUTES — giao dien & dang nhap
# =====================================================================
@app.route("/")
def index():
    return send_from_directory(WEB_DIR, "index.html")


@app.route("/config.js")
def config_js():
    return send_from_directory(WEB_DIR, "config.js")


@app.route("/health")
def health():
    with vision.cams_lock:
        n = len(vision.cams)
    return jsonify(ok=True, version="v2", cameras=n, node_online=node_state["online"],
                   auth={"password": bool(SERVER_PASSWORD), "admin_code": bool(ADMIN_CODE),
                         "node_key": bool(NODE_KEY)}, firebase=fb.status())


@app.route("/api/login", methods=["POST"])
def login():
    d = request.get_json(force=True, silent=True) or {}
    if SERVER_PASSWORD and not hmac.compare_digest(str(d.get("password", "")), SERVER_PASSWORD):
        time.sleep(0.5)                       # lam cham do mat khau
        return jsonify(error="Sai mat khau"), 401
    uid = str(d.get("firebase_uid") or "").strip()
    if uid:
        fb.grant_viewer(uid)                  # app: tai khoan Firebase duoc xem du lieu he thong
    return jsonify(token=make_token("user", TOKEN_TTL), expires_in=TOKEN_TTL,
                   firebase_token=None if uid else fb.custom_token("web-viewer"),
                   firebase_enabled=fb.enabled)


@app.route("/api/stream-token")
@require_user
def stream_token():
    return jsonify(token=make_token("stream", STREAM_TOKEN_TTL), expires_in=STREAM_TOKEN_TTL)


# =====================================================================
# ROUTES — node ESP32-C3 (khoa X-Node-Key)
# =====================================================================
@app.route("/api/node/ping", methods=["GET", "POST"])
@require_node
def node_ping():
    node_seen(request.remote_addr)
    with _contacts_lock:
        ver = _contacts.get("ver", 0)
    return jsonify(ok=True, contacts_ver=ver, time=int(time.time()))


@app.route("/api/node/heartbeat", methods=["POST"])
@require_node
def node_heartbeat():
    d = request.get_json(force=True, silent=True) or {}
    st = {k: d[k] for k in ("battery", "rssi", "fw", "uptime", "ssid") if k in d}
    with _node_lock:
        node_state["status"].update(st)
        node_state["heartbeats"] += 1
    node_seen(request.remote_addr)
    _write_node_status(force=True)
    return jsonify(ok=True)


@app.route("/api/node/fall", methods=["POST"])
@require_node
def node_fall():
    d = request.get_json(force=True, silent=True) or {}
    if not d.get("event_id"):
        return jsonify(error="Thieu event_id"), 400
    node_seen(request.remote_addr)
    alert, is_new = record_fall(d, via="server")
    print(f"[FALL] {alert['id']} stage={d.get('stage', 'fall')} kind={alert['kind']} impact={alert['impact']}"
          + (" (MOI)" if is_new else ""))
    return jsonify(ok=True, alert_id=alert["id"], new=is_new)


@app.route("/api/node/contacts", methods=["GET"])
@require_node
def node_contacts_get():
    with _contacts_lock:
        return jsonify(_contacts)


@app.route("/api/node/contacts", methods=["POST"])
@require_node
def node_contacts_set():
    d = request.get_json(force=True, silent=True) or {}
    return jsonify(set_contacts(d.get("numbers"), by="node"))


# =====================================================================
# ROUTES — web / app (token dang nhap)
# =====================================================================
@app.route("/api/alerts")
@require_user
def alerts_list():
    with _alerts_lock:
        items = sorted(_alerts.values(), key=lambda a: a.get("created", 0), reverse=True)
    return jsonify(items[: int(request.args.get("limit", 100))])


@app.route("/api/alerts/<aid>/ack", methods=["POST"])
@require_user
def alert_ack(aid):
    d = request.get_json(force=True, silent=True) or {}
    with _alerts_lock:
        a = _alerts.get(aid)
        if not a:
            return jsonify(error="Khong tim thay canh bao"), 404
        a.update(acknowledged=True, acknowledgedBy=str(d.get("by") or "web")[:60],
                 acknowledgedAt=now_ms(), falseAlarm=bool(d.get("falseAlarm")))
        _save_json(ALERTS_FILE, _alerts)
        snap = dict(a)
    fb.update(f"system/alerts/{aid}", {k: snap[k] for k in ("acknowledged", "acknowledgedBy",
                                                             "acknowledgedAt", "falseAlarm")})
    return jsonify(snap)


@app.route("/api/alerts/<aid>", methods=["DELETE"])
@require_admin
def alert_delete(aid):
    with _alerts_lock:
        a = _alerts.pop(aid, None)
        _save_json(ALERTS_FILE, _alerts)
    for img in (a or {}).get("images", []):
        try:
            os.remove(os.path.join(ALERT_DIR, os.path.basename(img["file"])))
        except OSError:
            pass
    fb.set(f"system/alerts/{aid}", None)
    return jsonify(ok=True)


@app.route("/alerts/<path:filename>")
@require_user
def alert_image(filename):
    return send_from_directory(ALERT_DIR, os.path.basename(filename))


@app.route("/api/node")
@require_user
def node_info():
    st = node_state
    return jsonify(online=st["online"], last_seen=int(st["last_ping"] * 1000) if st["last_ping"] else None,
                   ip=st["ip"], status=st["status"], heartbeats=st["heartbeats"])


@app.route("/api/contacts", methods=["GET"])
@require_user
def contacts_get():
    with _contacts_lock:
        return jsonify(_contacts)


@app.route("/api/contacts", methods=["POST"])
@require_user
def contacts_set():
    d = request.get_json(force=True, silent=True) or {}
    raw = d.get("numbers") or []
    numbers = normalize_numbers(raw)
    if len(numbers) != len([n for n in raw if str(n).strip()]):
        return jsonify(error="So dien thoai phai co tu 9 chu so, toi da 3 so, khong trung nhau"), 400
    return jsonify(set_contacts(numbers, by=str(d.get("by") or "web")[:20]))


@app.route("/api/notify/test", methods=["POST"])
@require_admin
def notify_test():
    if not fb.enabled:
        return jsonify(error="Chua ket noi Firebase", firebase=fb.status()), 400
    fb.push_notification("🔔 Thông báo thử", "Hệ thống cảnh báo té ngã đang hoạt động.", {"type": "test"})
    return jsonify(ok=True)


@app.route("/api/test/fall", methods=["POST"])
@require_admin
def test_fall():
    """Gia lap node bao te (de demo / kiem tra khi chua co mach)."""
    d = request.get_json(force=True, silent=True) or {}
    d.setdefault("event_id", "test_" + datetime.now().strftime("%Y%m%d_%H%M%S"))
    alert, is_new = record_fall(d, via="test")
    return jsonify(ok=True, alert_id=alert["id"], new=is_new)


# =====================================================================
# ROUTES — camera (giu nguyen duong dan cu de app Flutter dung tiep)
# =====================================================================
def get_cam():
    cid = request.args.get("cam")
    with vision.cams_lock:
        cam = vision.cams.get(cid) if cid else next(iter(vision.cams.values()), None)
    if cam is None:
        abort(Response('{"error":"camera not found"}', 404, mimetype="application/json"))
    return cam


@app.route("/cameras")
@require_user
def cameras_list():
    with vision.cams_lock:
        lst = list(vision.cams.values())
    return jsonify([{**c.public(), **c.summary()[0]} for c in lst])


@app.route("/cameras", methods=["POST"])
@require_admin
def cameras_add():
    cfg = vision._norm(request.get_json(force=True, silent=True) or {})
    if not cfg["ip"]:
        return jsonify(error="Thieu dia chi IP"), 400
    with vision.cams_lock:
        vision.cams[cfg["id"]] = vision.Camera(cfg)
        vision.save_cameras()
    return jsonify(id=cfg["id"]), 201


@app.route("/cameras/<cid>", methods=["PUT"])
@require_admin
def cameras_edit(cid):
    with vision.cams_lock:
        old = vision.cams.get(cid)
        if not old:
            return jsonify(error="Khong tim thay camera"), 404
        cfg = vision._norm(request.get_json(force=True, silent=True) or {}, old.cfg)
        if not cfg["ip"]:
            return jsonify(error="Thieu dia chi IP"), 400
        old.stop()
        vision.cams[cid] = vision.Camera(cfg)
        vision.save_cameras()
    return jsonify(id=cid)


@app.route("/cameras/<cid>", methods=["DELETE"])
@require_admin
def cameras_del(cid):
    with vision.cams_lock:
        cam = vision.cams.pop(cid, None)
        if cam:
            cam.stop()
            vision.save_cameras()
    return jsonify(ok=True)


def _stream(cam):
    q = vision.queue.Queue(maxsize=3)
    with cam.clients_lock:
        cam.clients.append(q)
    try:
        while not cam.stop_ev.is_set():
            try:
                jpeg = q.get(timeout=1.0)
            except vision.queue.Empty:
                continue
            yield b"--frame\r\nContent-Type: image/jpeg\r\n\r\n" + jpeg + b"\r\n"
    finally:
        with cam.clients_lock:
            if q in cam.clients:
                cam.clients.remove(q)


@app.route("/video_feed")
def video_feed():
    # Luong camera: token ngan han ?st= (web) hoac token dang nhap ?token= (app)
    if SERVER_PASSWORD and not (read_token(request.args.get("st", ""), "stream")
                                or read_token(_bearer(), "user")):
        return jsonify(error="Can token xem camera"), 401
    resp = Response(_stream(get_cam()), mimetype="multipart/x-mixed-replace; boundary=frame")
    resp.headers.update({"Cache-Control": "no-cache, no-store, must-revalidate", "X-Accel-Buffering": "no"})
    return resp


@app.route("/status")
@require_user
def status():
    s, persons = get_cam().summary()
    s["persons"] = [{"id": p["id"], "bbox": p["bbox"], "fallen": False, "posture": p.get("posture", "Khong ro"),
                     "aspect_ratio": p["aspect"], "torso_angle": p["angle"], "det_conf": p["det_conf"],
                     "keypoints": p["keypoints"], "gid": p.get("gid")} for p in persons]
    return jsonify(s)


@app.route("/global")
@require_user
def global_info():
    if not vision.CFG["global_on"]:
        return jsonify(unique_count=vision.total_people(), people=[])
    return jsonify(vision.gt.snapshot())


@app.route("/reconnect")
@require_user
def reconnect():
    cid = request.args.get("cam")
    with vision.cams_lock:
        targets = [vision.cams[cid]] if cid in vision.cams else list(vision.cams.values())
    for c in targets:
        c.reconnect()
        if not c.ptz_ok:
            threading.Thread(target=c._onvif_connect, daemon=True).start()
    return jsonify(status="reconnecting")


@app.route("/joystick")
@require_user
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
@require_user
def stop_ptz():
    get_cam().ptz_set(0.0, 0.0)
    return "", 204


@app.route("/set_speed")
@require_user
def set_speed():
    cam = get_cam()
    try:
        v = float(request.args.get("value", vision.PTZ_DEFAULT_SPEED))
    except (TypeError, ValueError):
        v = vision.PTZ_DEFAULT_SPEED
    cam.speed = max(0.05, min(v, 1.0))
    return jsonify(speed=cam.speed)


@app.route("/zoom_<action>")
@require_user
def zoom(action):
    cam = get_cam()
    if action not in ("in", "out", "reset"):
        abort(404)
    with cam.lock:
        if action == "reset":
            cam.zoom = 1.0
        elif action == "in":
            cam.zoom = min(round(cam.zoom + vision.ZOOM_STEP, 2), vision.MAX_DIGITAL_ZOOM)
        else:
            cam.zoom = max(round(cam.zoom - vision.ZOOM_STEP, 2), 1.0)
        z = cam.zoom
    return jsonify(zoom=z)


@app.route("/settings")
@require_user
def settings_get():
    return jsonify(vision.CFG)


@app.route("/settings", methods=["POST"])
@require_admin
def settings_set():
    d = request.get_json(force=True, silent=True) or {}
    new = dict(vision.CFG)
    try:
        for k, (lo, hi) in vision.LIMITS.items():
            if k in d:
                new[k] = max(lo, min(hi, float(d[k])))
    except (TypeError, ValueError):
        return jsonify(error="Gia tri khong hop le"), 400
    if "global_on" in d:
        new["global_on"] = bool(d["global_on"])
    vision.CFG.update(new)
    _save_json(vision.SETTINGS_FILE, vision.CFG)
    return jsonify(vision.CFG)


# =====================================================================
# KHOI DONG
# =====================================================================
def start_background():
    if fb.enabled:
        remote = fb.get("system/contacts")
        if isinstance(remote, dict) and remote.get("numbers"):
            set_contacts(remote["numbers"], remote.get("by") or "firebase", push=False)
        elif _contacts["numbers"]:
            fb.set("system/contacts", _contacts)
        fb.listen("system/contacts", _on_firebase_contacts)
        fb.listen("system/alerts", _on_firebase_alerts)
    for fn in (_node_monitor, _publish_server_address, _udp_discovery):
        threading.Thread(target=fn, daemon=True, name=fn.__name__).start()


if __name__ == "__main__":
    for name, val, hint in (("SERVER_PASSWORD", SERVER_PASSWORD, "web/app khong can dang nhap"),
                            ("ADMIN_CODE", ADMIN_CODE, "ai dang nhap duoc cung sua duoc camera"),
                            ("NODE_KEY", NODE_KEY, "thiet bi bat ky gui duoc canh bao gia")):
        if not val:
            print(f"[CANH BAO] Chua dat {name} — {hint}.")
    vision.load_cameras()
    start_background()
    try:
        from waitress import serve
        print(f"[SERVER] waitress tren cong {HTTP_PORT}")
        serve(app, host="0.0.0.0", port=HTTP_PORT, threads=32, channel_timeout=300, cleanup_interval=30)
    except ImportError:
        app.run(host="0.0.0.0", port=HTTP_PORT, threaded=True)
