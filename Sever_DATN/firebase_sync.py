"""Dong bo len Firebase (Realtime Database + Cloud Messaging) bang Admin SDK.

Bat bang bien moi truong:
    FIREBASE_CREDENTIALS  duong dan file service account JSON (Firebase Console -> Project settings
                          -> Service accounts -> Generate new private key). KHONG dua file nay len Git.
    FIREBASE_DB_URL       URL Realtime Database, vd https://<project>-default-rtdb.asia-southeast1.firebasedatabase.app

Khong dat thi server van chay day du bang du lieu cuc bo, chi khong day len Firebase.

Cau truc du lieu (dung chung cho server, node, app, web) — xem docs/firebase.md:
    system/alerts/<id>      canh bao te nga (1 cu te = 1 canh bao, timeline/<stage> la cac moc)
    system/node/status      pin, RSSI, duong ket noi (wifi/4g), ai ghi (server/direct), ts, period_s
    system/node/link        goc nhin cua server: online/offline
    system/contacts         danh ba khan cap (toi da 3 so)
    system/server           dia chi IP noi bo + URL cong khai cua server
    viewers/<uid>           tai khoan duoc xem (server cap khi dang nhap dung mat khau)
"""
import os
import queue
import threading
import time

FCM_TOPIC = "fall_alerts"          # app dang ky topic nay de nhan thong bao ca khi chay nen


class FirebaseSync:
    def __init__(self):
        self.cred_path = os.environ.get("FIREBASE_CREDENTIALS", "").strip()
        self.db_url = os.environ.get("FIREBASE_DB_URL", "").strip()
        self.enabled = False
        self.last_error = None
        self.writes = 0
        self.pushes = 0
        self._q = queue.Queue(maxsize=500)
        self._db = self._messaging = self._auth = None

    # ------------------------------------------------------------------ khoi dong
    def start(self):
        if not (self.cred_path and self.db_url):
            print("[FIREBASE] Chua dat FIREBASE_CREDENTIALS / FIREBASE_DB_URL -> chi luu du lieu tren server.")
            return self
        if not os.path.isfile(self.cred_path):
            self.last_error = f"Khong thay file {self.cred_path}"
            print(f"[FIREBASE] {self.last_error}")
            return self
        try:
            import firebase_admin
            from firebase_admin import credentials, db, messaging, auth
            firebase_admin.initialize_app(credentials.Certificate(self.cred_path), {"databaseURL": self.db_url})
            self._db, self._messaging, self._auth = db, messaging, auth
            self.enabled = True
            threading.Thread(target=self._worker, daemon=True, name="firebase-sync").start()
            print(f"[FIREBASE] Da ket noi {self.db_url}")
        except ImportError:
            self.last_error = "Chua cai firebase-admin (pip install firebase-admin)"
            print(f"[FIREBASE] {self.last_error}")
        except Exception as e:
            self.last_error = str(e)
            print(f"[FIREBASE] Khong khoi tao duoc: {e}")
        return self

    def status(self):
        return {"enabled": self.enabled, "writes": self.writes, "pushes": self.pushes,
                "queue": self._q.qsize(), "last_error": self.last_error}

    # ------------------------------------------------------------------ ghi (bat dong bo)
    def set(self, path, value):
        self._enqueue(("set", path, value))

    def update(self, path, value: dict):
        self._enqueue(("update", path, value))

    def push_notification(self, title, body, data=None, high=True):
        self._enqueue(("fcm", title, body, data or {}, high))

    def _enqueue(self, job):
        if not self.enabled:
            return
        try:
            self._q.put_nowait(job)
        except queue.Full:
            print("[FIREBASE] Hang doi day, bo qua 1 lenh ghi")

    def _worker(self):
        while True:
            job = self._q.get()
            for attempt in range(4):
                try:
                    self._run(job)
                    self.last_error = None
                    break
                except Exception as e:
                    self.last_error = str(e)
                    print(f"[FIREBASE] Loi {job[0]} (lan {attempt + 1}): {e}")
                    time.sleep(1.5 * (attempt + 1))

    def _run(self, job):
        kind = job[0]
        if kind == "set":
            self._db.reference(job[1]).set(job[2])
            self.writes += 1
        elif kind == "update":
            self._db.reference(job[1]).update(job[2])
            self.writes += 1
        elif kind == "fcm":
            _, title, body, data, high = job
            m = self._messaging
            m.send(m.Message(
                topic=FCM_TOPIC,
                notification=m.Notification(title=title, body=body),
                data={k: str(v) for k, v in data.items()},
                android=m.AndroidConfig(
                    priority="high" if high else "normal", ttl=900,
                    notification=m.AndroidNotification(channel_id="fall_alert", sound="default",
                                                       priority="max" if high else "default",
                                                       visibility="public")),
            ))
            self.pushes += 1

    # ------------------------------------------------------------------ doc / quyen (dong bo)
    def get(self, path):
        if not self.enabled:
            return None
        try:
            return self._db.reference(path).get()
        except Exception as e:
            self.last_error = str(e)
            return None

    def listen(self, path, callback):
        """Goi callback(du_lieu_moi_cua_path) moi khi path doi (chay luong rieng cua SDK)."""
        if not self.enabled:
            return

        def _on(event):
            try:
                callback(self._db.reference(path).get())
            except Exception as e:
                print(f"[FIREBASE] listen {path}: {e}")
        try:
            self._db.reference(path).listen(_on)
        except Exception as e:
            print(f"[FIREBASE] Khong lang nghe duoc {path}: {e}")

    def grant_viewer(self, uid):
        """Cho tai khoan Firebase (cua app) quyen doc du lieu he thong."""
        if self.enabled and uid:
            self.set(f"viewers/{uid}", {"granted": int(time.time() * 1000)})

    def custom_token(self, uid="web-viewer"):
        """Token dang nhap Firebase cho giao dien web (web khong co tai khoan Firebase rieng)."""
        if not self.enabled:
            return None
        try:
            self.grant_viewer(uid)
            tok = self._auth.create_custom_token(uid)
            return tok.decode() if isinstance(tok, bytes) else tok
        except Exception as e:
            self.last_error = f"custom token: {e}"
            return None
