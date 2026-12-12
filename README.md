# Hệ thống phát hiện và cảnh báo té ngã (KLTN) — thiết kế v2

Node đeo ngực **ESP32-C3 + MPU6050** tự phát hiện té ngã, **gọi điện và nhắn SMS qua 4G (EC800M-CN)**,
đồng thời báo về **Server** tại nhà. Server chụp ảnh 2 camera lúc té, gộp mọi diễn biến thành **một cảnh báo**
và đẩy lên **Firebase**. **App Android** và **web** nhận cảnh báo, trạng thái node theo thời gian thực.

> Camera **không** quyết định té ngã. YOLO chỉ phát hiện và đếm người để kèm vào cảnh báo.

## Sơ đồ

```
          ┌──────────────── Node đeo ngực (ESP32-C3 SuperMini) ────────────────┐
          │ MPU6050 (I2C, 50 Hz) ─► thuật toán té ngã ─► EC800M-CN: SMS + gọi │
          └───────┬─────────────────────────────────────────────┬──────────────┘
      Wi-Fi LAN   │ ping 5 s · heartbeat 60 s · /api/node/fall   │ không gặp Server:
                  ▼                                              │ ghi thẳng Firebase
   ┌──────────── Server tại nhà (Sever_DATN/appv2.py) ───────┐   │ (Wi-Fi 10 s / 4G 30 s)
   │ gộp cảnh báo · chụp 2 camera · YOLO đếm người           │   │
   │ theo dõi node mất kết nối · danh bạ · đăng nhập token   │   │
   └──────┬──────────────────────────────┬──────────────────┘   │
          │ Cloudflare Tunnel            │ firebase-admin         ▼
          │ (camera, ảnh, API)           └────────► Firebase Realtime DB ◄──── Cloud Functions → FCM
          ▼                                         (system/alerts, node, contacts)        │
   Web dashboard (Vercel) ◄───── thời gian thực ──────────┘                                 ▼
   App Android (Flutter)  ◄──────────────────────────────────────────── thông báo đẩy (kể cả chạy nền)
```

## Thư mục

| Thư mục | Nội dung | Phụ trách |
|---|---|---|
| `hardware/node_esp32c3/` | Firmware node: thuật toán té ngã, modem 4G, trang cấu hình Wi-Fi/danh bạ | Yao |
| `Sever_DATN/` | Server Flask: API node, gộp cảnh báo, camera + YOLO, đồng bộ Firebase | Yao |
| `Sever_DATN/web/` | Web giám sát (đăng nhập, camera, cảnh báo, node, danh bạ) | Yao |
| `firebase/` | Luật bảo mật Realtime DB, Cloud Functions gửi FCM | Yao |
| `fallguard/` | App Android (Flutter): camera, cảnh báo, trạng thái node, danh bạ, thông báo | ncongluan118-bit |
| `docs/` | Cấu trúc dữ liệu Firebase, luồng xử lý | chung |

## Chạy thử nhanh

1. **Firebase**: tạo project, bật Realtime Database + Authentication (Email/Password), deploy luật và functions
   — xem [`docs/firebase.md`](docs/firebase.md).
2. **Server**: xem [`Sever_DATN/README.md`](Sever_DATN/README.md).
3. **Node**: xem [`hardware/node_esp32c3/README.md`](hardware/node_esp32c3/README.md).
4. **App**: `cd fallguard && flutter run`. Đăng nhập → màn **Kết nối** → nhập URL Server và **mật khẩu Server**.
5. **Web**: mở `http://<ip-server>:5000/` hoặc bản Vercel (`Sever_DATN/web/`).

## Bảo mật

- Repo đang **công khai**: không commit `Sever_DATN/cameras.json`, file service account Firebase,
  mật khẩu thật. `config.h` của firmware chỉ chứa giá trị mẫu `<...>`.
- Server: đăng nhập bằng mật khẩu → token có hạn; luồng camera dùng token ngắn hạn (120 s);
  thao tác quản trị cần `X-Admin-Code`; node gửi `X-Node-Key`; giới hạn CORS bằng `ALLOWED_ORIGINS`.
