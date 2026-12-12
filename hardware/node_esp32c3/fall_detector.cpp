#include "fall_detector.h"
#include "config.h"
#include <math.h>

static const uint8_t MPU_ADDR = 0x68;
static const float ACC_LSB = 4096.0f;   // +-8 g
static const float GYR_LSB = 65.5f;     // +-500 do/s

bool FallDetector::writeReg(uint8_t reg, uint8_t val) {
  wire_->beginTransmission(MPU_ADDR);
  wire_->write(reg);
  wire_->write(val);
  return wire_->endTransmission() == 0;
}

bool FallDetector::begin(TwoWire &wire) {
  wire_ = &wire;
  // Khoi tao MOT lan khi cap nguon
  ok_ = writeReg(0x6B, 0x01)            // PWR_MGMT_1: thoat ngu, xung PLL truc X
     && writeReg(0x19, (1000 / SAMPLE_HZ) - 1)   // SMPLRT_DIV: 1 kHz / (1+19) = 50 Hz
     && writeReg(0x1A, 0x03)            // CONFIG: DLPF ~44 Hz
     && writeReg(0x1B, 0x08)            // GYRO_CONFIG: +-500 do/s
     && writeReg(0x1C, 0x10);           // ACCEL_CONFIG: +-8 g
  float a[3], g[3];
  if (ok_ && read(a, g)) memcpy(grav_, a, sizeof grav_);
  return ok_;
}

bool FallDetector::read(float acc[3], float gyro[3]) {
  wire_->beginTransmission(MPU_ADDR);
  wire_->write(0x3B);
  if (wire_->endTransmission(false) != 0) return false;
  if (wire_->requestFrom((int)MPU_ADDR, 14) != 14) return false;
  int16_t r[7];
  for (int i = 0; i < 7; i++) r[i] = (int16_t)((wire_->read() << 8) | wire_->read());
  for (int i = 0; i < 3; i++) acc[i] = r[i] / ACC_LSB;
  for (int i = 0; i < 3; i++) gyro[i] = r[4 + i] / GYR_LSB;   // r[3] la nhiet do
  return true;
}

float FallDetector::angleBetween(const float a[3], const float b[3]) {
  float dot = a[0] * b[0] + a[1] * b[1] + a[2] * b[2];
  float na = sqrtf(a[0] * a[0] + a[1] * a[1] + a[2] * a[2]);
  float nb = sqrtf(b[0] * b[0] + b[1] * b[1] + b[2] * b[2]);
  if (na < 1e-3f || nb < 1e-3f) return 0;
  float c = fmaxf(-1.f, fminf(1.f, dot / (na * nb)));
  return acosf(c) * 57.29578f;
}

void FallDetector::setUpright(const float v[3]) {
  float n = sqrtf(v[0] * v[0] + v[1] * v[1] + v[2] * v[2]);
  if (n > 0.5f) for (int i = 0; i < 3; i++) up_[i] = v[i] / n;
}

bool FallDetector::calibrateUpright(float out[3]) {
  float sum[3] = {0, 0, 0}, a[3], g[3];
  int n = 0;
  for (int i = 0; i < SAMPLE_HZ; i++) {
    if (read(a, g)) { for (int k = 0; k < 3; k++) sum[k] += a[k]; n++; }
    delay(1000 / SAMPLE_HZ);
  }
  if (n < SAMPLE_HZ / 2) return false;
  for (int k = 0; k < 3; k++) out[k] = sum[k] / n;
  setUpright(out);
  return true;
}

bool FallDetector::update(uint32_t now, FallEvent &ev) {
  float a[3], g[3];
  if (!ok_ || !read(a, g)) return false;

  aMag_ = sqrtf(a[0] * a[0] + a[1] * a[1] + a[2] * a[2]);
  const float k = 0.15f;                               // loc thong thap -> huong trong luc
  for (int i = 0; i < 3; i++) grav_[i] += k * (a[i] - grav_[i]);
  tilt_ = angleBetween(grav_, up_);

  float gyroMag = sqrtf(g[0] * g[0] + g[1] * g[1] + g[2] * g[2]);
  bool quiet = fabsf(aMag_ - 1.0f) < STILL_ACC_TOL_G && gyroMag < STILL_GYRO_DPS;
  if (!quiet) stillSince_ = 0;
  else if (!stillSince_) stillSince_ = now;
  uint32_t stillMs = stillSince_ ? now - stillSince_ : 0;

  switch (st_) {
    case State::Idle:
      if (aMag_ < FREEFALL_G) {                       // pha roi tu do
        st_ = State::Window; t0_ = now; aMin_ = aMag_; aMax_ = aMag_; tiltMax_ = tilt_;
      }
      break;

    case State::Window:                               // trong 1,5 s phai co goc than doi >= 45 do
      aMin_ = fminf(aMin_, aMag_); aMax_ = fmaxf(aMax_, aMag_); tiltMax_ = fmaxf(tiltMax_, tilt_);
      if (tilt_ >= TILT_FALL_DEG) { st_ = State::Classify; confirmAt_ = now; }
      else if (now - t0_ > FALL_WINDOW_MS) st_ = State::Idle;
      break;

    case State::Classify:                             // xac nhan te: do them toi het cua so de phan loai
      aMax_ = fmaxf(aMax_, aMag_); tiltMax_ = fmaxf(tiltMax_, tilt_);
      if (now - t0_ >= FALL_WINDOW_MS + STILL_MIN_MS || stillMs >= STILL_MIN_MS) {
        fallWasStill_ = stillMs >= STILL_MIN_MS;
        ev = {FallStage::Fall, fallWasStill_,
              aMax_ >= IMPACT_STRONG_G ? Impact::Strong : aMax_ >= IMPACT_LIGHT_G ? Impact::Light : Impact::None,
              tiltMax_, aMin_, aMax_, false};
        st_ = State::Fallen; fallAt_ = now; stillSent_ = fallWasStill_;
        return true;                                  // MOI cu te deu canh bao, khong co buoc huy
      }
      break;

    case State::Fallen:
      if (!stillSent_ && stillMs >= STILL_ALERT_MS) {  // te con cu dong roi bat dong 10 s
        stillSent_ = true;
        ev = {FallStage::Still, true, Impact::None, tilt_, aMin_, aMax_, false};
        return true;
      }
      if (now - fallAt_ >= STATUS_AFTER_MS) {          // sau 30 s: bao neu chua dung thang
        st_ = State::Idle;
        bool standing = tilt_ < UPRIGHT_MAX_DEG;
        if (!standing) {
          ev = {FallStage::Status, stillMs > 0, Impact::None, tilt_, aMin_, aMax_, false};
          return true;
        }
      }
      break;
  }
  return false;
}
