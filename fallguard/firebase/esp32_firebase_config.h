// Cấu hình Firebase cho Node cảm biến ESP32 / ESP8266 (Dự án: canh-bao-te-nga-29750)
// Thư viện gợi ý trên Arduino IDE / PlatformIO: Firebase_ESP_Client (mobizt/Firebase-ESP-Client)

#pragma once

// 1. Thông tin Wi-Fi tại phòng lắp đặt
#define WIFI_SSID "TEN_WIFI_CUA_BAN"
#define WIFI_PASSWORD "MAT_KHAU_WIFI"

// 2. Cấu hình Firebase lấy từ Project canh-bao-te-nga-29750
// Lưu ý: Kiểm tra lại đúng Database URL trong Firebase Console -> Build -> Realtime Database
#define FIREBASE_API_KEY "AIzaSyB058huTiz5PEp9I8nO8YslgjJVnDnwttc"
#define FIREBASE_DATABASE_URL "https://canh-bao-te-nga-29750-default-rtdb.firebaseio.com"

// 3. Tài khoản Email/Password đã đăng ký trong Firebase Auth (khớp với rules trong database.rules.json)
// Sau khi đăng nhập, ESP32 dùng auth.token.uid để ghi vào /devices/<DEVICE_ID>/wearable
#define USER_EMAIL "esp_node@canhbaotenga.local"
#define USER_PASSWORD "MAT_KHAU_TAI_KHOAN_ESP"

// 4. Mã thiết bị khớp với Device ID trên App
#define DEVICE_ID "home_canh_bao_te_nga_01"

/*
--- MẪU CODE ARDUINO (ESP32 + Firebase_ESP_Client) ---

#include <WiFi.h>
#include <Firebase_ESP_Client.h>
#include "addons/TokenHelper.h"
#include "addons/RTDBHelper.h"
#include "esp32_firebase_config.h"

FirebaseData fbdo;
FirebaseAuth auth;
FirebaseConfig config;

void setupFirebase() {
  config.api_key = FIREBASE_API_KEY;
  config.database_url = FIREBASE_DATABASE_URL;
  auth.user.email = USER_EMAIL;
  auth.user.password = USER_PASSWORD;
  config.token_status_callback = tokenStatusCallback;

  Firebase.begin(&config, &auth);
  Firebase.reconnectWiFi(true);
}

// Gửi trạng thái cảm biến đeo người lên Firebase Realtime Database
void sendWearableStatus(bool fallen, float accTotal, int batteryPercent) {
  if (!Firebase.ready()) return;
  String basePath = String("/devices/") + DEVICE_ID + "/wearable";
  FirebaseJson json;
  json.set("fallen", fallen);
  json.set("acc_g", accTotal);
  json.set("battery", batteryPercent);
  json.set("online", true);
  json.set("updated_at", (int)millis());
  Firebase.RTDB.setJSON(&fbdo, basePath.c_str(), &json);
}
*/
