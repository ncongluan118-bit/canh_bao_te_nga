// Thuat toan phat hien te nga tren MPU6050 (doc thanh ghi truc tiep qua I2C, khong can thu vien ngoai).
#pragma once
#include <Arduino.h>
#include <Wire.h>

enum class FallStage : uint8_t { Fall, Still, Status };
enum class Impact : uint8_t { None, Light, Strong };

struct FallEvent {
  FallStage stage;
  bool still;          // Fall: te va bat dong (true) / te con cu dong (false)
  Impact impact;
  float angle;         // goc than so voi tu the chuan (do)
  float aMin, aMax;    // gia toc nho nhat / lon nhat trong cua so (g)
  bool standing;       // Status: da dung thang lai chua
};

class FallDetector {
 public:
  bool begin(TwoWire &wire);
  // Goi dung SAMPLE_HZ lan/giay. Tra ve true neu co su kien moi trong `out`.
  bool update(uint32_t nowMs, FallEvent &out);
  void setUpright(const float v[3]);
  bool calibrateUpright(float out[3]);       // trung binh 1 s, nguoi dung dung thang
  float tiltDeg() const { return tilt_; }
  float accMag() const { return aMag_; }
  bool ok() const { return ok_; }

 private:
  bool read(float acc[3], float gyro[3]);
  bool writeReg(uint8_t reg, uint8_t val);
  static float angleBetween(const float a[3], const float b[3]);

  enum class State : uint8_t { Idle, Window, Classify, Fallen };
  TwoWire *wire_ = nullptr;
  bool ok_ = false;
  float up_[3] = {0, 0, 1};       // vector trong luc khi dung thang (hieu chinh tren trang cau hinh)
  float grav_[3] = {0, 0, 1};     // trong luc loc thong thap
  float tilt_ = 0, aMag_ = 1;
  State st_ = State::Idle;
  uint32_t t0_ = 0, confirmAt_ = 0, fallAt_ = 0, stillSince_ = 0;
  float aMin_ = 9, aMax_ = 0, tiltMax_ = 0;
  bool fallWasStill_ = false, stillSent_ = false;
};
