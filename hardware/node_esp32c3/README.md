# Firmware node đeo ngực — ESP32-C3 SuperMini

| File | Vai trò |
|---|---|
| `config.h` | Chân, ngưỡng thuật toán, khoá node, Firebase, APN — **sửa trước khi nạp** |
| `fall_detector.*` | Đọc MPU6050 trực tiếp qua thanh ghi, thuật toán té ngã (máy trạng thái) |
| `modem_ec800m.*` | Lệnh AT cho EC800M-CN: VoLTE, SMS, gọi + gọi lại, pin, HTTP qua 4G |
| `link.*` | Tìm Server (bộ nhớ → UDP → Firebase), gọi API Server, Firebase REST qua Wi-Fi hoặc 4G |
| `node_esp32c3.ino` | Vòng lặp 50 Hz + luồng liên lạc riêng (không làm gián đoạn phát hiện), trang cấu hình |

Chỉ dùng thư viện có sẵn trong lõi ESP32 Arduino (Wire, WiFi, WebServer, HTTPClient, Preferences).

## Nối dây

| Linh kiện | Chân linh kiện | ESP32-C3 |
|---|---|---|
| MPU6050 | SDA / SCL | GPIO6 / GPIO7 (I2C 400 kHz) |
| MPU6050 | VCC / GND | 3V3 / GND |
| EC800M-CN | TX → / ← RX | GPIO0 (RX) / GPIO1 (TX), 115200 baud |
| EC800M-CN | RESET | GPIO3 |
| EC800M-CN | VBAT | Pin LiPo 3,7 V 500 mAh (qua TP4056), **không** lấy từ chân 3V3 |

## Thuật toán (theo bản v2)

- `a_mag = √(ax² + ay² + az²)`, lấy mẫu 50 Hz, thang ±8 g.
- **Té ngã** khi trong cửa sổ **1,5 s** có cả: pha rơi tự do `a_mag < 0,72 g` **và** góc thân đổi ≥ **45°** so với tư thế đứng đã lưu.
- Va đập chỉ để ghi nhận: nhẹ ≥ 1,45 g, mạnh ≥ 2,15 g.
- Bất động ≥ 1,2 s → loại "té và bất động", ngược lại "té còn cử động".
- Té còn cử động rồi bất động **10 s** → báo thêm (`still`). Sau **30 s** báo tình trạng (`status`) nếu chưa đứng thẳng (góc < 35° coi là đứng).
- Mỗi cú té đều báo, không có nút huỷ. Cảm biến chỉ khởi tạo một lần khi bật nguồn.

Khi té: nhắn SMS cho tất cả số trong danh bạ và gọi số đầu tiên; chưa có người nghe thì gọi lại tối đa 2 lần.

## Nạp firmware (Arduino IDE 2)

1. Cài lõi **esp32 by Espressif** (≥ 3.0). Board: **ESP32C3 Dev Module**, *USB CDC On Boot: Enabled*.
2. Sửa `config.h`: `NODE_KEY` (trùng Server), `FIREBASE_API_KEY`, `FIREBASE_DB_HOST`, `NODE_EMAIL`, `NODE_PASSWORD`, `APN`.
3. Firebase: tạo tài khoản Email/Password cho node, rồi thêm `nodes/<uid> = true` trong Realtime DB
   (luật chỉ cho tài khoản này ghi cảnh báo và trạng thái node).
4. Nạp. Mở Serial Monitor 115200 để xem log.

## Cấu hình lần đầu

- Node chưa có Wi-Fi (hoặc mất Wi-Fi quá 20 s) sẽ phát Wi-Fi **`FallNode-xxxx`** (mật khẩu `12345678`) — **vẫn phát hiện té ngã**.
- Kết nối vào rồi mở `http://192.168.4.1`: chọn Wi-Fi 2,4 GHz, nhập tối đa 3 số khẩn cấp, thử SMS / gọi,
  và bấm **Lưu tư thế đứng** khi đang đeo node và đứng thẳng.

> ⚠️ Firmware mới kiểm tra ở mức biên dịch. Ngưỡng thuật toán cần hiệu chỉnh lại trên mạch thật.
