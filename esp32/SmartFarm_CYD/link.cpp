#include "link.h"
#include <Arduino.h>
#include <ArduinoJson.h>
#include <HTTPClient.h>
#include <Preferences.h>
#include <WiFi.h>
#include "config.h"

namespace boxlink {
namespace {

enum MsgType : uint8_t { M_RESULT, M_PAIRED };
struct Job { ui::Cmd cmd; uint32_t at; };
struct Msg { MsgType type; ui::Cmd cmd; ui::Result result; };

QueueHandle_t cmds, msgs;
SemaphoreHandle_t lock;
farm::State state;        // ใช้ภายใต้ lock
farm::History history;    // ใช้ภายใต้ lock
bool newState = false, newHistory = false;
volatile uint32_t lastOk = 0;  // เวลาที่กล่องตอบล่าสุด
volatile bool online = false, searching = true, wantForget = false;
Preferences prefs;
String key, boxSsid;
String apPassword;         // รหัสประจำกล่อง (ได้จากกล่องเมื่อจับคู่แล้วและกล่องล็อก Wi-Fi)
bool lastWasPrivate = false;  // ครั้งล่าสุดต่อได้ด้วยรหัสไหน ลองอันนั้นก่อน

int request(const char *method, const char *path, const String &body, JsonDocument *out) {
  NetworkClient client;
  HTTPClient http;
  http.setReuse(false);
  http.setConnectTimeout(2500);
  http.setTimeout(5000);
  if (!http.begin(client, String(BOX_URL) + path)) return -1;
  if (key.length()) http.addHeader("X-SF-Key", key);
  if (body.length()) http.addHeader("Content-Type", "application/json");
  const int code = http.sendRequest(method, body);
  if (code > 0 && out != nullptr) {
    const String text = http.getString();
    if (deserializeJson(*out, text)) { http.end(); return code == 200 ? -2 : code; }
  }
  http.end();
  return code;
}

bool pollState() {
  JsonDocument doc;
  if (request("GET", "/api/v3/display", "", &doc) != 200) return false;
  static farm::State s;
  if (!farm::parseState(doc, s)) return false;
  const char *ap = doc["ap"] | "";
  if (strlen(ap) >= 8 && apPassword != ap) { apPassword = ap; prefs.putString("ap", apPassword); }
  xSemaphoreTake(lock, portMAX_DELAY);
  state = s;
  newState = true;
  xSemaphoreGive(lock);
  return true;
}

void post(MsgType t, const ui::Cmd &c, ui::Result r) {
  const Msg m{t, c, r};
  xQueueSend(msgs, &m, pdMS_TO_TICKS(50));
}

ui::Result resultOf(int code) {
  return code == 200 ? ui::RES_OK : code == 401 || code == 403 ? ui::RES_NEED_PAIR : code == 423 ? ui::RES_LOCKED : code == 409 ? ui::RES_WATER : ui::RES_FAILED;
}

bool tryPair() {
  JsonDocument doc;
  if (request("POST", "/api/v3/pair", "{}", &doc) != 200) return false;
  const char *k = doc["key"] | "";
  if (strlen(k) < 16) return false;
  key = k;
  prefs.putString("key", key);
  return true;
}

// ต่อ Wi-Fi ของกล่อง: จำกล่องเดิมไว้ ไม่ย้ายไปกล่องคนอื่นเอง นอกจากผู้ใช้กด "ลองอีกครั้ง"
bool joinBox(bool anyBox) {
  WiFi.disconnect(false, false);
  const int n = WiFi.scanNetworks(false, false, false, 200);
  int best = -1, mine = -1;
  for (int i = 0; i < n; ++i) {
    const String s = WiFi.SSID(i);
    if (!s.startsWith(BOX_PREFIX)) continue;
    if (s == boxSsid) { if (mine < 0 || WiFi.RSSI(i) > WiFi.RSSI(mine)) mine = i; }
    else if (best < 0 || WiFi.RSSI(i) > WiFi.RSSI(best)) best = i;
  }
  int pick = mine;
  if (pick < 0 && (boxSsid.isEmpty() || anyBox)) pick = best;
  if (pick < 0) { WiFi.scanDelete(); return false; }
  const String ssid = WiFi.SSID(pick);
  uint8_t bssid[6];
  memcpy(bssid, WiFi.BSSID(pick), 6);
  const int channel = WiFi.channel(pick);
  WiFi.scanDelete();
  bool joined = false;
  for (int turn = 0; turn < 2 && !joined; ++turn) {
    const bool priv = (turn == 0) == lastWasPrivate;
    if (priv && (apPassword.isEmpty() || ssid != boxSsid)) continue;
    WiFi.begin(ssid.c_str(), priv ? apPassword.c_str() : BOX_PASSWORD, channel, bssid);
    const uint32_t from = millis();
    while (WiFi.status() != WL_CONNECTED && WiFi.status() != WL_CONNECT_FAILED && millis() - from < 7000) vTaskDelay(pdMS_TO_TICKS(100));
    joined = WiFi.status() == WL_CONNECTED;
    if (joined) lastWasPrivate = priv; else WiFi.disconnect(false, false);
  }
  if (WiFi.status() != WL_CONNECTED) return false;
  Serial.printf("[link] joined %s\n", ssid.c_str());
  if (ssid != boxSsid) {  // กล่องใหม่: รหัสเดิมใช้ไม่ได้
    if (boxSsid.length()) { key = apPassword = ""; prefs.remove("key"); prefs.remove("ap"); }
    boxSsid = ssid;
    prefs.putString("ssid", boxSsid);
  }
  return true;
}

void worker(void *) {
  uint32_t lastPoll = 0, lastJoin = 0, lostAt = millis(), lastPair = 0;
  bool pairing = false, anyBox = false, joinNow = true;
  for (;;) {
    if (wantForget) {
      wantForget = false;
      key = boxSsid = apPassword = "";
      prefs.remove("ap");
      prefs.remove("key");
      prefs.remove("ssid");
      joinNow = true;
      WiFi.disconnect(false, false);
    }
    Job job{};
    bool got = xQueueReceive(cmds, &job, pdMS_TO_TICKS(60)) == pdTRUE;
    const ui::Cmd c = job.cmd;
    // คำสั่งเปิดที่ค้างนานระหว่าง Wi-Fi หลุดต้องทิ้ง ไม่ให้ปั๊มเปิดเองทีหลัง
    if (got && c.type == ui::C_RELAY && c.on && millis() - job.at > 7000) { post(M_RESULT, c, ui::RES_FAILED); got = false; }
    if (got && c.type == ui::C_RETRY) { anyBox = joinNow = true; lostAt = millis(); searching = true; }
    if (got && c.type == ui::C_PAIR_CANCEL) pairing = false;

    if (WiFi.status() != WL_CONNECTED) {
      if (got && c.type != ui::C_RETRY && c.type != ui::C_PAIR_CANCEL) post(M_RESULT, c, ui::RES_FAILED);
      if (online && millis() - lastOk > LOST_MS) { online = false; lostAt = millis(); }
      searching = millis() - lostAt < SEARCH_MS;
      if (joinNow || millis() - lastJoin > 5000) {
        joinNow = false;
        if (joinBox(anyBox)) { anyBox = false; lastPoll = 0; }
        lastJoin = millis();
      }
      continue;
    }

    bool pollNow = false;
    if (got) {
      switch (c.type) {
        case ui::C_STOP: {
          pairing = false;
          int code = -1;
          for (int i = 0; i < 3 && code != 200; ++i) code = request("POST", "/api/emergency-stop", "{}", nullptr);
          post(M_RESULT, c, code == 200 ? ui::RES_OK : ui::RES_FAILED);
          pollNow = true;
          break;
        }
        case ui::C_RELEASE:
          post(M_RESULT, c, resultOf(request("POST", "/api/emergency-release", "{}", nullptr)));
          pollNow = true;
          break;
        case ui::C_RELAY: {
          char body[80];
          if (c.on) snprintf(body, sizeof(body), "{\"channel\":%u,\"on\":true,\"overrideSeconds\":%lu}", c.ch, (unsigned long)c.seconds);
          else snprintf(body, sizeof(body), "{\"channel\":%u,\"on\":false}", c.ch);
          int code = request("POST", "/api/relay", body, nullptr);
          if (code < 0 && (!c.on || millis() - job.at < 5000)) code = request("POST", "/api/relay", body, nullptr);  // คำสั่งซ้ำได้ ไม่สลับสถานะ
          post(M_RESULT, c, resultOf(code));
          pollNow = true;
          break;
        }
        case ui::C_HISTORY: {
          JsonDocument doc;
          static farm::History h;
          const int code = request("GET", "/api/v3/history", "", &doc);
          if (code == 200 && farm::parseHistory(doc, h)) {
            xSemaphoreTake(lock, portMAX_DELAY);
            history = h;
            newHistory = true;
            xSemaphoreGive(lock);
          }
          break;
        }
        case ui::C_PAIR: pairing = true; lastPair = 0; break;
        default: break;
      }
    }
    if (pairing && (lastPair == 0 || millis() - lastPair > 2000)) {
      if (tryPair()) { pairing = false; post(M_PAIRED, ui::Cmd{}, ui::RES_OK); }
      lastPair = millis();
    }
    if (pollNow || lastPoll == 0 || millis() - lastPoll >= POLL_MS) {
      if (pollState()) { lastOk = millis(); online = true; }
      lastPoll = millis();
    }
    if (millis() - lastOk > LOST_MS) {
      if (online) lostAt = millis();
      online = false;
      searching = millis() - lostAt < SEARCH_MS;
      if (millis() - lostAt > 30000) {  // ต่อ Wi-Fi ได้แต่กล่องไม่ตอบ: ต่อใหม่ทั้งหมด
        lostAt = millis();
        WiFi.disconnect(false, false);
      }
    }
  }
}

}  // namespace

void begin() {
  cmds = xQueueCreate(8, sizeof(Job));
  msgs = xQueueCreate(8, sizeof(Msg));
  lock = xSemaphoreCreateMutex();
  prefs.begin("cyd-link", false);
  key = prefs.getString("key", "");
  boxSsid = prefs.getString("ssid", "");
  apPassword = prefs.getString("ap", "");
  lastWasPrivate = apPassword.length() > 0;
  WiFi.persistent(false);
  WiFi.mode(WIFI_STA);
  WiFi.setSleep(false);
  WiFi.setAutoReconnect(false);
  xTaskCreatePinnedToCore(worker, "boxlink", 10240, nullptr, 1, nullptr, 0);
}

void send(const ui::Cmd &c) {
  const Job j{c, millis()};
  if (c.type == ui::C_STOP) {
    xQueueReset(cmds);  // หยุดสำคัญกว่าทุกคำสั่งที่รออยู่
    xQueueSendToFront(cmds, &j, 0);
    return;
  }
  if (xQueueSend(cmds, &j, 0) != pdTRUE) ui::onResult(c, ui::RES_FAILED);
}

void pump() {
  static farm::State s;
  static farm::History h;
  bool gotState = false, gotHistory = false;
  if (xSemaphoreTake(lock, 0) == pdTRUE) {
    if (newState) { s = state; newState = false; gotState = true; }
    if (newHistory) { h = history; newHistory = false; gotHistory = true; }
    xSemaphoreGive(lock);
  }
  // ระหว่างสแกนหากล่อง worker หยุดรอหลายวินาที จึงตัดสินจากอายุข้อมูลตรงนี้ ไม่โชว์ค่าเก่าว่าเป็นค่าสด
  ui::setLink(online && millis() - lastOk <= LOST_MS, searching);
  Msg m;
  while (xQueueReceive(msgs, &m, 0) == pdTRUE) {
    if (m.type == M_PAIRED) ui::onPaired(); else ui::onResult(m.cmd, m.result);
  }
  if (gotState) ui::setState(s);
  if (gotHistory) ui::setHistory(h);
}

void forget() { wantForget = true; }

}  // namespace boxlink
