#pragma once
// ข้อมูลที่จอใช้ + กติกาข้อความ/แจ้งเตือน — ไม่มีโค้ดฮาร์ดแวร์ เทสต์บนคอมได้
// หลักการ: ไม่มีเซ็นเซอร์ = "--" ไม่เดาค่า และไม่บอกว่า "ปกติดี" ถ้าไม่มีค่าให้ดู
#include <ArduinoJson.h>
#include <math.h>
#include <stdint.h>
#include <stdio.h>
#include <string.h>

namespace farm {

enum Metric { SOIL, TEMP, HUM, WATER, LUX, VOLT, METRICS };
enum Type : uint8_t { T_PUMP, T_VALVE, T_FAN, T_LIGHT, T_FOGGER, T_CUSTOM };
enum Mode : uint8_t { M_MANUAL, M_TIME, M_SENSOR, M_AI, M_MIST };
constexpr int CHANNELS = 8, POINTS = 25, GRAPHS = 4;  // กราฟ: SOIL TEMP HUM WATER

struct Channel {
  char name[72] = "";
  bool used = false, on = false, hand = false;
  Type type = T_CUSTOM;
  Mode mode = M_MANUAL;
  int32_t left = -1;  // วินาทีที่เหลือ, -1 = ไม่มีเวลาปิดแน่นอน
  int16_t at = -1;    // นาทีของวัน
  int8_t condMetric = -1;
  char condOp = 0;
  float condValue = NAN;
  char why[48] = "";
};

struct Weather {
  bool ok = false;
  float now = NAN;
  int code = -1, rain = -1;
  int temp[3] = {-99, -99, -99}, pcode[3] = {-1, -1, -1}, prain[3] = {-1, -1, -1};  // เช้า บ่าย ค่ำ
};

struct State {
  bool stopped = false, internet = false, probeOpen = false;  // probeOpen = โพรบดินหลุด
  uint32_t epoch = 0;  // เวลาท้องถิ่น, 0 = นาฬิกากล่องยังไม่ตรง
  int fw = 0;
  float v[METRICS] = {NAN, NAN, NAN, NAN, NAN, NAN};
  Channel ch[CHANNELS];
  Weather wx;
};

struct History {
  bool ok = false;
  uint32_t epoch = 0;
  float d[GRAPHS][POINTS];
};

inline void copyText(char *out, size_t n, const char *s) {
  size_t i = 0;
  for (; s && s[i] && i + 1 < n; i++) out[i] = s[i];
  while (s && s[i] && i > 0 && ((uint8_t)s[i] & 0xC0) == 0x80) i--;  // ไม่ตัดกลางตัวอักษร
  out[i] = 0;
}

inline int8_t metricOf(const char *s) {
  static const char *n[METRICS] = {"soil_moisture", "temperature", "humidity", "water_level", "light", "voltage"};
  for (int i = 0; i < METRICS; i++) if (s && !strcmp(s, n[i])) return (int8_t)i;
  return -1;
}

inline bool parseState(JsonVariantConst j, State &out) {
  if (!(j["ok"] | false) || !j["ch"].is<JsonArrayConst>()) return false;
  State s;
  s.stopped = j["em"] | false;
  s.internet = j["net"] | false;
  s.probeOpen = !strcmp(j["probe"] | "", "open");
  s.epoch = j["t"] | 0U;
  s.fw = j["fw"] | 0;
  static const char *k[METRICS] = {"soil", "temp", "hum", "water", "lux", "volt"};
  for (int i = 0; i < METRICS; i++) s.v[i] = j["s"][k[i]].is<float>() ? j["s"][k[i]].as<float>() : NAN;
  int i = 0;
  for (JsonObjectConst c : j["ch"].as<JsonArrayConst>()) {
    if (i >= CHANNELS) break;
    Channel &d = s.ch[i++];
    const char *name = c["n"] | "";
    d.used = name[0] != 0;
    copyText(d.name, sizeof(d.name), name);
    d.on = c["on"] | false;
    d.hand = c["hand"] | false;
    const char *t = c["ty"] | "", *m = c["m"] | "";
    d.type = !strcmp(t, "pump") ? T_PUMP : !strcmp(t, "valve") ? T_VALVE : !strcmp(t, "fan") ? T_FAN
             : !strcmp(t, "light") ? T_LIGHT : !strcmp(t, "fogger") ? T_FOGGER : T_CUSTOM;
    d.mode = !strcmp(m, "time") ? M_TIME : !strcmp(m, "sensor") ? M_SENSOR : !strcmp(m, "ai") ? M_AI
             : !strcmp(m, "mist") ? M_MIST : M_MANUAL;
    d.left = c["left"] | -1;
    d.at = c["at"] | -1;
    d.condMetric = metricOf(c["cm"] | "");
    d.condOp = (c["co"] | "")[0];
    d.condValue = c["cv"] | NAN;
    copyText(d.why, sizeof(d.why), c["w"] | "");
  }
  JsonObjectConst w = j["wx"];
  if (!w.isNull() && w["now"].is<float>()) {
    s.wx.ok = true;
    s.wx.now = w["now"];
    s.wx.code = w["code"] | -1;
    s.wx.rain = w["rain"] | -1;
    for (int p = 0; p < 3; p++) {
      s.wx.temp[p] = w["p"][p][0] | -99;
      s.wx.pcode[p] = w["p"][p][1] | -1;
      s.wx.prain[p] = w["p"][p][2] | -1;
    }
  }
  out = s;
  return true;
}

inline bool parseHistory(JsonVariantConst j, History &h) {
  if (!(j["ok"] | false)) return false;
  static const char *k[GRAPHS] = {"soil", "temp", "hum", "water"};
  for (int m = 0; m < GRAPHS; m++)
    for (int i = 0; i < POINTS; i++) h.d[m][i] = j[k[m]][i].is<float>() ? j[k[m]][i].as<float>() : NAN;
  h.epoch = j["t"] | 0U;
  h.ok = true;
  return true;
}

// ---------- แจ้งเตือน (เกณฑ์เดียวกับแอป: alert_rules.dart) ----------
enum AlertKind { A_WATER, A_PROBE, A_SOIL, A_HOT, ALERTS };
struct AlertRow {
  int8_t kind = -1;  // -1 = ว่าง
  bool active = false;
  uint32_t at = 0;
  float from = NAN, value = NAN;
};

struct Alerts {
  bool on[ALERTS] = {false};
  uint32_t since[ALERTS] = {0};
  float worst[ALERTS] = {NAN, NAN, NAN, NAN};
  AlertRow done[3];  // เรื่องที่จบแล้ว ใหม่สุดก่อน

  static float valueOf(const State &s, int k) {
    if (k == A_PROBE) return s.probeOpen ? 0 : 1;
    return s.v[k == A_WATER ? WATER : k == A_SOIL ? SOIL : TEMP]; }
  void feed(const State &s) {
    for (int k = 0; k < ALERTS; k++) {
      const float v = valueOf(s, k);
      if (isnan(v)) { on[k] = false; continue; }  // เซ็นเซอร์หลุด: ไม่ค้างคำเตือนเก่า
      const bool bad = k == A_WATER ? v < 15 : k == A_PROBE ? v < 0.5f : k == A_SOIL ? v < 25 : v >= 38;
      const bool good = k == A_WATER ? v >= 20 : k == A_PROBE ? v >= 0.5f : k == A_SOIL ? v >= 30 : v <= 37;
      if (!on[k] && bad) { on[k] = true; since[k] = s.epoch; worst[k] = v; }
      else if (on[k] && good) {
        on[k] = false;
        done[2] = done[1];
        done[1] = done[0];
        done[0].kind = (int8_t)k;
        done[0].at = s.epoch;
        done[0].from = worst[k];
        done[0].value = v;
      }
      if (on[k] && (k == A_HOT ? v > worst[k] : v < worst[k])) worst[k] = v;
    }
  }
  int count() const { int n = 0; for (bool b : on) n += b; return n; }
  int first() const { for (int k = 0; k < ALERTS; k++) if (on[k]) return k; return -1; }
};

// ---------- คำบนจอ ----------
enum Tone { TN_OK, TN_WARN, TN_BAD, TN_NONE };
struct Word { const char *text; Tone tone; };

inline Word wordOf(int m, float v) {
  if (isnan(v)) return {"ไม่มี", TN_NONE};
  switch (m) {
    case SOIL: return v < 25 ? Word{"แห้ง", TN_BAD} : v < 35 ? Word{"แห้ง", TN_WARN} : v > 85 ? Word{"แฉะ", TN_WARN} : Word{"ดี", TN_OK};
    case TEMP: return v >= 38 ? Word{"ร้อน", TN_BAD} : v >= 33 ? Word{"ร้อน", TN_WARN} : v < 15 ? Word{"เย็น", TN_WARN} : Word{"ดี", TN_OK};
    case HUM: return v < 40 ? Word{"แห้ง", TN_WARN} : v > 90 ? Word{"ชื้น", TN_WARN} : Word{"ดี", TN_OK};
    case WATER: return v < 15 ? Word{"น้อย", TN_BAD} : v < 30 ? Word{"น้อย", TN_WARN} : Word{"พอ", TN_OK};
    case LUX: return v < 1000 ? Word{"มืด", TN_NONE} : v < 10000 ? Word{"อ่อน", TN_OK} : v > 90000 ? Word{"จัด", TN_WARN} : Word{"แดดดี", TN_OK};
    default: return v < 1 ? Word{"ไม่มี", TN_BAD} : v < 11.3f ? Word{"ต่ำ", TN_WARN} : v > 14.8f ? Word{"สูง", TN_WARN} : Word{"ปกติ", TN_OK};
  }
}

inline void valueText(int m, float v, char *out, size_t n) {
  if (isnan(v)) { snprintf(out, n, "--"); return; }
  if (m == TEMP) snprintf(out, n, "%.1f", v);
  else if (m == LUX) snprintf(out, n, v >= 99950 ? "%.0f" : "%.1f", v / 1000);
  else if (m == VOLT) snprintf(out, n, "%.1f", v);
  else snprintf(out, n, "%.0f", v);
}

inline void leftText(int32_t s, char *out, size_t n) {  // 14:00 หรือ 1:20 ชม.
  if (s < 0) s = 0;
  if (s > 3600) snprintf(out, n, "%d:%02d ชม.", (int)(s / 3600), (int)(s % 3600 / 60));
  else snprintf(out, n, "%d:%02d", (int)(s / 60), (int)(s % 60));
}

inline const char *shortType(Type t) {
  switch (t) {
    case T_PUMP: return "ปั๊ม"; case T_VALVE: return "วาล์วน้ำ"; case T_FAN: return "พัดลม";
    case T_LIGHT: return "ไฟ"; case T_FOGGER: return "พ่นหมอก"; default: return "อุปกรณ์";
  }
}

inline const char *startsWhen(const Channel &c) {
  const bool low = c.condOp == '<';
  switch (c.condMetric) {
    case SOIL: return low ? "เปิดเองเมื่อดินแห้ง" : "เปิดเองเมื่อดินแฉะ";
    case TEMP: return low ? "เปิดเองเมื่อเย็น" : "เปิดเองเมื่อร้อน";
    case HUM: return low ? "เปิดเองเมื่ออากาศแห้ง" : "เปิดเองเมื่ออากาศชื้น";
    case WATER: return low ? "เปิดเองเมื่อน้ำน้อย" : "เปิดเองเมื่อน้ำพอ";
    case LUX: return low ? "เปิดเองเมื่อมืด" : "เปิดเองเมื่อแดดจัด";
    default: return "เปิดเองตามที่ตั้งไว้";
  }
}

// บรรทัดเล็กใต้ชื่ออุปกรณ์
inline void whyText(const Channel &c, char *out, size_t n) {
  if (!c.used) { snprintf(out, n, c.on ? "เปิดอยู่" : "เพิ่มอุปกรณ์ในแอป"); return; }
  if (c.on) {
    if (c.left > 0) {
      char t[24];
      leftText(c.left, t, sizeof(t));
      snprintf(out, n, c.left > 3600 ? "เหลือ %s" : "เหลือ %s นาที", t);
      return;
    }
    if (c.mode == M_MIST) { snprintf(out, n, "กำลังพ่นหมอก"); return; }
    if (c.mode == M_AI) { snprintf(out, n, "AI กำลังรดน้ำ"); return; }
    if (c.mode == M_SENSOR && !isnan(c.condValue)) {
      if (c.condMetric == TEMP && c.condOp == '>') { snprintf(out, n, "ตอนนี้ร้อนเกิน %.0f°", c.condValue); return; }
      if (c.condMetric == SOIL && c.condOp == '<') { snprintf(out, n, "ดินแห้งกว่า %.0f%%", c.condValue); return; }
      if (c.condMetric == LUX && c.condOp == '<') { snprintf(out, n, "ตอนนี้มืดแล้ว"); return; }
    }
    snprintf(out, n, c.mode == M_MANUAL ? "เปิดอยู่" : "ทำงานเองอยู่");
    return;
  }
  if (!strcmp(c.why, "water_low")) snprintf(out, n, "น้ำไม่พอ เติมน้ำก่อน");
  else if (!strcmp(c.why, "paused_by_user") || !strcmp(c.why, "manual_off_active")) snprintf(out, n, "พักไว้ เดี๋ยวทำงานเอง");
  else if (!strcmp(c.why, "clock_invalid")) snprintf(out, n, "นาฬิกากล่องยังไม่ตรง");
  else if (!strncmp(c.why, "sensor_unavailable", 18)) snprintf(out, n, "อ่านเซ็นเซอร์ไม่ได้");
  else if (!strcmp(c.why, "soil_not_rising")) snprintf(out, n, "ตรวจปั๊มกับน้ำในถัง");
  else if (c.mode == M_TIME && c.at >= 0) snprintf(out, n, "เปิดเอง %02d:%02d น.", c.at / 60, c.at % 60);
  else if (c.mode == M_SENSOR) snprintf(out, n, "%s", startsWhen(c));
  else if (c.mode == M_AI) snprintf(out, n, "AI ช่วยรดน้ำ");
  else if (c.mode == M_MIST) snprintf(out, n, "พ่นเองเมื่ออากาศแห้ง");
  else snprintf(out, n, "แตะเพื่อเปิด");
}

// หน้ากำลังทำงาน: บรรทัดเหนือตัวเลขเวลา
inline const char *endsWhen(const Channel &c) {
  if (c.left > 0) return "ปิดเองในอีก";
  if (c.mode == M_SENSOR && c.condMetric == TEMP) return c.condOp == '>' ? "ปิดเองเมื่อเย็นลง" : "ปิดเองเมื่ออุ่นขึ้น";
  if (c.condMetric == SOIL && (c.mode == M_SENSOR)) return "ปิดเองเมื่อดินชื้นพอ";
  if (c.mode == M_AI) return "AI ปิดให้เอง";
  if (c.mode == M_MIST) return "พ่นเป็นช่วงเอง";
  return c.mode == M_MANUAL ? "แตะปุ่มล่างเพื่อปิด" : "ปิดเองตามที่ตั้งไว้";
}

struct Strip { char text[128]; char side[32]; int alert; };
inline bool anyValue(const State &s) { return !(isnan(s.v[SOIL]) && isnan(s.v[TEMP]) && isnan(s.v[HUM]) && isnan(s.v[WATER])); }
inline const char *calmText(const State &s) { return anyValue(s) ? "สวนปกติดี" : "ต่อกล่องอยู่"; }

inline Strip stripOf(const State &s, const Alerts &a) {
  Strip r{};
  r.alert = a.first();
  if (r.alert == A_WATER) { snprintf(r.text, sizeof(r.text), "น้ำใกล้หมด เติมน้ำก่อน"); snprintf(r.side, sizeof(r.side), "เหลือ %.0f%%", s.v[WATER]); return r; }
  if (r.alert == A_PROBE) { snprintf(r.text, sizeof(r.text), "เซ็นเซอร์ดินหลุด งดรดน้ำเอง"); return r; }
  if (r.alert == A_SOIL) { snprintf(r.text, sizeof(r.text), "ดินแห้งมาก ควรรดน้ำ"); snprintf(r.side, sizeof(r.side), "ดิน %.0f%%", s.v[SOIL]); return r; }
  if (r.alert == A_HOT) { snprintf(r.text, sizeof(r.text), "อากาศร้อนจัด"); snprintf(r.side, sizeof(r.side), "%.1f°", s.v[TEMP]); return r; }
  const Channel *run = nullptr;
  int n = 0;
  for (const Channel &c : s.ch) if (c.on) { n++; if (!run || (c.hand && !run->hand)) run = &c; }
  if (run && run->hand && run->left > 0) {
    char t[24];
    leftText(run->left, t, sizeof(t));
    snprintf(r.text, sizeof(r.text), "%sเปิดอยู่ เหลือ %s", shortType(run->type), t);
  } else if (n > 1) snprintf(r.text, sizeof(r.text), "%s เปิดอยู่ %d อย่าง", calmText(s), n);
  else if (run) snprintf(r.text, sizeof(r.text), "%s %sเปิดอยู่", calmText(s), shortType(run->type));
  else snprintf(r.text, sizeof(r.text), "%s", calmText(s));
  if (!isnan(s.v[SOIL])) snprintf(r.side, sizeof(r.side), "ดิน %.0f%%", s.v[SOIL]);
  else if (!isnan(s.v[TEMP])) snprintf(r.side, sizeof(r.side), "%.1f°", s.v[TEMP]);
  return r;
}

inline void clockText(uint32_t epoch, char *out, size_t n) {
  if (!epoch) { snprintf(out, n, "--:--"); return; }
  snprintf(out, n, "%02u:%02u", (unsigned)(epoch / 3600 % 24), (unsigned)(epoch / 60 % 60));
}

inline void dateText(uint32_t epoch, char *out, size_t n) {  // อาทิตย์ 27 ธ.ค.
  if (!epoch) { snprintf(out, n, "นาฬิกากล่องยังไม่ตรง"); return; }
  static const char *wd[7] = {"พฤหัสบดี", "ศุกร์", "เสาร์", "อาทิตย์", "จันทร์", "อังคาร", "พุธ"};  // 1 ม.ค. 1970 = พฤหัส
  static const char *mo[12] = {"ม.ค.", "ก.พ.", "มี.ค.", "เม.ย.", "พ.ค.", "มิ.ย.", "ก.ค.", "ส.ค.", "ก.ย.", "ต.ค.", "พ.ย.", "ธ.ค."};
  const uint32_t days = epoch / 86400;
  // วันที่จากจำนวนวัน (Howard Hinnant, civil_from_days)
  const uint32_t z = days + 719468, era = z / 146097, doe = z - era * 146097;
  const uint32_t yoe = (doe - doe / 1460 + doe / 36524 - doe / 146096) / 365;
  const uint32_t doy = doe - (365 * yoe + yoe / 4 - yoe / 100), mp = (5 * doy + 2) / 153;
  const uint32_t d = doy - (153 * mp + 2) / 5 + 1, m = mp < 10 ? mp + 3 : mp - 9;
  snprintf(out, n, "%s %u %s", wd[days % 7], (unsigned)d, mo[m - 1]);
}

inline bool wet(int code, int rain) { return code >= 51 || rain >= 50; }
inline int partNow(uint32_t epoch) { const int h = epoch ? (int)(epoch / 3600 % 24) : 12; return h < 12 ? 0 : h < 18 ? 1 : 2; }
inline bool nightNow(uint32_t epoch) { const int h = epoch ? (int)(epoch / 3600 % 24) : 12; return h < 6 || h >= 18; }
// ช่วงที่ควรบอกผู้ใช้: ช่วงแรกของวันที่เหลือซึ่งน่าจะมีฝน ไม่มีก็ช่วงปัจจุบัน
inline int rainPart(const Weather &w, uint32_t epoch) {
  const int p = partNow(epoch);
  for (int i = p; i < 3; i++) if (w.prain[i] >= 50) return i;
  return p;
}
inline const char *skyText(const Weather &w, uint32_t epoch) {
  static const char *rain[3] = {"เช้านี้มีฝน", "บ่ายนี้มีฝน", "ค่ำนี้มีฝน"};
  if (!w.ok) return "ยังไม่มีพยากรณ์";
  if (w.code >= 51) return "ตอนนี้มีฝน";
  const int p = rainPart(w, epoch);
  if (w.prain[p] >= 50) return rain[p];
  return w.code <= 2 ? "ฟ้าโปร่ง" : "เมฆมาก";
}

}  // namespace farm
