#include "RelayEventLog.h"

#include <FFat.h>

namespace {
constexpr const char *kCur = "/events.csv";
constexpr const char *kOld = "/events_old.csv";
constexpr size_t kRotate = 256 * 1024;
Preferences *g_prefs = nullptr;
relayev::Tracker g_tracker;
float g_flow[8], g_watts[8];
float g_boxWatts = 2.5f;  // ESP32 + บอร์ดรีเลย์ (ASSUMPTION ~2–3 W ตลอดเวลา)
uint32_t g_lastMs = 0;
uint32_t g_written = 0;
bool g_fsOk = false;

void append(const relayev::Event &e) {
  if (!g_fsOk) return;
  char line[48];
  const size_t n = relayev::formatEvent(line, sizeof(line), e);
  if (!n) return;
  if (FFat.exists(kCur)) {
    File f = FFat.open(kCur, FILE_READ);
    const size_t sz = f ? f.size() : 0;
    if (f) f.close();
    if (sz >= kRotate) { FFat.remove(kOld); FFat.rename(kCur, kOld); }
  }
  File f = FFat.open(kCur, FILE_APPEND);
  if (!f) return;
  f.write(reinterpret_cast<const uint8_t *>(line), n);
  f.close();
  g_written++;
}
}  // namespace

namespace RelayEventLog {

void begin(Preferences &prefs) {
  g_prefs = &prefs;
  // ค่าเริ่มต้น: ปั๊มรดน้ำ 4 ลิตร/นาที 30 W (ASSUMPTION แก้ได้จากแอป)
  for (uint8_t i = 0; i < 8; i++) {
    char k[8];
    snprintf(k, sizeof(k), "chf%u", i);
    g_flow[i] = prefs.getFloat(k, 4.0f);
    snprintf(k, sizeof(k), "chw%u", i);
    g_watts[i] = prefs.getFloat(k, 30.0f);
  }
  g_fsOk = FFat.begin(false);  // DataLogger::begin() ฟอร์แมตไว้แล้ว
}

void update(uint32_t epochLocal, uint8_t relayMask, relayev::Src (*srcOf)(uint8_t)) {
  const uint32_t now = millis();
  if (now - g_lastMs < 1000) return;
  g_lastMs = now;
  relayev::Event done[8];
  const int n = g_tracker.feed(now / 1000U, epochLocal, relayMask, srcOf, done);
  for (int i = 0; i < n; i++) append(done[i]);
}

void writeJson(JsonObject out, uint16_t maxEvents) {
  out["ok"] = true;
  out["boxWatts"] = g_boxWatts;
  JsonArray chs = out["channels"].to<JsonArray>();
  const uint32_t nowS = millis() / 1000U;
  for (uint8_t i = 0; i < 8; i++) {
    JsonObject c = chs.add<JsonObject>();
    c["ch"] = i + 1;
    c["flowLpm"] = g_flow[i];
    c["watts"] = g_watts[i];
    if (g_tracker.isOn(i)) {
      c["onFor"] = g_tracker.onSince(i, nowS);
      c["src"] = relayev::srcText(g_tracker.srcOf(i));
    }
  }
  // อ่านท้ายไฟล์ (เหตุการณ์ล่าสุดอยู่ท้าย)
  JsonArray evs = out["events"].to<JsonArray>();
  if (!g_fsOk || !FFat.exists(kCur)) return;
  File f = FFat.open(kCur, FILE_READ);
  if (!f) return;
  const size_t sz = f.size();
  const size_t want = (size_t)maxEvents * 32;
  const size_t from = sz > want ? sz - want : 0;
  f.seek(from);
  String tail = f.readString();
  f.close();
  int start = 0;
  if (from > 0) { start = tail.indexOf('\n') + 1; }  // ตัดแถวที่ขาดครึ่ง
  while (start < (int)tail.length()) {
    const int end = tail.indexOf('\n', start);
    if (end < 0) break;
    const String line = tail.substring(start, end);
    start = end + 1;
    const int a = line.indexOf(','), b = line.indexOf(',', a + 1), c = line.indexOf(',', b + 1);
    if (a < 0 || b < 0 || c < 0) continue;
    JsonObject e = evs.add<JsonObject>();
    e["t"] = (uint32_t)line.substring(0, a).toInt();
    e["dur"] = (uint32_t)line.substring(a + 1, b).toInt();
    e["ch"] = line.substring(b + 1, c).toInt();
    e["src"] = line.substring(c + 1);
  }
}

bool setChannel(uint8_t ch, float flowLpm, float watts, String &error) {
  if (ch > 7 || !g_prefs) { error = "bad_channel"; return false; }
  char k[8];
  if (flowLpm >= 0.0f) {
    if (flowLpm > 200.0f) { error = "bad_flow"; return false; }
    g_flow[ch] = flowLpm;
    snprintf(k, sizeof(k), "chf%u", ch);
    g_prefs->putFloat(k, flowLpm);
  }
  if (watts >= 0.0f) {
    if (watts > 3000.0f) { error = "bad_watts"; return false; }
    g_watts[ch] = watts;
    snprintf(k, sizeof(k), "chw%u", ch);
    g_prefs->putFloat(k, watts);
  }
  return true;
}

}  // namespace RelayEventLog
