// =====================================================================
//  Node canh bao te nga — ESP32-C3 SuperMini + MPU6050 + Quectel EC800M-CN
//  CAU HINH CHUNG. Sua cac gia tri "<...>" truoc khi nap. KHONG dua mat khau that len Git.
// =====================================================================
#pragma once

// ---------- Firmware ----------
#define FW_VERSION            "2.0.0"

// ---------- Chan noi (theo Layout4.PcbDoc) ----------
#define PIN_I2C_SDA           6
#define PIN_I2C_SCL           7
#define I2C_FREQ_HZ           400000
#define PIN_MODEM_RX          0      // ESP32 nhan  <- TX cua EC800M
#define PIN_MODEM_TX          1      // ESP32 phat  -> RX cua EC800M
#define PIN_MODEM_RST         3
#define MODEM_BAUD            115200

// ---------- Cam bien & thuat toan (theo tai lieu v2) ----------
#define SAMPLE_HZ             50           // tan so lay mau MPU6050
#define FREEFALL_G            0.72f        // pha roi tu do: a_mag < 0.72 g
#define FALL_WINDOW_MS        1500         // cua so xac nhan 1,5 s
#define TILT_FALL_DEG         45.0f        // goc than doi >= 45 do so voi tu the chuan
#define IMPACT_LIGHT_G        1.45f        // va dap nhe (chi ghi nhan)
#define IMPACT_STRONG_G       2.15f        // va dap manh (chi ghi nhan)
#define STILL_MIN_MS          1200         // bat dong >= 1,2 s -> "te va bat dong"
#define STILL_ACC_TOL_G       0.08f        // |a_mag - 1g| nho hon nguong nay
#define STILL_GYRO_DPS        15.0f        // va toc do quay nho hon nguong nay
#define STILL_ALERT_MS        10000        // te con cu dong roi bat dong 10 s -> bao them
#define STATUS_AFTER_MS       30000        // sau 30 s bao tinh trang neu chua dung thang
#define UPRIGHT_MAX_DEG       35.0f        // goc < 35 do coi la da dung thang

// ---------- Mang & server ----------
#define WIFI_CONFIG_AFTER_MS  20000        // mat Wi-Fi qua 20 s -> phat Wi-Fi cau hinh (van phat hien te)
#define CONFIG_AP_PASSWORD    "12345678"   // mat khau Wi-Fi cau hinh (>= 8 ky tu)
#define SERVER_PORT_DEFAULT   5000
#define SERVER_UDP_PORT       5005
#define NODE_KEY              "<NODE_KEY>" // trung voi bien NODE_KEY cua server
#define PING_INTERVAL_MS      5000         // ping server moi 5 s
#define HEARTBEAT_INTERVAL_MS 60000        // gui pin, RSSI moi 60 s
#define SERVER_FAIL_LIMIT     3            // 3 lan ping hong lien tiep -> coi nhu khong gap server
#define DIRECT_WIFI_MS        10000        // khong gap server: ghi Firebase moi 10 s qua Wi-Fi
#define DIRECT_4G_MS          30000        //                 mat Wi-Fi: moi 30 s qua 4G
#define BATTERY_SKIP_UPDATES  2            // bo qua 2 lan dau, bao pin tu lan cap nhat thu 3

// ---------- Firebase (node ghi truc tiep khi khong gap server) ----------
#define FIREBASE_API_KEY      "<FIREBASE_WEB_API_KEY>"
#define FIREBASE_DB_HOST      "<project>-default-rtdb.asia-southeast1.firebasedatabase.app"   // khong co https://
#define NODE_EMAIL            "<node@example.com>"     // tai khoan Firebase Auth rieng cua node
#define NODE_PASSWORD         "<MAT_KHAU_NODE>"        // uid cua tai khoan nay phai nam trong /nodes/<uid>

// ---------- 4G ----------
#define APN                   "m3-world"   // APN nha mang (Viettel: v-internet, Vinaphone: m3-world, Mobifone: m-wap)
#define CALL_RING_TIMEOUT_MS  40000        // do chuong toi da moi lan goi
#define CALL_MAX_RETRY        2            // goi lai toi da 2 lan neu chua co nguoi nghe
#define MAX_CONTACTS          3
