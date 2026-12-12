# Hệ thống cảnh báo té ngã

Ứng dụng đọc luồng camera RTSP, phân tích tư thế người để phát hiện té ngã và cung cấp dashboard giám sát trên web.

## Kiến trúc

- **Backend/API:** Flask chạy trên máy có thể truy cập camera, mặc định cổng `5000`.
- **Frontend:** HTML/CSS/JavaScript tĩnh trong thư mục `web/`.
- **Kết nối Internet:** Cloudflare Tunnel chuyển tiếp request công khai về `http://localhost:5000`.
- **Hosting frontend:** Có thể deploy riêng lên Vercel; frontend gọi backend theo URL trong `web/config.js`.

Vercel chỉ host giao diện tĩnh theo cấu hình hiện tại. Máy chạy `app.py` và `cloudflared` phải tiếp tục hoạt động để API và camera còn truy cập được.

## Yêu cầu

- Python và pip.
- Camera IP có RTSP; ONVIF chỉ cần nếu muốn điều khiển PTZ.
- Cloudflared để tạo tunnel.
- Kết nối Internet để tải model YOLO nếu file model chưa có.

## Cài đặt

Mở PowerShell tại thư mục project:

```powershell
python -m venv .venv
.\.venv\Scripts\Activate.ps1
python -m pip install flask flask-cors opencv-python numpy ultralytics waitress
```

Để bật điều khiển PTZ qua ONVIF, cài thêm thư viện tùy chọn:

```powershell
python -m pip install onvif-zeep
```

Model mặc định là `yolo26n-pose.pt`. Ultralytics sẽ tải model khi khởi động nếu file chưa có trong thư mục project hoặc không tìm thấy tại `MODEL_PATH`.

## Cấu hình camera

Có thể cấu hình URL RTSP bằng biến môi trường trong PowerShell trước khi chạy server:

```powershell
$env:RTSP_URL = "rtsp://<user>:<password>@<camera-ip>:554/<stream-path>"
$env:MODEL_PATH = "yolo26n-pose.pt"
```

Nếu camera không hỗ trợ ONVIF/PTZ, tắt chức năng này để dashboard vẫn chạy bình thường:

```powershell
$env:ONVIF_ENABLED = "false"
```

Nếu dùng ONVIF, có thể cấu hình riêng địa chỉ, cổng và thông tin đăng nhập:

```powershell
$env:ONVIF_IP = "<camera-ip>"
$env:ONVIF_PORT = "8899"
$env:ONVIF_USERNAME = "<user>"
$env:ONVIF_PASSWORD = "<password>"
```

Không commit thông tin camera thật vào Git hoặc chia sẻ công khai.

## Chạy backend

Trong terminal thứ nhất, từ thư mục project:

```powershell
python app.py
```

Server lắng nghe tại `http://localhost:5000`. Waitress được dùng nếu đã cài; nếu chưa có, ứng dụng tự chuyển sang Flask development server. Mở `http://localhost:5000` để xem dashboard trực tiếp từ backend.

## Public API bằng Cloudflare Tunnel

Giữ backend đang chạy. Mở terminal thứ hai và chạy Cloudflared. Ví dụ nếu file nằm ở `D:\thuy\cloudflared.exe`:

```powershell
& "D:\thuy\cloudflared.exe" tunnel --url http://localhost:5000
```

Cloudflare sẽ in ra URL dạng:

```text
https://<ten-ngau-nhien>.trycloudflare.com
```

Giữ cả hai terminal mở. Dừng một trong hai tiến trình sẽ làm API hoặc tunnel ngừng hoạt động. Quick Tunnel là URL tạm thời, có thể đổi khi khởi động lại; nếu URL đổi, cập nhật `API_BASE` và deploy lại frontend. Với môi trường chạy ổn định lâu dài, nên dùng Cloudflare named tunnel.

## Nối API vào frontend

Mở `web/config.js` và đặt URL Cloudflare vào `window.API_BASE`, không thêm dấu `/` ở cuối:

```javascript
window.API_BASE = "https://<ten-ngau-nhien>.trycloudflare.com";
```

Frontend nạp `config.js` bằng đường dẫn tương đối và sử dụng `API_BASE` cho luồng video, trạng thái, điều khiển camera và lịch sử cảnh báo. Có thể tạm ghi đè endpoint bằng query string `?api_base=https://<api-url>`.

Backend bật CORS để frontend trên domain khác, chẳng hạn Vercel, có thể gọi API.

## Host frontend trên Vercel

Tại trang cấu hình project Vercel, chọn thư mục gốc của repository làm project root. File `vercel.json` đã cấu hình phục vụ nội dung tĩnh trong `web/`. Deploy project, ví dụ qua Vercel CLI:

```powershell
vercel --prod
```

Sau khi deploy, mở domain Vercel. Frontend sẽ gọi API tại `API_BASE` trong `web/config.js`; backend Flask không chạy trên Vercel theo cấu hình này.

## Tính năng hiện có

- Nhận và xử lý video camera RTSP; hỗ trợ cấu hình URL camera bằng biến môi trường.
- Phát video MJPEG và cập nhật trạng thái camera theo thời gian thực.
- Nhận diện pose người bằng YOLO26-Pose, tracking bằng ByteTrack.
- Phát hiện té ngã dựa trên tỉ lệ khung người, góc thân và số frame xác nhận liên tiếp.
- Dashboard hiển thị trạng thái, FPS, độ trễ, số người, cảnh báo và keypoints.
- Điều khiển camera PTZ qua ONVIF khi thiết bị hỗ trợ; điều chỉnh tốc độ xoay.
- Zoom số bằng crop/resize, không phụ thuộc zoom quang học của camera.
- Lưu lịch sử cảnh báo và ảnh chụp; có API xem và xóa cảnh báo.
- Frontend có thể host tách biệt với backend nhờ CORS và `API_BASE`.

## Công nghệ

- **Python:** Flask, Waitress, Flask-CORS.
- **Thị giác máy tính:** OpenCV/FFmpeg, NumPy, Ultralytics YOLO26-Pose, ByteTrack.
- **Camera:** RTSP; ONVIF/`onvif-zeep` tùy chọn cho PTZ.
- **Frontend:** HTML, CSS, JavaScript thuần.
- **Public access/hosting:** Cloudflare Tunnel và Vercel Static.

## API chính

- `GET /status`: trạng thái camera/model và kết quả nhận diện.
- `GET /video_feed`: video MJPEG.
- `GET /alerts`: danh sách cảnh báo; `GET /alerts/<filename>` tải ảnh cảnh báo.
- `DELETE /alerts/<filename>/delete`: xóa cảnh báo.
- `GET /joystick?x=<giá-trị>&y=<giá-trị>`, `GET /stop`, `GET /set_speed?value=<giá-trị>`: điều khiển PTZ.
- `GET /zoom_in`, `GET /zoom_out`, `GET /zoom_reset`: zoom số.
- `GET /reconnect`: yêu cầu kết nối lại camera.

## Lưu ý bảo mật

Hiện ứng dụng không yêu cầu đăng nhập hoặc API key. Bất kỳ ai truy cập được URL tunnel đều có thể xem video, đọc/xóa cảnh báo và gọi API điều khiển camera. Chỉ chia sẻ URL với người được phép; không dùng cấu hình công khai này cho hệ thống cần kiểm soát truy cập.
