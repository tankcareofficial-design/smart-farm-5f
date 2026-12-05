#pragma once
// ส่วนที่ไม่พึ่ง Arduino ของ CloudReporter: ตัดสินใจว่าควรส่งไหม + สร้าง body ของ Firestore REST
// แยกไว้เพื่อทดสอบบนเครื่อง PC ได้ (esp32/tests/test_cloud_payload.cpp)
#include <stdarg.h>
#include <stdint.h>
#include <stdio.h>
#include <string.h>
#include <math.h>

struct CloudSnapshot {
  uint8_t relayMask = 0;   // bit0 = CH1
  bool emergency = false;
  float soil = NAN;        // %
  float temp = NAN;        // °C
  float hum = NAN;         // %
  int rssi = 0;            // dBm (ไม่ใช้ตัดสินว่าเปลี่ยน)
  char ip[16] = "";        // IP ในบ้าน ให้แอปแตะการ์ดแล้วคุยกับกล่องตรงได้
};

// ระยะเวลา (ms)
static constexpr uint32_t CLOUD_HEARTBEAT_MS = 60000;      // ส่งอย่างน้อยทุก 1 นาที
static constexpr uint32_t CLOUD_MIN_GAP_STATE_MS = 5000;   // รีเลย์/ฉุกเฉินเปลี่ยน
static constexpr uint32_t CLOUD_MIN_GAP_SENSOR_MS = 30000; // ค่าเซ็นเซอร์เปลี่ยนมาก

namespace cloudpayload {

inline bool floatMoved(float a, float b, float step) {
  if (isnan(a) != isnan(b)) return true;
  if (isnan(a)) return false;
  return fabsf(a - b) >= step;
}

inline bool stateChanged(const CloudSnapshot &now, const CloudSnapshot &sent) {
  return now.relayMask != sent.relayMask || now.emergency != sent.emergency ||
         strncmp(now.ip, sent.ip, sizeof(now.ip)) != 0;
}

// รับเฉพาะ IPv4 เช่น 192.168.1.20
inline bool validIp(const char *s) {
  if (!s) return false;
  size_t n = 0;
  int dots = 0;
  for (; s[n]; ++n) {
    if (n >= 15) return false;
    if (s[n] == '.') ++dots;
    else if (s[n] < '0' || s[n] > '9') return false;
  }
  return n >= 7 && dots == 3;
}

inline bool sensorsMoved(const CloudSnapshot &now, const CloudSnapshot &sent) {
  return floatMoved(now.soil, sent.soil, 2.0f) ||
         floatMoved(now.temp, sent.temp, 0.5f) ||
         floatMoved(now.hum, sent.hum, 3.0f);
}

// hasSent=false: ยังไม่เคยส่งสำเร็จ -> ส่งทันที
inline bool shouldSend(const CloudSnapshot &now, const CloudSnapshot &sent,
                       bool hasSent, uint32_t sinceLastMs) {
  if (!hasSent) return true;
  if (sinceLastMs >= CLOUD_HEARTBEAT_MS) return true;
  if (stateChanged(now, sent) && sinceLastMs >= CLOUD_MIN_GAP_STATE_MS) return true;
  if (sensorsMoved(now, sent) && sinceLastMs >= CLOUD_MIN_GAP_SENSOR_MS) return true;
  return false;
}

// ต่อ string แบบปลอดภัย คืน false ถ้าล้น
struct Out {
  char *buf;
  size_t cap;
  size_t len = 0;
  bool ok = true;
  Out(char *b, size_t c) : buf(b), cap(c) { if (cap) buf[0] = '\0'; }
  void add(const char *fmt, ...) __attribute__((format(printf, 2, 3)));
};

inline void Out::add(const char *fmt, ...) {
  if (!ok) return;
  va_list ap;
  va_start(ap, fmt);
  const int n = vsnprintf(buf + len, cap - len, fmt, ap);
  va_end(ap);
  if (n < 0 || (size_t)n >= cap - len) { ok = false; return; }
  len += (size_t)n;
}

// ค่าในเอกสารเป็นตัวเลขทศนิยม 1 ตำแหน่ง หรือ null
inline void addDouble(Out &o, const char *name, float v, bool comma) {
  if (isnan(v) || isinf(v)) {
    o.add("\"%s\":{\"nullValue\":null}%s", name, comma ? "," : "");
  } else {
    o.add("\"%s\":{\"doubleValue\":%.1f}%s", name, (double)v, comma ? "," : "");
  }
}

// ใช้เฉพาะตัวอักษรที่ปลอดภัยใน path/JSON (กันฉีดข้อความ)
inline bool safeToken(const char *s, size_t maxLen) {
  if (!s || !*s) return false;
  size_t n = 0;
  for (; s[n]; ++n) {
    const char c = s[n];
    const bool ok = (c >= 'a' && c <= 'z') || (c >= 'A' && c <= 'Z') ||
                    (c >= '0' && c <= '9') || c == '-' || c == '_' || c == '.';
    if (!ok || n >= maxLen) return false;
  }
  return true;
}

// body ของ POST .../documents:commit
// อัปเดตเฉพาะฟิลด์ของกล่อง + lastSeen = เวลาเซิร์ฟเวอร์ และต้องมีเอกสารอยู่แล้ว (แอปสร้างตอนเชื่อม)
// คืนความยาว หรือ 0 ถ้าข้อมูลไม่ถูกต้อง/บัฟเฟอร์ไม่พอ
inline size_t buildCommitBody(char *buf, size_t cap, const char *projectId,
                              const char *docId, const CloudSnapshot &s,
                              const char *fwVersion, uint32_t fwBuild) {
  if (!safeToken(projectId, 63) || !safeToken(docId, 40) || !safeToken(fwVersion, 48)) {
    if (cap) buf[0] = '\0';
    return 0;
  }
  Out o(buf, cap);
  o.add("{\"writes\":[{\"update\":{\"name\":\"projects/%s/databases/(default)/documents/devices/%s\",\"fields\":{",
        projectId, docId);
  o.add("\"relays\":{\"integerValue\":\"%u\"},", (unsigned)s.relayMask);
  o.add("\"emergency\":{\"booleanValue\":%s},", s.emergency ? "true" : "false");
  addDouble(o, "soil", s.soil, true);
  addDouble(o, "temp", s.temp, true);
  addDouble(o, "hum", s.hum, true);
  o.add("\"rssi\":{\"integerValue\":\"%d\"},", s.rssi);
  o.add("\"fw\":{\"stringValue\":\"%s\"},", fwVersion);
  o.add("\"build\":{\"integerValue\":\"%u\"},", (unsigned)fwBuild);
  o.add("\"ip\":{\"stringValue\":\"%s\"}", validIp(s.ip) ? s.ip : "");
  o.add("}},\"updateMask\":{\"fieldPaths\":[\"relays\",\"emergency\",\"soil\",\"temp\",\"hum\",\"rssi\",\"fw\",\"build\",\"ip\"]},");
  o.add("\"updateTransforms\":[{\"fieldPath\":\"lastSeen\",\"setToServerValue\":\"REQUEST_TIME\"}],");
  o.add("\"currentDocument\":{\"exists\":true}}]}");
  if (!o.ok) {
    if (cap) buf[0] = '\0';
    return 0;
  }
  return o.len;
}

}  // namespace cloudpayload
