#pragma once
// รูปแบบบันทึกข้อมูลฟาร์ม (CSV) สำหรับเทรนโมเดล AI — ไม่มีโค้ดฮาร์ดแวร์ เทสต์บนคอมได้
#include <math.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

namespace datalog {

static constexpr uint32_t LOG_INTERVAL_SEC = 600;          // 10 นาทีต่อแถว
static constexpr uint32_t LOG_ROTATE_BYTES = 4UL * 1024UL * 1024UL;
static constexpr size_t LOG_CHUNK_MAX = 12000;              // ส่งทีละไม่เกินนี้ (ผ่านท่อเน็ตได้)
static constexpr uint8_t LOG_CHANNELS = 8;
static constexpr const char *LOG_HEADER =
    "# smartfarm-log v2 interval_s=600 t=local_epoch vpd_kpa=from_avg_temp_hum\n"
    "t,temp_c,hum_pct,soil_pct,vpd_kpa,on1_s,on2_s,on3_s,on4_s,on5_s,on6_s,on7_s,on8_s,emergency,lux,vbus_v,water_pct\n";

// VPD (kPa) จากอุณหภูมิอากาศและความชื้นสัมพัทธ์ (สมการ Tetens, FAO-56 eq.11)
inline float vpdKpa(float tempC, float rhPct) {
  if (isnan(tempC) || isnan(rhPct) || rhPct < 0.0f || rhPct > 100.0f) return NAN;
  const float es = 0.6108f * expf(17.27f * tempC / (tempC + 237.3f));
  return es * (1.0f - rhPct / 100.0f);
}

// สะสมค่าทุกวินาที แล้วเฉลี่ยเมื่อครบรอบ
struct Accumulator {
  double tempSum = 0, humSum = 0, soilSum = 0, luxSum = 0, vbusSum = 0, waterSum = 0;
  uint32_t tempN = 0, humN = 0, soilN = 0, luxN = 0, vbusN = 0, waterN = 0;
  uint32_t onSec[LOG_CHANNELS] = {0};
  bool emergency = false;

  void add(uint8_t relayMask, float temp, float hum, float soil, bool em,
           float lux = NAN, float vbus = NAN, float water = NAN) {
    if (!isnan(lux)) { luxSum += lux; luxN++; }
    if (!isnan(vbus)) { vbusSum += vbus; vbusN++; }
    if (!isnan(water)) { waterSum += water; waterN++; }
    if (!isnan(temp)) { tempSum += temp; tempN++; }
    if (!isnan(hum)) { humSum += hum; humN++; }
    if (!isnan(soil)) { soilSum += soil; soilN++; }
    for (uint8_t i = 0; i < LOG_CHANNELS; i++)
      if (relayMask & (1U << i)) onSec[i]++;
    if (em) emergency = true;
  }
  void reset() { *this = Accumulator(); }
};

inline void fmtValue(char *out, size_t n, double sum, uint32_t count, int decimals) {
  if (count == 0) { out[0] = '\0'; return; }
  snprintf(out, n, "%.*f", decimals, sum / count);
}

// หนึ่งแถว CSV (คืนความยาว, 0 = buffer ไม่พอ) ค่าที่ไม่มีเซ็นเซอร์ปล่อยว่าง
inline size_t formatRow(char *buf, size_t n, uint32_t epochLocal, const Accumulator &a) {
  char t[12], h[12], s[12], v[12];
  fmtValue(t, sizeof(t), a.tempSum, a.tempN, 1);
  fmtValue(h, sizeof(h), a.humSum, a.humN, 1);
  fmtValue(s, sizeof(s), a.soilSum, a.soilN, 1);
  const float vp = (a.tempN && a.humN) ? vpdKpa((float)(a.tempSum / a.tempN), (float)(a.humSum / a.humN)) : NAN;
  if (isnan(vp)) v[0] = '\0'; else snprintf(v, sizeof(v), "%.2f", vp);
  int len = snprintf(buf, n, "%lu,%s,%s,%s,%s", (unsigned long)epochLocal, t, h, s, v);
  if (len < 0 || (size_t)len >= n) return 0;
  for (uint8_t i = 0; i < LOG_CHANNELS; i++) {
    const int w = snprintf(buf + len, n - len, ",%lu", (unsigned long)a.onSec[i]);
    if (w < 0 || (size_t)(len + w) >= n) return 0;
    len += w;
  }
  char lx[12], vb[12], wt[12];
  fmtValue(lx, sizeof(lx), a.luxSum, a.luxN, 0);
  fmtValue(vb, sizeof(vb), a.vbusSum, a.vbusN, 2);
  fmtValue(wt, sizeof(wt), a.waterSum, a.waterN, 0);
  const int w = snprintf(buf + len, n - len, ",%d,%s,%s,%s\n", a.emergency ? 1 : 0, lx, vb, wt);
  if (w < 0 || (size_t)(len + w) >= n) return 0;
  return (size_t)(len + w);
}

// ค่าเฉลี่ยรายชั่วโมง 24 ชั่วโมงล่าสุด (จุดที่ 24 = ตอนนี้) สำหรับกราฟบนจอ
struct DayHistory {
  static constexpr int POINTS = 25;
  static constexpr int METRICS = 4;  // soil, temp, hum, water
  uint32_t now = 0;
  float sum[METRICS][POINTS] = {{0}};
  uint16_t n[METRICS][POINTS] = {{0}};

  void addRow(const char *line) {
    uint32_t t = 0;
    const char *p = line;
    if (*p < '0' || *p > '9') return;
    for (; *p >= '0' && *p <= '9'; p++) t = t * 10 + (uint32_t)(*p - '0');
    if (*p != ',' || t == 0 || t > now) return;
    const uint32_t back = (now - t + 1800UL) / 3600UL;
    if (back >= (uint32_t)POINTS) return;
    const int slot = POINTS - 1 - (int)back;
    for (int col = 1; *p == ','; col++) {
      p++;
      const int m = col == 3 ? 0 : col == 1 ? 1 : col == 2 ? 2 : col == 16 ? 3 : -1;
      char *end = nullptr;
      const float v = strtof(p, &end);
      if (m >= 0 && end != p) { sum[m][slot] += v; n[m][slot]++; }
      while (*p && *p != ',') p++;
    }
  }
  float at(int metric, int slot) const {
    return n[metric][slot] ? sum[metric][slot] / n[metric][slot] : NAN;
  }
};

}  // namespace datalog
