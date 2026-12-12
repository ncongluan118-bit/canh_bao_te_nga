# Server tại nhà — `appv2.py`

Nhận cảnh báo té ngã từ node ESP32-C3, gộp thành **một cảnh báo có dòng thời gian**
(`fall` → `still` → `status`), chụp ảnh **2 camera** lúc té, dùng YOLO **đếm người**, theo dõi node
mất kết nối và đồng bộ tất cả lên Firebase. Camera **không** quyết định té ngã.

| File | Vai trò |
|---|---|
| `appv2.py` | Flask: API node, cảnh báo, danh bạ, đăng nhập, camera; UDP để node tìm Server |
| `vision.py` | Camera RTSP/ONVIF, YOLO26-Pose + ByteTrack + Re-ID: chỉ đếm người, chụp ảnh |
| `firebase_sync.py` | Ghi Firebase, nghe thay đổi, gửi FCM (hàng đợi, không chặn luồng chính) |
| `web/` | Web giám sát (`index.html`, `config.js`, `vercel.json`) |
| `tests/test_appv2.py` | Kiểm thử API (không cần camera, YOLO hay Firebase) |

## Cài đặt

```powershell
cd H:\DoAn\Sever_DATN
python -m venv .venv
.venv\Scripts\pip install -r requirements.txt
```

Model `yolo26n-pose.pt` để cùng thư mục (hoặc đặt `MODEL_PATH`).

## Camera — `cameras.json`

File này chứa mật khẩu camera, đã bị `.gitignore` chặn — **không commit**. Có thể thêm camera trên web
(cần mã quản trị) thay vì sửa tay:

```json
[{"id": "cam1", "name": "Phòng khách", "ip": "192.168.1.10", "port": "554",
  "user": "<user>", "password": "<password>", "path": "/live/ch00_0",
  "onvif_enabled": true, "onvif_port": 8899}]
```

## Biến môi trường

| Biến | Mặc định | Ý nghĩa |
|---|---|---|
| `SERVER_PASSWORD` | (trống = không khoá) | Mật khẩu đăng nhập web/app |
| `ADMIN_CODE` | (trống) | Mã quản trị: thêm/xoá camera, xoá cảnh báo, giả lập té ngã |
| `NODE_KEY` | (trống) | Khoá node, trùng `NODE_KEY` trong `config.h` |
| `TOKEN_SECRET` | ngẫu nhiên mỗi lần chạy | Đặt cố định để token còn hiệu lực sau khi khởi động lại |
| `TOKEN_TTL_HOURS` | `12` | Thời hạn token đăng nhập |
| `ALLOWED_ORIGINS` | `*` | CORS, ví dụ `https://<web>.vercel.app` |
| `PUBLIC_BASE_URL` | (trống) | URL Cloudflare, ghi lên Firebase `system/server` để app/web tìm |
| `FIREBASE_CREDENTIALS` | (trống = tắt Firebase) | Đường dẫn file service account JSON (để ngoài repo) |
| `FIREBASE_DB_URL` | (trống) | `https://<project>-default-rtdb.<region>.firebasedatabase.app` |
| `PORT` / `UDP_PORT` | `5000` / `5005` | Cổng HTTP / cổng UDP để node tìm Server |
| `DATA_DIR` | `Sever_DATN/data` | Nơi lưu ảnh, `alerts.json`, `contacts.json` |

## Chạy

```powershell
$env:SERVER_PASSWORD="..."; $env:ADMIN_CODE="..."; $env:NODE_KEY="..."
$env:FIREBASE_CREDENTIALS="H:\keys\service-account.json"; $env:FIREBASE_DB_URL="https://..."
.venv\Scripts\python appv2.py
```

Mở `http://localhost:5000` để xem web. Đưa ra Internet bằng Cloudflare Tunnel (terminal thứ hai):

```powershell
.\cloudflared.exe tunnel --url http://localhost:5000
```

Bản Vercel: deploy thư mục `Sever_DATN` (dùng `web/vercel.json`), rồi mở `https://<web>.vercel.app/?api_base=<URL tunnel>`
hoặc đặt `window.API_BASE` trong `web/config.js`.

## API chính

| Phương thức & đường dẫn | Ai gọi | Mô tả |
|---|---|---|
| `POST /api/login` | web, app | `{password, firebase_uid?}` → `{token, firebase_token?}`; cấp quyền xem Firebase cho `firebase_uid` |
| `GET /api/stream-token` | web | token 120 s cho `/video_feed?st=` |
| `POST /api/node/ping` · `/heartbeat` | node | giữ kết nối (5 s) · pin, RSSI, mạng (60 s) |
| `POST /api/node/fall` | node | `{event_id, stage, kind, impact, standing?}` → gộp vào một cảnh báo |
| `GET/POST /api/node/contacts` | node | đọc / đẩy danh bạ sửa trên trang cấu hình node |
| `GET /api/alerts` · `POST /api/alerts/<id>/ack` | web, app | danh sách / xác nhận đã xử lý hoặc báo nhầm |
| `GET /alerts/<file>?token=` | web, app | ảnh chụp lúc té |
| `GET /api/node` · `GET/POST /api/contacts` | web, app | trạng thái node · danh bạ khẩn cấp (≤ 3 số, ≥ 9 chữ số) |
| `POST /api/test/fall` · `/api/notify/test` | quản trị | giả lập té ngã · gửi thông báo thử |
| `/cameras`, `/video_feed`, `/status`, `/global`, `/joystick`, `/zoom_*`… | web, app | camera, PTZ (cần token) |

Node mất kết nối: quá **15 s** không ping (quá **90 s** ngay sau một cú té, vì node đang gọi điện)
→ ghi `system/node/link = offline`, ghi lại mỗi 10 s và gửi thông báo `node_offline`.

## Kiểm thử

```powershell
python -X utf8 tests\test_appv2.py
```
