// =====================================================================
//  NODE CANH BAO TE NGA — ESP32-C3 SuperMini
//  MPU6050 (I2C) phat hien te | EC800M-CN (UART) goi dien, SMS, 4G | Wi-Fi toi Server / Firebase
//
//  Hai luong:
//   * loop()      : doc MPU6050 50 Hz + thuat toan te nga + trang cau hinh. KHONG BAO GIO bi chan.
//   * commsTask() : moi tac vu cham (SMS, goi, HTTP, 4G) — de khong lam gian doan phat hien te.
//
//  Board: "ESP32C3 Dev Module", USB CDC On Boot: Enabled. Xem README.md cung thu muc.
// =====================================================================
#include <Wire.h>
#include <WiFi.h>
#include <WebServer.h>
#include <Preferences.h>
#include "config.h"
#include "fall_detector.h"
#include "modem_ec800m.h"
#include "link.h"

FallDetector detector;
ModemEC800M modem;
Link link;
Preferences prefs;
WebServer web(80);

struct QueuedFall { FallEvent ev; char eventId[24]; };
enum CmdType : uint8_t { CMD_TEST_SMS, CMD_TEST_CALL, CMD_PUSH_CONTACTS };
static QueueHandle_t fallQ, cmdQ;
static SemaphoreHandle_t contactsMx;

static String contacts[MAX_CONTACTS];
static int contactCount = 0;
static long contactsVer = 0;
static char bootId[8];
static uint16_t fallCounter = 0;
static char currentEventId[24] = "";

// Trang thai dung chung (loop doc, comms ghi)
static volatile bool serverOk = false;
static volatile bool calibrateRequested = false;
static volatile int lastBattery = -1;
static String lastNet = "none";
static uint32_t wifiLostAt = 0;
static bool apOn = false;

// =====================================================================
// Danh ba khan cap (luu flash, dong bo voi Server / Firebase)
// =====================================================================
static void loadContacts() {
  xSemaphoreTake(contactsMx, portMAX_DELAY);
  contactCount = 0;
  for (int i = 0; i < MAX_CONTACTS; i++) {
    String n = prefs.getString((String("c") + i).c_str(), "");
    if (n.length() >= 9) contacts[contactCount++] = n;
  }
  contactsVer = prefs.getLong("cver", 0);
  xSemaphoreGive(contactsMx);
}

static void saveContacts(String *nums, int n, long ver) {
  xSemaphoreTake(contactsMx, portMAX_DELAY);
  contactCount = 0;
  for (int i = 0; i < MAX_CONTACTS; i++) {
    String v = i < n ? nums[i] : "";
    v.trim();
    prefs.putString((String("c") + i).c_str(), v);
    if (v.length() >= 9) contacts[contactCount++] = v;
  }
  contactsVer = ver;
  prefs.putLong("cver", ver);
  xSemaphoreGive(contactsMx);
}

static String contactsJson() {
  xSemaphoreTake(contactsMx, portMAX_DELAY);
  String j = "{\"numbers\":[";
  for (int i = 0; i < contactCount; i++) j += (i ? ",\"" : "\"") + contacts[i] + "\"";
  j += "],\"ver\":" + String(contactsVer) + "}";
  xSemaphoreGive(contactsMx);
  return j;
}

// =====================================================================
// Gui canh bao
// =====================================================================
static const char *stageName(FallStage s) {
  return s == FallStage::Fall ? "fall" : s == FallStage::Still ? "still" : "status";
}
static const char *impactName(Impact i) {
  return i == Impact::Strong ? "strong" : i == Impact::Light ? "light" : "none";
}
static const char *stageText(FallStage s) {
  return s == FallStage::Fall ? "Phát hiện té ngã" : s == FallStage::Still ? "Bất động sau té (10 giây)"
                                                                           : "Tình trạng sau 30 giây";
}

static String fallJsonForServer(const QueuedFall &q) {
  const FallEvent &e = q.ev;
  return String("{\"event_id\":\"") + q.eventId + "\",\"stage\":\"" + stageName(e.stage) + "\",\"kind\":\""
       + (e.still ? "still" : "moving") + "\",\"impact\":\"" + impactName(e.impact) + "\",\"angle\":"
       + String(e.angle, 1) + ",\"a_min\":" + String(e.aMin, 2) + ",\"a_max\":" + String(e.aMax, 2)
       + ",\"standing\":" + (e.standing ? "true" : "false") + "}";
}

// Khong gap server: ghi thang len Firebase. PATCH nhieu duong dan -> cac goi sau ghep vao cung canh bao.
static bool sendFallToFirebase(const QueuedFall &q) {
  const FallEvent &e = q.ev;
  const char *net = WiFi.status() == WL_CONNECTED ? "wifi" : "4g";
  String entry = String("{\"ts\":{\".sv\":\"timestamp\"},\"text\":\"") + stageText(e.stage) + "\",\"kind\":\""
               + (e.still ? "still" : "moving") + "\",\"impact\":\"" + impactName(e.impact) + "\",\"angle\":"
               + String(e.angle, 1) + ",\"standing\":" + (e.standing ? "true" : "false") + "}";
  String j = "{";
  if (e.stage == FallStage::Fall) {
    j += String("\"type\":\"fall\",\"created\":{\".sv\":\"timestamp\"},\"kind\":\"") + (e.still ? "still" : "moving")
       + "\",\"impact\":\"" + impactName(e.impact) + "\",\"via\":\"" + net
       + "\",\"acknowledged\":false,\"falseAlarm\":false,";
  } else if (e.stage == FallStage::Still) {
    j += "\"kind\":\"still\",";
  } else {
    j += String("\"standing\":") + (e.standing ? "true," : "false,");
  }
  j += String("\"updated\":{\".sv\":\"timestamp\"},\"timeline/") + stageName(e.stage) + "\":" + entry + "}";
  bool used4g;
  return link.firebase("PATCH", String("system/alerts/") + q.eventId, j, nullptr, used4g);
}

static String smsText(const FallEvent &e) {
  // SMS dang GSM 7-bit: khong dau de doc duoc tren moi may
  if (e.stage == FallStage::Fall)
    return String("CANH BAO TE NGA! Nguoi than vua bi te (") + (e.still ? "BAT DONG" : "con cu dong")
         + (e.impact == Impact::Strong ? ", va dap manh" : e.impact == Impact::Light ? ", va dap nhe" : "")
         + "). Hay kiem tra ngay va mo app de xem camera.";
  if (e.stage == FallStage::Still) return "CANH BAO: Nguoi than van BAT DONG hon 10 giay sau khi te. Kiem tra ngay!";
  return "CANH BAO: 30 giay sau khi te nguoi than van CHUA DUNG DAY.";
}

static void handleFall(const QueuedFall &q) {
  const FallEvent &e = q.ev;
  Serial.printf("[FALL] %s stage=%s still=%d impact=%s angle=%.0f\n", q.eventId, stageName(e.stage), e.still,
                impactName(e.impact), e.angle);

  // 1) Bao ve Server (Wi-Fi) — nhanh nhat, Server chup anh camera va ghi Firebase
  bool delivered = serverOk && link.postFall(fallJsonForServer(q));
  // 2) Khong gap Server -> ghi thang Firebase (Wi-Fi truoc, 4G du phong)
  if (!delivered) delivered = sendFallToFirebase(q);
  Serial.printf("[FALL] Canh bao %s\n", delivered ? "da gui" : "CHUA gui duoc (van nhan SMS/goi)");

  // 3) SMS cho tat ca so + goi so dau tien (cung UART nen thuc hien noi tiep)
  String nums[MAX_CONTACTS];
  int n;
  xSemaphoreTake(contactsMx, portMAX_DELAY);
  n = contactCount;
  for (int i = 0; i < n; i++) nums[i] = contacts[i];
  xSemaphoreGive(contactsMx);
  if (!n) { Serial.println("[FALL] Chua co so khan cap!"); return; }

  String text = smsText(e);
  for (int i = 0; i < n; i++) Serial.printf("[SMS] %s -> %s\n", nums[i].c_str(), modem.sendSMS(nums[i], text) ? "OK" : "LOI");
  if (e.stage != FallStage::Fall) return;            // goi dien chi cho moc te ngã dau tien
  for (int attempt = 0; attempt <= CALL_MAX_RETRY; attempt++) {
    Serial.printf("[CALL] Goi %s (lan %d)\n", nums[0].c_str(), attempt + 1);
    if (modem.call(nums[0], CALL_RING_TIMEOUT_MS)) { Serial.println("[CALL] Da co nguoi nghe"); break; }
  }
}

// =====================================================================
// Luong truyen thong
// =====================================================================
static void syncContactsFrom(const String &json) {
  String nums[MAX_CONTACTS];
  int n = jsonStrArray(json, "numbers", nums, MAX_CONTACTS);
  long ver = jsonNum(json, "ver", 0);
  if (n >= 0 && ver != contactsVer) {
    saveContacts(nums, n, ver);
    Serial.printf("[CONTACTS] Cap nhat %d so (ver %ld)\n", n, ver);
  }
}

static void commsTask(void *) {
  Serial.println("[MODEM] Khoi dong EC800M...");
  Serial.println(modem.begin(Serial1, PIN_MODEM_RX, PIN_MODEM_TX, PIN_MODEM_RST, MODEM_BAUD)
                     ? "[MODEM] San sang (VoLTE + du lieu 4G)" : "[MODEM] KHONG phan hoi — kiem tra nguon/UART");
  uint32_t lastPing = 0, lastBeat = 0, lastDirect = 0, lastDiscover = 0, lastContactPoll = 0;
  int pingFails = SERVER_FAIL_LIMIT, statusUpdates = 0;

  for (;;) {
    QueuedFall q;
    if (xQueueReceive(fallQ, &q, 0) == pdTRUE) { handleFall(q); continue; }   // uu tien canh bao

    uint8_t cmd;
    if (xQueueReceive(cmdQ, &cmd, 0) == pdTRUE) {
      if (cmd == CMD_PUSH_CONTACTS) {
        String j = contactsJson();
        bool used4g;
        if (!(serverOk && link.postContacts(j))) {
          j.replace("}", ",\"by\":\"node\",\"updated\":{\".sv\":\"timestamp\"}}");
          link.firebase("PUT", "system/contacts", j, nullptr, used4g);
        }
      } else if (contactCount) {
        if (cmd == CMD_TEST_SMS) modem.sendSMS(contacts[0], "Tin nhan thu tu node canh bao te nga.");
        if (cmd == CMD_TEST_CALL) modem.call(contacts[0], 20000);
      }
      continue;
    }

    uint32_t now = millis();
    bool wifi = WiFi.status() == WL_CONNECTED;

    // ----- Server: tim, ping 5 s, heartbeat 60 s -----
    if (wifi && !link.serverKnown() && now - lastDiscover > 30000) {
      lastDiscover = now;
      if (link.discover()) Serial.printf("[SERVER] Tim thay %s\n", link.serverBase().c_str());
    }
    if (wifi && link.serverKnown() && now - lastPing >= PING_INTERVAL_MS) {
      lastPing = now;
      long ver;
      if (link.ping(ver)) {
        bool wasOk = serverOk;
        pingFails = 0;
        serverOk = true;
        if (!wasOk) { Serial.println("[SERVER] Da ket noi"); lastBeat = 0; }   // bao trang thai ngay
        if (ver >= 0 && ver != contactsVer) { String j; if (link.getContacts(j)) syncContactsFrom(j); }
      } else if (++pingFails >= SERVER_FAIL_LIMIT) {
        if (serverOk) Serial.println("[SERVER] Mat ket noi -> ghi thang Firebase");
        serverOk = false;
        if (pingFails > 6) { link.discover(); pingFails = SERVER_FAIL_LIMIT; }   // co the server doi IP
      }
    }
    if (!wifi) serverOk = false;

    bool beatDue = serverOk && (lastBeat == 0 || now - lastBeat >= HEARTBEAT_INTERVAL_MS);
    uint32_t directPeriod = wifi ? DIRECT_WIFI_MS : DIRECT_4G_MS;
    bool directDue = !serverOk && (wifi || modem.dataUp()) && now - lastDirect >= directPeriod;

    if (beatDue || directDue) {
      int b = modem.batteryPercent();
      statusUpdates++;
      if (statusUpdates <= BATTERY_SKIP_UPDATES) b = -1;   // dien ap chua on dinh sau khi bat nguon
      if (b >= 0) lastBattery = b;
      int rssi = wifi ? WiFi.RSSI() : -113 + 2 * modem.signalQuality();
      if (beatDue) {
        lastBeat = now;
        link.heartbeat(b, rssi);
        lastNet = "server";
      } else {
        lastDirect = now;
        String j = String("{\"rssi\":") + rssi + ",\"net\":\"" + (wifi ? "wifi" : "4g")
                 + "\",\"via\":\"direct\",\"fw\":\"" FW_VERSION "\",\"period_s\":" + (directPeriod / 1000)
                 + ",\"ts\":{\".sv\":\"timestamp\"}" + (b >= 0 ? String(",\"battery\":") + b : "") + "}";
        bool used4g;
        if (link.firebase("PUT", "system/node/status", j, nullptr, used4g)) lastNet = used4g ? "4g" : "wifi";
      }
    }

    // ----- Danh ba tu Firebase khi khong gap server (moi 60 s) -----
    if (!serverOk && (wifi || modem.dataUp()) && now - lastContactPoll > 60000) {
      lastContactPoll = now;
      String r;
      bool used4g;
      if (link.firebase("GET", "system/contacts", "", &r, used4g) && r.startsWith("{")) syncContactsFrom(r);
    }
    vTaskDelay(pdMS_TO_TICKS(100));
  }
}

// =====================================================================
// Trang cau hinh (Wi-Fi, so khan cap, test SMS/goi, luu tu the dung thang)
// =====================================================================
static const char PAGE[] PROGMEM = R"HTML(<!doctype html><html lang="vi"><head><meta charset="utf-8">
<meta name="viewport" content="width=device-width,initial-scale=1"><title>Node té ngã</title>
<style>body{font-family:system-ui,sans-serif;max-width:480px;margin:auto;padding:16px;background:#f4f6f8;color:#1c2733}
h1{font-size:20px}section{background:#fff;border-radius:12px;padding:14px;margin:12px 0;box-shadow:0 1px 3px #0001}
h2{font-size:15px;margin:0 0 10px}input,select,button{width:100%;padding:10px;margin:4px 0;border-radius:8px;border:1px solid #c9d1d9;box-sizing:border-box;font-size:15px}
button{background:#0b7a75;color:#fff;border:0;font-weight:600}button.alt{background:#5a6b7b}small{color:#5a6b7b}#st{white-space:pre-line;font-size:14px}</style></head><body>
<h1>Node cảnh báo té ngã</h1>
<section><h2>Trạng thái</h2><div id="st">Đang tải…</div></section>
<section><h2>Wi-Fi (2.4 GHz)</h2><select id="ssid"><option>Đang quét…</option></select>
<input id="pw" type="password" placeholder="Mật khẩu Wi-Fi"><button onclick="saveWifi()">Lưu và kết nối</button></section>
<section><h2>Số khẩn cấp (tối đa 3, gọi số đầu tiên)</h2>
<input id="c0" inputmode="tel" placeholder="Số 1 (được gọi)"><input id="c1" inputmode="tel" placeholder="Số 2">
<input id="c2" inputmode="tel" placeholder="Số 3"><button onclick="saveContacts()">Lưu danh bạ</button>
<button class="alt" onclick="act('/test_sms')">Gửi SMS thử</button><button class="alt" onclick="act('/test_call')">Gọi thử</button>
<small>Danh bạ tự đồng bộ lên Server và app.</small></section>
<section><h2>Tư thế đứng thẳng</h2><small>Đeo node ở ngực, đứng thẳng yên 1 giây rồi bấm.</small>
<button onclick="act('/calibrate')">Lưu tư thế đứng thẳng</button></section>
<script>
const $=id=>document.getElementById(id);
async function act(u,b){const r=await fetch(u,{method:'POST',body:b});alert(await r.text());load()}
function saveWifi(){const f=new FormData();f.append('ssid',$('ssid').value);f.append('pw',$('pw').value);act('/wifi',f)}
function saveContacts(){const f=new FormData();for(let i=0;i<3;i++)f.append('c'+i,$('c'+i).value.replace(/[^0-9+]/g,''));act('/contacts',f)}
async function load(){const s=await (await fetch('/status')).json();
$('st').textContent=`Wi-Fi: ${s.wifi||'chưa kết nối'} ${s.rssi?'('+s.rssi+' dBm)':''}\nServer: ${s.server?'đã kết nối':'không gặp'}\nĐường gửi: ${s.net}\nPin: ${s.battery>=0?s.battery+' %':'đang đo'}\nCảm biến: ${s.imu?'OK':'LỖI'} — góc thân ${s.tilt}°\n4G: ${s.modem?'sẵn sàng':'không phản hồi'}`;
s.contacts.forEach((c,i)=>{if(document.activeElement!==$('c'+i))$('c'+i).value=c});}
async function scan(){const l=await (await fetch('/scan')).json();$('ssid').innerHTML=l.map(n=>`<option value="${n.s}">${n.s} (${n.r} dBm)</option>`).join('')||'<option>Không thấy mạng</option>'}
load();scan();setInterval(load,3000);
</script></body></html>)HTML";

static void setupPortal() {
  web.on("/", HTTP_GET, [] { web.send_P(200, "text/html; charset=utf-8", PAGE); });
  web.on("/status", HTTP_GET, [] {
    String c = "[";
    xSemaphoreTake(contactsMx, portMAX_DELAY);
    for (int i = 0; i < contactCount; i++) c += (i ? ",\"" : "\"") + contacts[i] + "\"";
    xSemaphoreGive(contactsMx);
    c += "]";
    bool w = WiFi.status() == WL_CONNECTED;
    web.send(200, "application/json",
             String("{\"wifi\":\"") + (w ? WiFi.SSID() : "") + "\",\"rssi\":" + (w ? WiFi.RSSI() : 0)
           + ",\"server\":" + (serverOk ? "true" : "false") + ",\"net\":\"" + lastNet + "\",\"battery\":" + lastBattery
           + ",\"imu\":" + (detector.ok() ? "true" : "false") + ",\"tilt\":" + String(detector.tiltDeg(), 0)
           + ",\"modem\":" + (modem.ready() ? "true" : "false") + ",\"contacts\":" + c + "}");
  });
  web.on("/scan", HTTP_GET, [] {
    int n = WiFi.scanNetworks();                      // ESP32-C3 chi co 2.4 GHz
    String j = "[";
    for (int i = 0; i < n; i++) {
      if (i) j += ",";
      String s = WiFi.SSID(i);
      s.replace("\"", "'");
      j += "{\"s\":\"" + s + "\",\"r\":" + WiFi.RSSI(i) + "}";
    }
    web.send(200, "application/json", j + "]");
  });
  web.on("/wifi", HTTP_POST, [] {
    prefs.putString("ssid", web.arg("ssid"));
    prefs.putString("pw", web.arg("pw"));
    web.send(200, "text/plain; charset=utf-8", "Đã lưu, node đang kết nối Wi-Fi mới.");
    WiFi.begin(web.arg("ssid").c_str(), web.arg("pw").c_str());
  });
  web.on("/contacts", HTTP_POST, [] {
    String nums[MAX_CONTACTS];
    int n = 0;
    for (int i = 0; i < MAX_CONTACTS; i++) {
      String v = web.arg(String("c") + i);
      if (v.length() >= 9) nums[n++] = v;
      else if (v.length()) { web.send(400, "text/plain; charset=utf-8", "Mỗi số phải có từ 9 chữ số."); return; }
    }
    saveContacts(nums, n, (long)(millis() / 1000) + 1);
    uint8_t c = CMD_PUSH_CONTACTS;
    xQueueSend(cmdQ, &c, 0);
    web.send(200, "text/plain; charset=utf-8", "Đã lưu danh bạ, đang đồng bộ lên Server/app.");
  });
  web.on("/test_sms", HTTP_POST, [] { uint8_t c = CMD_TEST_SMS; xQueueSend(cmdQ, &c, 0);
    web.send(200, "text/plain; charset=utf-8", "Đang gửi SMS thử tới số 1."); });
  web.on("/test_call", HTTP_POST, [] { uint8_t c = CMD_TEST_CALL; xQueueSend(cmdQ, &c, 0);
    web.send(200, "text/plain; charset=utf-8", "Đang gọi thử số 1."); });
  web.on("/calibrate", HTTP_POST, [] { calibrateRequested = true;
    web.send(200, "text/plain; charset=utf-8", "Đang lưu tư thế đứng thẳng, giữ yên 1 giây."); });
  web.begin();
}

// =====================================================================
// setup / loop
// =====================================================================
void setup() {
  Serial.begin(115200);
  delay(300);
  Serial.println("\n=== Node canh bao te nga " FW_VERSION " ===");
  prefs.begin("fallnode", false);
  contactsMx = xSemaphoreCreateMutex();
  fallQ = xQueueCreate(8, sizeof(QueuedFall));
  cmdQ = xQueueCreate(4, sizeof(uint8_t));
  snprintf(bootId, sizeof bootId, "%04x", (unsigned)(esp_random() & 0xFFFF));
  loadContacts();

  Wire.begin(PIN_I2C_SDA, PIN_I2C_SCL, I2C_FREQ_HZ);
  Serial.println(detector.begin(Wire) ? "[IMU] MPU6050 OK" : "[IMU] KHONG thay MPU6050!");
  float up[3] = {prefs.getFloat("ux", 0), prefs.getFloat("uy", 0), prefs.getFloat("uz", 1)};
  detector.setUpright(up);

  WiFi.mode(WIFI_STA);
  WiFi.setAutoReconnect(true);
  String ssid = prefs.getString("ssid", "");
  if (ssid.length()) WiFi.begin(ssid.c_str(), prefs.getString("pw", "").c_str());
  wifiLostAt = millis();
  setupPortal();
  link.begin(&modem, &prefs);

  xTaskCreate(commsTask, "comms", 12288, nullptr, 1, nullptr);
}

void loop() {
  static uint32_t nextSample = 0;
  uint32_t now = millis();

  // ----- Phat hien te nga, dung nhip 50 Hz -----
  if ((int32_t)(now - nextSample) >= 0) {
    nextSample = now + 1000 / SAMPLE_HZ;
    FallEvent ev;
    if (detector.update(now, ev)) {
      QueuedFall q{ev, ""};
      if (ev.stage == FallStage::Fall) snprintf(currentEventId, sizeof currentEventId, "%s-%u", bootId, ++fallCounter);
      strncpy(q.eventId, currentEventId, sizeof q.eventId - 1);
      if (xQueueSend(fallQ, &q, 0) != pdTRUE) Serial.println("[FALL] Hang doi day!");
    }
  }

  // ----- Hieu chinh tu the dung thang (theo yeu cau tu trang cau hinh) -----
  if (calibrateRequested) {
    calibrateRequested = false;
    float v[3];
    if (detector.calibrateUpright(v)) {
      prefs.putFloat("ux", v[0]); prefs.putFloat("uy", v[1]); prefs.putFloat("uz", v[2]);
      Serial.println("[IMU] Da luu tu the dung thang");
    }
    nextSample = millis();
  }

  // ----- Wi-Fi: mat qua 20 s -> phat them Wi-Fi cau hinh, van phat hien te -----
  if (WiFi.status() == WL_CONNECTED) {
    wifiLostAt = 0;
    if (apOn && millis() > 60000) { WiFi.softAPdisconnect(true); WiFi.mode(WIFI_STA); apOn = false; }
  } else {
    if (!wifiLostAt) wifiLostAt = now;
    if (!apOn && now - wifiLostAt > WIFI_CONFIG_AFTER_MS) {
      WiFi.mode(WIFI_AP_STA);
      String ap = String("FallNode-") + bootId;
      WiFi.softAP(ap.c_str(), CONFIG_AP_PASSWORD);
      apOn = true;
      Serial.printf("[WIFI] Phat Wi-Fi cau hinh '%s' — vao http://%s\n", ap.c_str(), WiFi.softAPIP().toString().c_str());
    }
  }
  web.handleClient();
  delay(1);
}
