#include "DataLogger.h"

#include <FFat.h>

#include "DataLogFormat.h"

namespace {
constexpr const char *kCur = "/log.csv";
constexpr const char *kOld = "/log_old.csv";
bool g_ok = false;
datalog::Accumulator g_acc;
uint32_t g_lastWriteMs = 0;
uint32_t g_rows = 0;  // แถวที่เขียนตั้งแต่บูต
const char *g_error = "not_started";

void appendRow(uint32_t epochLocal) {
  char row[200];
  const size_t n = datalog::formatRow(row, sizeof(row), epochLocal, g_acc);
  g_acc.reset();
  if (n == 0) return;
  if (FFat.exists(kCur)) {
    File f = FFat.open(kCur, FILE_READ);
    const size_t size = f ? f.size() : 0;
    if (f) f.close();
    if (size >= datalog::LOG_ROTATE_BYTES) {  // เต็มรอบ: เก็บชุดเดิมไว้ 1 ชุด
      FFat.remove(kOld);
      FFat.rename(kCur, kOld);
    }
  }
  const bool fresh = !FFat.exists(kCur);
  File f = FFat.open(kCur, FILE_APPEND);
  if (!f) {
    g_error = "open_failed";
    return;
  }
  if (fresh) f.print(datalog::LOG_HEADER);
  const size_t w = f.write(reinterpret_cast<const uint8_t *>(row), n);
  f.close();
  if (w != n) {
    g_error = "write_failed";
    return;
  }
  g_error = "";
  g_rows++;
}

size_t fileSize(const char *path) {
  if (!g_ok || !FFat.exists(path)) return 0;
  File f = FFat.open(path, FILE_READ);
  if (!f) return 0;
  const size_t s = f.size();
  f.close();
  return s;
}
}  // namespace

namespace DataLogger {

void begin() {
  // ครั้งแรกจะฟอร์แมตพื้นที่ (ใช้เวลาไม่กี่วินาที) ข้อมูลอยู่รอดหลังอัปเดตเฟิร์มแวร์
  g_ok = FFat.begin(true);
  g_error = g_ok ? "" : "mount_failed";
  // ไฟล์รุ่นเก่า (v1) คอลัมน์ไม่ตรง: เก็บไว้เป็น log_old.csv แล้วเริ่มไฟล์ใหม่
  if (g_ok && FFat.exists(kCur)) {
    File f = FFat.open(kCur, FILE_READ);
    String first = f ? f.readStringUntil('\n') : String();
    if (f) f.close();
    String want = String(datalog::LOG_HEADER);
    want = want.substring(0, want.indexOf('\n'));
    if (first != want) {
      FFat.remove(kOld);
      FFat.rename(kCur, kOld);
    }
  }
  g_lastWriteMs = millis();
  Serial.printf("[DataLogger] FFat %s total=%u used=%u\n", g_ok ? "OK" : "FAILED",
                g_ok ? (unsigned)FFat.totalBytes() : 0, g_ok ? (unsigned)FFat.usedBytes() : 0);
}

void sample(uint32_t epochLocal, uint8_t relayMask, float temp, float hum, float soil,
            bool emergency, float lux, float vbus, float water) {
  if (!g_ok) return;
  g_acc.add(relayMask, temp, hum, soil, emergency, lux, vbus, water);
  if (millis() - g_lastWriteMs >= datalog::LOG_INTERVAL_SEC * 1000UL) {
    g_lastWriteMs = millis();
    appendRow(epochLocal);
  }
}

void writeInfo(JsonObject out) {
  out["ok"] = g_ok;
  out["error"] = g_error;
  out["intervalSec"] = datalog::LOG_INTERVAL_SEC;
  out["bytes"] = (uint32_t)fileSize(kCur);
  out["oldBytes"] = (uint32_t)fileSize(kOld);
  out["rowsSinceBoot"] = g_rows;
  out["chunkMax"] = (uint32_t)datalog::LOG_CHUNK_MAX;
  if (g_ok) {
    out["fsTotal"] = (uint32_t)FFat.totalBytes();
    out["fsUsed"] = (uint32_t)FFat.usedBytes();
  }
}

bool readChunk(int file, size_t offset, size_t maxLen, String &data, size_t &total) {
  data = "";
  total = 0;
  if (!g_ok) return false;
  const char *path = file == 1 ? kOld : kCur;
  if (!FFat.exists(path)) return false;
  File f = FFat.open(path, FILE_READ);
  if (!f) return false;
  total = f.size();
  if (maxLen > datalog::LOG_CHUNK_MAX) maxLen = datalog::LOG_CHUNK_MAX;
  if (offset < total && f.seek(offset)) {
    const size_t n = min(maxLen, total - offset);
    data.reserve(n);
    char buf[512];
    size_t left = n;
    while (left > 0) {
      const size_t want = min(left, sizeof(buf));
      const size_t got = f.read(reinterpret_cast<uint8_t *>(buf), want);
      if (got == 0) break;
      data.concat(buf, got);
      left -= got;
    }
  }
  f.close();
  return true;
}

static size_t feedTail(const char *path, size_t tail, datalog::DayHistory &out) {
  if (!FFat.exists(path)) return 0;
  File f = FFat.open(path, FILE_READ);
  if (!f) return 0;
  const size_t total = f.size();
  if (total > tail) f.seek(total - tail);
  char line[200], buf[512];
  size_t len = 0;
  for (;;) {
    const size_t got = f.read(reinterpret_cast<uint8_t *>(buf), sizeof(buf));
    if (got == 0) break;
    for (size_t i = 0; i < got; i++) {
      if (buf[i] == '\n') { line[len] = 0; out.addRow(line); len = 0; }
      else if (len + 1 < sizeof(line)) line[len++] = buf[i];
    }
  }
  f.close();
  return total;
}

void readDay(datalog::DayHistory &out) {
  if (!g_ok || out.now == 0) return;
  constexpr size_t kTail = 18000;  // 145 แถว x ไม่เกิน ~120 ไบต์
  if (feedTail(kCur, kTail, out) < kTail) feedTail(kOld, kTail, out);
}

bool clear() {
  if (!g_ok) return false;
  FFat.remove(kCur);
  FFat.remove(kOld);
  g_acc.reset();
  g_lastWriteMs = millis();
  return true;
}

}  // namespace DataLogger
