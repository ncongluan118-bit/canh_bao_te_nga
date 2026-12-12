#include "modem_ec800m.h"
#include "config.h"

void ModemEC800M::drain() {
  while (s_->available()) s_->read();
}

bool ModemEC800M::waitFor(const char *expect, uint32_t timeoutMs, String *out) {
  String buf;
  uint32_t t0 = millis();
  while (millis() - t0 < timeoutMs) {
    while (s_->available()) {
      buf += (char)s_->read();
      if (expect && buf.indexOf(expect) >= 0) { if (out) *out = buf; return true; }
      if (buf.indexOf("ERROR") >= 0 && (!expect || strcmp(expect, "ERROR"))) { if (out) *out = buf; return false; }
    }
    delay(5);
  }
  if (out) *out = buf;
  return false;
}

bool ModemEC800M::at(const String &cmd, const char *expect, uint32_t timeoutMs, String *out) {
  drain();
  s_->print(cmd);
  s_->print("\r");
  return waitFor(expect, timeoutMs, out);
}

bool ModemEC800M::begin(HardwareSerial &port, int rxPin, int txPin, int rstPin, uint32_t baud) {
  s_ = &port;
  rst_ = rstPin;
  s_->begin(baud, SERIAL_8N1, rxPin, txPin);
  pinMode(rst_, OUTPUT);
  digitalWrite(rst_, LOW);                       // xung reset cung
  delay(300);
  digitalWrite(rst_, HIGH);
  delay(200);
  digitalWrite(rst_, LOW);

  for (int i = 0; i < 30 && !ready_; i++) {      // cho module khoi dong (toi ~15 s)
    ready_ = at("AT", "OK", 500);
    if (!ready_) delay(500);
  }
  if (!ready_) return false;
  at("ATE0");
  at("AT+CMEE=2");
  at("AT+QCFG=\"ims\",1");                       // bat VoLTE
  at("AT+CMGF=1");                               // SMS dang van ban
  at("AT+CSCS=\"GSM\"");
  at("AT+CLIP=1");
  // cho dang ky mang
  String r;
  for (int i = 0; i < 30; i++) {
    if (at("AT+CEREG?", "OK", 1000, &r) && (r.indexOf(",1") >= 0 || r.indexOf(",5") >= 0)) break;
    delay(1000);
  }
  ensureData();                                  // du lieu 4G luon bat san -> chuyen duong gan nhu tuc thi
  return true;
}

bool ModemEC800M::ensureData() {
  String r;
  if (at("AT+QIACT?", "OK", 3000, &r) && r.indexOf("+QIACT: 1,1") >= 0) return dataUp_ = true;
  at(String("AT+QICSGP=1,1,\"") + APN + "\",\"\",\"\",1");
  dataUp_ = at("AT+QIACT=1", "OK", 30000);
  if (dataUp_) {
    at("AT+QHTTPCFG=\"contextid\",1");
    at("AT+QHTTPCFG=\"sslctxid\",1");
    at("AT+QSSLCFG=\"sslversion\",1,4");
    at("AT+QSSLCFG=\"ciphersuite\",1,0xFFFF");
    at("AT+QSSLCFG=\"seclevel\",1,0");          // khong kiem chung chi (thiet bi nhung, du lieu khong nhay cam)
    at("AT+QSSLCFG=\"sni\",1,1");
  }
  return dataUp_;
}

bool ModemEC800M::sendSMS(const String &number, const String &text) {
  if (!ready_) return false;
  if (!at(String("AT+CMGS=\"") + number + "\"", ">", 5000)) return false;
  s_->print(text);
  s_->write(0x1A);                               // Ctrl+Z ket thuc tin nhan
  return waitFor("+CMGS:", 60000);
}

bool ModemEC800M::call(const String &number, uint32_t ringTimeoutMs) {
  if (!ready_) return false;
  if (!at(String("ATD") + number + ";", "OK", 10000)) return false;
  uint32_t t0 = millis();
  bool answered = false;
  String r;
  while (millis() - t0 < ringTimeoutMs) {
    // +CLCC: <id>,<dir>,<stat>,... stat 0 = dang dam thoai (da nghe may)
    if (at("AT+CLCC", "OK", 1500, &r)) {
      if (r.indexOf("+CLCC:") < 0) break;          // cuoc goi da ket thuc
      int p = r.indexOf("+CLCC:");
      int c1 = r.indexOf(',', p), c2 = r.indexOf(',', c1 + 1);
      if (c2 > 0 && r.charAt(c2 + 1) == '0') { answered = true; break; }
    }
    if (r.indexOf("NO CARRIER") >= 0 || r.indexOf("BUSY") >= 0 || r.indexOf("NO ANSWER") >= 0) break;
    delay(1000);
  }
  if (answered) {
    // dang noi chuyen: cho den khi ben kia cup may (NO CARRIER), toi da 10 phut
    waitFor("NO CARRIER", 600000);
  } else {
    at("ATH", "OK", 5000);                          // khong ai nghe -> cup
  }
  return answered;
}

int ModemEC800M::batteryPercent() {
  String r;
  if (!at("AT+CBC", "OK", 2000, &r)) return -1;
  int p = r.indexOf("+CBC:");
  if (p < 0) return -1;
  int c2 = r.indexOf(',', r.indexOf(',', p) + 1);
  if (c2 < 0) return -1;
  int mv = r.substring(c2 + 1).toInt();             // dien ap pin (mV)
  if (mv < 2500) return -1;
  // Li-ion 3.7 V: 3.30 V = 0 %, 4.20 V = 100 % (xap xi tuyen tinh)
  int pct = (int)((mv - 3300) * 100L / (4200 - 3300));
  return constrain(pct, 0, 100);
}

int ModemEC800M::signalQuality() {
  String r;
  if (!at("AT+CSQ", "OK", 1500, &r)) return 99;
  int p = r.indexOf("+CSQ:");
  return p < 0 ? 99 : r.substring(p + 5).toInt();
}

int ModemEC800M::http(const char *method, const String &url, const String &body, String *resp) {
  if (!ready_ || !ensureData()) return 0;
  // Tach host + duong dan de tu viet yeu cau HTTP (EC800M chi co GET/POST, PATCH/PUT dung method override)
  int hs = url.indexOf("://") + 3;
  int ps = url.indexOf('/', hs);
  String host = url.substring(hs, ps < 0 ? url.length() : ps);
  String path = ps < 0 ? "/" : url.substring(ps);
  bool isGet = strcmp(method, "GET") == 0;

  at("AT+QHTTPCFG=\"requestheader\",1");
  if (!at(String("AT+QHTTPURL=") + url.length() + ",30", "CONNECT", 5000)) return 0;
  s_->print(url);
  if (!waitFor("OK", 5000)) return 0;

  String req = String(isGet ? "GET " : "POST ") + path + " HTTP/1.1\r\nHost: " + host + "\r\n";
  if (!isGet && strcmp(method, "POST")) req += String("X-HTTP-Method-Override: ") + method + "\r\n";
  req += "Content-Type: application/json\r\nConnection: close\r\n";
  req += String("Content-Length: ") + (isGet ? 0 : body.length()) + "\r\n\r\n";
  if (!isGet) req += body;

  String r;
  // QHTTPGET/POST voi requestheader=1 deu gui nguyen yeu cau qua QHTTPPOST
  if (!at(String("AT+QHTTPPOST=") + req.length() + ",30,30", "CONNECT", 30000)) return 0;
  s_->print(req);
  if (!waitFor("+QHTTPPOST:", 40000, &r)) return 0;
  int p = r.indexOf("+QHTTPPOST:");
  int code = r.substring(r.indexOf(',', p) + 1).toInt();
  if (resp) {
    String body2;
    if (at("AT+QHTTPREAD=30", "+QHTTPREAD:", 35000, &body2)) {
      int c = body2.indexOf("CONNECT");
      int e = body2.lastIndexOf("OK");
      *resp = (c >= 0 && e > c) ? body2.substring(c + 9, e) : body2;
    }
  }
  return code;
}
