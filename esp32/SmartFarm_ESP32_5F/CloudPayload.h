#pragma once
// ส่วนที่ไม่พึ่ง Arduino ของ CloudReporter: ตัดสินใจว่าควรส่งไหม + สร้าง body ของ Firestore REST
// แยกไว้เพื่อทดสอบบนเครื่อง PC ได้ (esp32/tests/test_cloud_payload.cpp)
#include <stdarg.h>
#include <stdint.h>
#include <stdio.h>
#include <string.h>
#include <math.h>
#include <time.h>

struct CloudSnapshot {
  uint8_t relayMask = 0;   // bit0 = CH1
  bool emergency = false;
  float soil = NAN;        // %
  float temp = NAN;        // °C
  float hum = NAN;         // %
  int rssi = 0;            // dBm (ไม่ใช้ตัดสินว่าเปลี่ยน)
  float water = NAN;       // ระดับน้ำ %
  float volts = NAN;       // แรงดันไฟเลี้ยง V
  float lux = NAN;         // แสง
  char ip[16] = "";        // IP ในบ้าน ให้แอปแตะการ์ดแล้วคุยกับกล่องตรงได้
};

// คำสั่งจากแอป (Firestore devices/{id}.cmd) — กล่องรับแล้วสั่งรีเลย์ใน loop()
struct CloudCommand {
  char id[25] = "";
  uint8_t channel = 0;   // 0 = CH1
  bool on = false;
  uint32_t seconds = 0;  // เวลาที่ค้างตามคำสั่ง ก่อนกลับไปใช้ตารางเดิม (รีเลย์ที่สั่งเปิดจะดับเอง)
};

// ผลการทำตามคำสั่ง เขียนกลับที่ devices/{id}.ack
struct CloudAck {
  bool pending = false;
  char id[25] = "";
  bool ok = false;
  char reason[24] = "";
};

static constexpr uint32_t CLOUD_CMD_MIN_SECONDS = 30;
static constexpr uint32_t CLOUD_CMD_MAX_SECONDS = 3600;       // สั่งเปิดจากไกลได้นานสุด 1 ชั่วโมง
static constexpr int64_t CLOUD_CMD_MAX_AGE_SEC = 90;          // คำสั่งเก่ากว่านี้ไม่ทำ (กล่องเพิ่งกลับมาออนไลน์)
static constexpr int64_t CLOUD_LIVE_WINDOW_SEC = 120;         // แอปเปิดอยู่ -> กล่องถี่ขึ้น
static constexpr uint32_t CLOUD_POLL_LIVE_MS = 1500;   // แอปเปิดอยู่: ใช้การเชื่อมต่อเดิม (keep-alive) จึงถามถี่ได้
static constexpr uint32_t CLOUD_POLL_IDLE_MS = 8000;    // ไม่มีใครเปิดแอป: ประหยัดโควตาอ่าน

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
         floatMoved(now.hum, sent.hum, 3.0f) ||
         floatMoved(now.water, sent.water, 5.0f);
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

// วันที่ (UTC) -> วินาทีตั้งแต่ 1970 ไม่พึ่ง timegm/ไทม์โซนของบอร์ด
inline int64_t daysFromCivil(int y, unsigned m, unsigned d) {
  y -= m <= 2;
  const int era = (y >= 0 ? y : y - 399) / 400;
  const unsigned yoe = (unsigned)(y - era * 400);
  const unsigned doy = (153 * (m + (m > 2 ? -3 : 9)) + 2) / 5 + d - 1;
  const unsigned doe = yoe * 365 + yoe / 4 - yoe / 100 + doy;
  return (int64_t)era * 146097 + (int64_t)doe - 719468;
}

inline bool epochFromParts(int y, int mo, int d, int h, int mi, int sec, int64_t &out) {
  if (y < 2020 || y > 2100 || mo < 1 || mo > 12 || d < 1 || d > 31 || h < 0 || h > 23 ||
      mi < 0 || mi > 59 || sec < 0 || sec > 60)
    return false;
  out = daysFromCivil(y, (unsigned)mo, (unsigned)d) * 86400LL + h * 3600 + mi * 60 + sec;
  return true;
}

// "2026-12-06T04:05:00.123Z" (Firestore timestampValue)
inline bool parseIsoUtc(const char *s, int64_t &out) {
  if (!s) return false;
  int y, mo, d, h, mi, sec;
  char t = 0;
  if (sscanf(s, "%4d-%2d-%2d%c%2d:%2d:%2d", &y, &mo, &d, &t, &h, &mi, &sec) != 7) return false;
  if (t != 'T') return false;
  return epochFromParts(y, mo, d, h, mi, sec, out);
}

// "Sun, 06 Dec 2026 04:05:00 GMT" (หัว Date ของ HTTP)
inline bool parseHttpDate(const char *s, int64_t &out) {
  if (!s) return false;
  static const char *months[] = {"Jan", "Feb", "Mar", "Apr", "May", "Jun",
                                 "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"};
  int d, y, h, mi, sec;
  char mon[4] = "";
  if (sscanf(s, "%*3s, %2d %3s %4d %2d:%2d:%2d", &d, mon, &y, &h, &mi, &sec) != 6) return false;
  int mo = 0;
  for (int i = 0; i < 12; ++i)
    if (strcmp(mon, months[i]) == 0) mo = i + 1;
  if (mo == 0) return false;
  return epochFromParts(y, mo, d, h, mi, sec, out);
}

// คำสั่งต้องสดและไม่มาจากอนาคตเกินจริง (นาฬิกาเซิร์ฟเวอร์เดียวกันทั้งคู่)
inline bool commandFresh(int64_t cmdEpoch, int64_t nowEpoch) {
  const int64_t age = nowEpoch - cmdEpoch;
  return age >= -30 && age <= CLOUD_CMD_MAX_AGE_SEC;
}

inline uint32_t clampSeconds(int64_t v) {
  if (v < (int64_t)CLOUD_CMD_MIN_SECONDS) return CLOUD_CMD_MIN_SECONDS;
  if (v > (int64_t)CLOUD_CMD_MAX_SECONDS) return CLOUD_CMD_MAX_SECONDS;
  return (uint32_t)v;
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
                              const char *fwVersion, uint32_t fwBuild,
                              const CloudAck *ack = nullptr, bool withExt = false) {
  const bool withAck = ack && ack->pending;
  if (!safeToken(projectId, 63) || !safeToken(docId, 40) || !safeToken(fwVersion, 48) ||
      (withAck && (!safeToken(ack->id, 24) || !safeToken(ack->reason[0] ? ack->reason : "ok", 23)))) {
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
  if (withExt) {  // ต้องใช้กฎ Firestore รุ่นที่อนุญาตฟิลด์ ext
    o.add(",\"ext\":{\"mapValue\":{\"fields\":{");
    addDouble(o, "water", s.water, true);
    addDouble(o, "volts", s.volts, true);
    addDouble(o, "lux", s.lux, false);
    o.add("}}}");
  }
  if (withAck) {
    o.add(",\"ack\":{\"mapValue\":{\"fields\":{\"id\":{\"stringValue\":\"%s\"},\"ok\":{\"booleanValue\":%s},\"reason\":{\"stringValue\":\"%s\"}}}}",
          ack->id, ack->ok ? "true" : "false", ack->reason);
  }
  o.add("}},\"updateMask\":{\"fieldPaths\":[\"relays\",\"emergency\",\"soil\",\"temp\",\"hum\",\"rssi\",\"fw\",\"build\",\"ip\"%s%s]},",
        withExt ? ",\"ext\"" : "", withAck ? ",\"ack\"" : "");
  o.add("\"updateTransforms\":[{\"fieldPath\":\"lastSeen\",\"setToServerValue\":\"REQUEST_TIME\"}],");
  o.add("\"currentDocument\":{\"exists\":true}}]}");
  if (!o.ok) {
    if (cap) buf[0] = '\0';
    return 0;
  }
  return o.len;
}


// ---- ท่อ rpc: ตรวจ path และแยกคำขอรวม (เทสต์บนเครื่องคอมได้) ----
static constexpr size_t RPC_PATH_MAX = 160;
static constexpr size_t RPC_BATCH_MAX = 4;

// อนุญาตเฉพาะ API ของแอป ห้ามเส้นทางที่เปลี่ยน Wi-Fi/คลาวด์/เฟิร์มแวร์ผ่านเน็ต
inline bool rpcPathAllowed(const char *p, size_t len) {
  if (!p || len < 5 || len > RPC_PATH_MAX || strncmp(p, "/api/", 5) != 0) return false;
  for (size_t i = 0; i < len; i++) {
    const char c = p[i];
    const bool ok = (c >= 'a' && c <= 'z') || (c >= 'A' && c <= 'Z') || (c >= '0' && c <= '9') ||
                    c == '/' || c == '_' || c == '-' || c == '.' || c == '?' || c == '=' ||
                    c == '&' || c == '%';
    if (!ok) return false;
    if (c == '.' && i + 1 < len && p[i + 1] == '.') return false;
  }
  // อัปเดตออนไลน์: กล่องดาวน์โหลดเองจากที่อยู่ตายตัวและตรวจ SHA-256 จึงให้เจ้าของสั่งจากไกลได้
  // ส่วนการส่งไฟล์เฟิร์มแวร์ตรง (/api/v3/ota) ทำได้ในบ้านเท่านั้น
  static const char *otaOk[] = {"/api/v3/ota/status", "/api/v3/ota/check", "/api/v3/ota/install"};
  for (const char *a : otaOk) if (len == strlen(a) && strncmp(p, a, len) == 0) return true;
  static const char *blocked[] = {"/api/v3/ota", "/api/v3/cloud", "/api/wifi", "/api/v3/pair"};
  for (const char *b : blocked) {
    const size_t bl = strlen(b);
    if (len >= bl && strncmp(p, b, bl) == 0) return false;
  }
  return true;
}

inline bool rpcPathAllowed(const char *p) { return p && rpcPathAllowed(p, strlen(p)); }

// "/api/a,/api/b" -> out[0..n) ; คืนจำนวน path หรือ 0 ถ้ามีอันไหนไม่ผ่าน
inline size_t splitBatchPaths(const char *p, char out[][RPC_PATH_MAX + 1], size_t max) {
  if (!p || !*p) return 0;
  size_t n = 0;
  const char *start = p;
  for (const char *q = p;; q++) {
    if (*q == ',' || *q == '\0') {
      const size_t len = (size_t)(q - start);
      if (n >= max || !rpcPathAllowed(start, len)) return 0;
      memcpy(out[n], start, len);
      out[n][len] = '\0';
      n++;
      if (*q == '\0') break;
      start = q + 1;
    }
  }
  return n;
}

}  // namespace cloudpayload
