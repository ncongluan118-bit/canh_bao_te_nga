// Ket noi cua node: Server (HTTP qua Wi-Fi, tim bang UDP/Firebase) va Firebase REST (Wi-Fi hoac 4G).
#pragma once
#include <Arduino.h>
#include <Preferences.h>
#include "modem_ec800m.h"

class Link {
 public:
  void begin(ModemEC800M *modem, Preferences *prefs);

  // ----- Server -----
  bool serverKnown() const { return serverBase_.length() > 0; }
  const String &serverBase() const { return serverBase_; }
  bool discover();                                     // IP da luu -> UDP 5005 -> Firebase system/server
  bool ping(long &contactsVer);
  bool heartbeat(int battery, int rssi);
  bool postFall(const String &json);
  bool getContacts(String &json);                      // {"numbers":[...],"ver":n}
  bool postContacts(const String &json);

  // ----- Firebase REST (tu chon Wi-Fi, mat Wi-Fi thi qua 4G) -----
  // method: PUT | PATCH | GET. used4g cho biet da gui qua duong nao.
  bool firebase(const char *method, const String &path, const String &json, String *resp, bool &used4g);

 private:
  bool wifiUp() const;
  int wifiHttp(const char *method, const String &url, const String &body, String *resp, bool nodeKey);
  bool ensureToken(bool use4g);
  void forgetServer();

  ModemEC800M *modem_ = nullptr;
  Preferences *prefs_ = nullptr;
  String serverBase_;
  String idToken_;
  uint32_t tokenAt_ = 0;
};

// Tien ich JSON toi gian (khong can ArduinoJson)
String jsonStr(const String &json, const char *key);
long jsonNum(const String &json, const char *key, long dflt = -1);
int jsonStrArray(const String &json, const char *key, String *out, int maxN);
