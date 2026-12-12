"""Kiem thu appv2 (khong can camera/YOLO). Chay: python -X utf8 tests/test_appv2.py  (can flask, flask-cors)"""
import os, sys, types, tempfile, threading, time, json
tmp = tempfile.mkdtemp()
os.environ.update(DATA_DIR=tmp, SERVER_PASSWORD="matkhau123", ADMIN_CODE="admin9", NODE_KEY="nodekey1")
sys.path.insert(0, sys.argv[1] if len(sys.argv) > 1 else os.path.join(os.path.dirname(os.path.abspath(__file__)), ".."))

class FakeCam:
    def __init__(s, cid, name): s.id, s.cfg = cid, {"name": name}
    def snapshot(s): return b"\xff\xd8fakejpeg\xff\xd9"
v = types.ModuleType("vision")
v.cams_lock = threading.RLock(); v.cams = {"c1": FakeCam("c1", "Phong khach"), "c2": FakeCam("c2", "Phong ngu")}
v.total_people = lambda: 1
v.CFG = {}; v.LIMITS = {}
sys.modules["vision"] = v
import appv2
c = appv2.app.test_client()
ok = 0
def check(cond, msg):
    global ok
    assert cond, msg
    ok += 1; print("  ✓", msg)

check(c.get("/health").status_code == 200, "health mo cong khai")
check(c.get("/api/alerts").status_code == 401, "chua dang nhap -> 401")
check(c.post("/api/login", json={"password": "sai"}).status_code == 401, "sai mat khau -> 401")
tok = c.post("/api/login", json={"password": "matkhau123"}).get_json()["token"]
H = {"Authorization": "Bearer " + tok}
check(c.get("/api/alerts", headers=H).status_code == 200, "dung token -> 200")
check(c.post("/api/node/ping").status_code == 401, "node thieu khoa -> 401")
N = {"X-Node-Key": "nodekey1"}
r = c.post("/api/node/ping", headers=N).get_json(); check(r["ok"] and appv2.node_state["online"], "ping -> node online")
c.post("/api/node/heartbeat", headers=N, json={"battery": 87, "rssi": -60})
check(appv2.node_state["status"]["battery"] == 87, "heartbeat luu pin")
r = c.post("/api/node/fall", headers=N, json={"event_id": "b1-1", "stage": "fall", "impact": "strong", "kind": "moving"}).get_json()
check(r["new"] and r["alert_id"] == "b1-1", "goi fall dau tien tao canh bao moi")
time.sleep(0.3)
r = c.post("/api/node/fall", headers=N, json={"event_id": "b1-1", "stage": "still"}).get_json()
check(not r["new"], "goi still ghep vao cung canh bao")
c.post("/api/node/fall", headers=N, json={"event_id": "b1-1", "stage": "status", "standing": False})
al = c.get("/api/alerts", headers=H).get_json()
check(len(al) == 1, "chi 1 canh bao cho 1 cu te")
a = al[0]
check(set(a["timeline"]) == {"fall", "still", "status"} and a["kind"] == "still" and a["impact"] == "strong" and a["standing"] is False, "timeline du 3 moc, kind=still")
check(len(a["images"]) == 2 and a["persons"] == 1, "chup anh 2 camera + dem nguoi")
img = a["images"][0]["file"]
check(c.get(f"/alerts/{img}").status_code == 401 and c.get(f"/alerts/{img}?token={tok}").status_code == 200, "anh canh bao can token")
check(c.post("/api/alerts/b1-1/ack", headers=H, json={"by": "web"}).get_json()["acknowledged"], "xac nhan da xu ly")
check(c.post("/api/contacts", headers=H, json={"numbers": ["0901 234 567", "123"]}).status_code == 400, "so < 9 chu so bi tu choi")
r = c.post("/api/contacts", headers=H, json={"numbers": ["0901 234 567", "+84912345678", "0987654321"]}).get_json()
check(r["numbers"] == ["0901234567", "+84912345678", "0987654321"], "chuan hoa danh ba")
check(c.get("/api/node/contacts", headers=N).get_json()["numbers"][0] == "0901234567", "node lay duoc danh ba")
check(c.delete("/api/alerts/b1-1", headers=H).status_code == 403, "xoa canh bao can ma quan tri")
check(c.delete("/api/alerts/b1-1", headers={**H, "X-Admin-Code": "admin9"}).status_code == 200, "xoa voi ma quan tri")
st = c.get("/api/stream-token", headers=H).get_json()["token"]
check(appv2.read_token(st, "stream") and not appv2.read_token(st, "user"), "token camera chi dung cho luong camera")
# mat ket noi: 20 s im lang thuong -> offline; ngay sau te thi cho 90 s
threading.Thread(target=appv2._node_monitor, daemon=True).start()
appv2.node_state.update(online=True, last_ping=time.time() - 20, last_fall=time.time() - 5)
time.sleep(1.5)
check(appv2.node_state["online"], "ngay sau te: 20 s chua coi la mat ket noi (cho 90 s)")
appv2.node_state.update(last_fall=0)
time.sleep(1.5)
check(not appv2.node_state["online"], "20 s khong ping -> mat ket noi")
print(f"\nPASS {ok} kiem tra")
