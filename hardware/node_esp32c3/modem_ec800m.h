// Quectel EC800M-CN qua UART: SMS, goi thoai VoLTE, do pin, HTTP(S) qua 4G.
// Chi duoc goi tu MOT luong (luong truyen thong) vi dung chung 1 UART.
#pragma once
#include <Arduino.h>

class ModemEC800M {
 public:
  bool begin(HardwareSerial &port, int rxPin, int txPin, int rstPin, uint32_t baud);
  bool ready() const { return ready_; }
  bool dataUp() const { return dataUp_; }

  bool sendSMS(const String &number, const String &text);
  // Goi va cho nguoi nghe. Tra ve true neu da co nguoi nghe may.
  bool call(const String &number, uint32_t ringTimeoutMs);
  int batteryPercent();          // -1 neu khong doc duoc (AT+CBC)
  int signalQuality();           // CSQ 0..31, 99 = khong ro

  bool ensureData();             // ket noi du lieu 4G (bat san tu luc khoi dong)
  // HTTP(S) qua 4G. method: "GET" | "POST" | "PUT" | "PATCH". Tra ve ma HTTP (0 neu loi).
  int http(const char *method, const String &url, const String &body, String *resp = nullptr);

  bool at(const String &cmd, const char *expect = "OK", uint32_t timeoutMs = 2000, String *out = nullptr);

 private:
  bool waitFor(const char *expect, uint32_t timeoutMs, String *out = nullptr);
  void drain();
  HardwareSerial *s_ = nullptr;
  int rst_ = -1;
  bool ready_ = false, dataUp_ = false;
};
