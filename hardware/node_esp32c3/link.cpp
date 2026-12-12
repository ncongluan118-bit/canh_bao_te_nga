#include "link.h"
#include "config.h"
#include <WiFi.h>
#include <WiFiUdp.h>
#include <HTTPClient.h>
#include <WiFiClientSecure.h>

// ------------------------------------------------------------------ JSON toi gian
static int valueStart(const String &j, const char *key) {
  String k = String("\"") + key + "\"";
  int p = j.indexOf(k);
  if (p < 0) return -1;
  p = j.indexOf(':', p + k.length());
  if (p < 0) return -1;
  p++;
  while (p < (int)j.length() && isspace((unsigned char)j[p])) p++;
  return p;
}

String jsonStr(const String &j, const char *key) {
  int p = valueStart(j, key);
  if (p < 0 || j[p] != '"') return "";
  int e = j.indexOf('"', p + 1);
  return e < 0 ? "" : j.substring(p + 1, e);
}

long jsonNum(const String &j, const char *key, long dflt) {
  int p = valueStart(j, key);
  if (p < 0) return dflt;
  return (isdigit((unsigned char)j[p]) || j[p] == '-') ? j.substring(p).toInt() : dflt;
}

int jsonStrArray(const String &j, const char *key, String *out, int maxN) {
  int p = valueStart(j, key);
  if (p < 0 || j[p] != '[') return -1;
  int e = j.indexOf(']', p);
  int n = 0, q = p;
  while (n < maxN) {
    int a = j.indexOf('"', q);
    if (a < 0 || a > e) break;
    int b = j.indexOf('"', a + 1);
    if (b < 0 || b > e) break;
    out[n++] = j.substring(a + 1, b);
    q = b + 1;
  }
  return n;
}

// ------------------------------------------------------------------ chung
void Link::begin(ModemEC800M *modem, Preferences *prefs) {
  modem_ = modem;
  prefs_ = prefs;
  String ip = prefs_->getString("srv", "");
  if (ip.length()) serverBase_ = "http://" + ip;
}

bool Link::wifiUp() const { return WiFi.status() == WL_CONNECTED; }

void Link::forgetServer() { serverBase_ = ""; }

int Link::wifiHttp(const char *method, const String &url, const String &body, String *resp, bool nodeKey) {
  if (!wifiUp()) return 0;
  HTTPClient http;
  WiFiClientSecure tls;
  WiFiClient plain;
  bool https = url.startsWith("https");
  if (https) { tls.setInsecure(); http.begin(tls, url); }
  else http.begin(plain, url);
  http.setTimeout(https ? 8000 : 2500);
  http.addHeader("Content-Type", "application/json");
  if (nodeKey) http.addHeader("X-Node-Key", NODE_KEY);
  int code = http.sendRequest(method, body);
  if (resp && code > 0) *resp = http.getString();
  http.end();
  return code;
}

// ------------------------------------------------------------------ server
bool Link::discover() {
  long v;
  if (serverKnown() && ping(v)) return true;
  if (!wifiUp()) return false;

  // 1) UDP broadcast trong mang noi bo
  WiFiUDP udp;
  if (udp.begin(SERVER_UDP_PORT + 1)) {
    for (int attempt = 0; attempt < 3; attempt++) {
      udp.beginPacket(IPAddress(255, 255, 255, 255), SERVER_UDP_PORT);
      udp.print("FALLNODE?");
      udp.endPacket();
      uint32_t t0 = millis();
      while (millis() - t0 < 700) {
        if (udp.parsePacket()) {
          char buf[64] = {0};
          udp.read(buf, sizeof buf - 1);
          String r(buf);                               // "FALLSERVER <ip> <port>"
          if (r.startsWith("FALLSERVER ")) {
            int sp = r.indexOf(' ', 11);
            String ip = r.substring(11, sp), port = r.substring(sp + 1);
            port.trim();
            serverBase_ = "http://" + ip + ":" + port;
            udp.stop();
            if (ping(v)) { prefs_->putString("srv", ip + ":" + port); return true; }
          }
        }
        delay(10);
      }
    }
    udp.stop();
  }

  // 2) Dia chi IP server ghi tren Firebase (system/server/lan_ip)
  String r;
  bool used4g;
  if (firebase("GET", "system/server", "", &r, used4g)) {
    String ip = jsonStr(r, "lan_ip");
    long port = jsonNum(r, "port", SERVER_PORT_DEFAULT);
    if (ip.length()) {
      serverBase_ = "http://" + ip + ":" + String(port);
      if (ping(v)) { prefs_->putString("srv", ip + ":" + String(port)); return true; }
    }
  }
  forgetServer();
  return false;
}

bool Link::ping(long &contactsVer) {
  if (!serverKnown()) return false;
  String r;
  int code = wifiHttp("GET", serverBase_ + "/api/node/ping", "", &r, true);
  if (code != 200) return false;
  contactsVer = jsonNum(r, "contacts_ver", -1);
  return true;
}

bool Link::heartbeat(int battery, int rssi) {
  String j = String("{\"rssi\":") + rssi + ",\"fw\":\"" FW_VERSION "\",\"uptime\":" + (millis() / 1000)
           + ",\"ssid\":\"" + WiFi.SSID() + "\"" + (battery >= 0 ? String(",\"battery\":") + battery : "") + "}";
  return wifiHttp("POST", serverBase_ + "/api/node/heartbeat", j, nullptr, true) == 200;
}

bool Link::postFall(const String &json) {
  return serverKnown() && wifiHttp("POST", serverBase_ + "/api/node/fall", json, nullptr, true) == 200;
}

bool Link::getContacts(String &json) {
  return serverKnown() && wifiHttp("GET", serverBase_ + "/api/node/contacts", "", &json, true) == 200;
}

bool Link::postContacts(const String &json) {
  return serverKnown() && wifiHttp("POST", serverBase_ + "/api/node/contacts", json, nullptr, true) == 200;
}

// ------------------------------------------------------------------ Firebase
bool Link::ensureToken(bool use4g) {
  if (idToken_.length() && millis() - tokenAt_ < 50UL * 60 * 1000) return true;   // token song 60 phut
  String url = String("https://identitytoolkit.googleapis.com/v1/accounts:signInWithPassword?key=") + FIREBASE_API_KEY;
  String body = String("{\"email\":\"") + NODE_EMAIL + "\",\"password\":\"" + NODE_PASSWORD + "\",\"returnSecureToken\":true}";
  String r;
  int code = use4g ? modem_->http("POST", url, body, &r) : wifiHttp("POST", url, body, &r, false);
  if (code != 200) return false;
  idToken_ = jsonStr(r, "idToken");
  tokenAt_ = millis();
  return idToken_.length() > 0;
}

bool Link::firebase(const char *method, const String &path, const String &json, String *resp, bool &used4g) {
  used4g = !wifiUp();
  if (used4g && !(modem_ && modem_->ready())) return false;
  if (!ensureToken(used4g)) { idToken_ = ""; return false; }
  String url = String("https://") + FIREBASE_DB_HOST + "/" + path + ".json?auth=" + idToken_;
  int code = used4g ? modem_->http(method, url, json, resp) : wifiHttp(method, url, json, resp, false);
  if (code == 401) idToken_ = "";                       // token het han -> lan sau dang nhap lai
  return code == 200;
}
