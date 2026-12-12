# Firebase — cấu trúc dữ liệu và triển khai

Firebase Realtime Database là **kênh thời gian thực duy nhất** tới web và app.
Server ghi bằng service account (bỏ qua luật). Node ghi bằng tài khoản Email/Password riêng.

## Cấu trúc

```
viewers/<uid>: true              # Server thêm khi app/web đăng nhập đúng mật khẩu Server
nodes/<uid>: true                # thêm tay cho tài khoản Firebase của node
system/
  server:   {lan_ip, port, public_url, ts}          # node/app tìm Server
  alerts/<event_id>:
    created, kind: moving|still, impact: none|light|strong,
    via: server|wifi|4g|test, persons, images: [{file, cam, camName}],
    timeline: {fall:{ts}, still:{ts}, status:{ts, standing}},
    notified, acknowledged, acknowledgedBy, acknowledgedAt, falseAlarm
  node/
    status: {ts, period_s, battery?, rssi, net: wifi|4g, via: server|direct, fw}
    link:   {state: online|offline, ts}              # góc nhìn của Server
  contacts: {numbers: [..≤3], ver, by, ts}           # bản gốc; Server giữ bản sao
```

**Node mất kết nối** (web/app tự tính): không có bản tin `node/status` mới trong `2 × period_s + 15 s`.

## Luật bảo mật — `firebase/database.rules.json`

- Đọc `system/*`: tài khoản có trong `viewers` hoặc `nodes`.
- Node ghi `alerts/<id>` và `node/status`.
- Người xem chỉ ghi được các trường xác nhận (`acknowledged`, `acknowledgedBy`, `acknowledgedAt`, `falseAlarm`).
- `contacts`: người xem hoặc node ghi, bắt buộc có `numbers` và `ver` là số.

## Cloud Functions — `firebase/functions/index.js` (vùng `asia-southeast1`)

Gửi FCM tới topic `fall_alerts` **khi node ghi thẳng Firebase** (không gặp Server):

| Hàm | Khi nào |
|---|---|
| `onFallAlert` | có cảnh báo mới chưa `notified` |
| `onFallStill` | thêm mốc `still`/`status` vào cảnh báo do node ghi |
| `onNodeNetwork` | node chuyển sang 4G (mất Wi-Fi) |

Khi Server còn chạy, Server tự gửi FCM và đặt `notified: true` để Functions không gửi trùng.

## Triển khai

```powershell
npm i -g firebase-tools
cd H:\DoAn\firebase
firebase login
firebase use --add            # chọn project
cd functions; npm install; cd ..
firebase deploy --only database,functions
```

Cloud Functions cần gói **Blaze**. Không dùng Blaze thì bỏ `functions`: vẫn có thông báo khi Server chạy.

## Web và app

- Web: điền `window.FIREBASE_CONFIG` trong `Sever_DATN/web/config.js` (cấu hình web Firebase là công khai, không phải bí mật).
  Không có cấu hình này, web tự hỏi Server mỗi 3 giây.
- App: `fallguard/lib/firebase_options.dart` (tạo bằng `flutterfire configure`).
