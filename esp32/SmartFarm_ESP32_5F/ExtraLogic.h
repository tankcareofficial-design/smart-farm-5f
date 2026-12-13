#pragma once
// การแปลงค่าเซ็นเซอร์เสริม (ไม่ผูกฮาร์ดแวร์ ทดสอบบนคอมได้)
// VEML7700 (แสง), INA226 (แรงดัน), JSN-SR04T (ระยะ/ระดับน้ำ), ความชื้นดิน (ADC)
#include <math.h>
#include <stdint.h>

namespace extra {

// ---- VEML7700: gain x1/8, integration 25 ms (รองรับแดดจัด ~120k lux) ----
// ความละเอียด 0.4608 lx/count ที่ gain 1/8 + 100 ms (Vishay AN 84323) → 25 ms คูณ 4 = 1.8432
// เหนือ 1000 lx ต้องแก้ความไม่เป็นเส้นตรงด้วยพหุนามของ Vishay
static constexpr uint16_t VEML_CONFIG = 0x1300;  // ALS_GAIN=10 (x1/8), ALS_IT=1100 (25 ms), เปิดเครื่อง
static constexpr float VEML_LUX_PER_COUNT = 1.8432f;
inline float vemlLux(uint16_t raw) {
  const double l = (double)raw * VEML_LUX_PER_COUNT;
  if (l <= 1000.0) return (float)l;
  return (float)(6.0135e-13 * l * l * l * l - 9.3924e-9 * l * l * l + 8.1488e-5 * l * l + 1.0023 * l);
}

// ---- INA226: แรงดันบัส (reg 0x02) LSB 1.25 mV ----
inline float ina226Volts(uint16_t raw) { return (float)raw * 0.00125f; }

// ---- JSN-SR04T: เวลา echo (µs) → ซม. ชดเชยความเร็วเสียงตามอุณหภูมิ ----
// โซนบอด ~25 ซม. ช่วงใช้งาน 20–600 ซม. นอกช่วง = NAN
inline float jsnDistanceCm(uint32_t echoUs, float tempC) {
  if (echoUs == 0) return NAN;
  const float t = isnan(tempC) ? 25.0f : tempC;
  const float c = 331.3f + 0.606f * t;  // m/s
  const float cm = (float)echoUs * 1e-6f * c * 100.0f / 2.0f;
  if (cm < 20.0f || cm > 600.0f) return NAN;
  return cm;
}

// มัธยฐานของค่าที่ใช้ได้ (ไม่นับ NAN) ต้องมี >= minValid ค่า
inline float medianValid(const float *v, int n, int minValid) {
  float a[16];
  int m = 0;
  for (int i = 0; i < n && i < 16; i++) if (!isnan(v[i])) a[m++] = v[i];
  if (m < minValid || m == 0) return NAN;
  for (int i = 1; i < m; i++) {
    const float k = a[i];
    int j = i - 1;
    while (j >= 0 && a[j] > k) { a[j + 1] = a[j]; j--; }
    a[j + 1] = k;
  }
  return (m % 2) ? a[m / 2] : (a[m / 2 - 1] + a[m / 2]) / 2.0f;
}

// ระดับน้ำ %: ระยะจากหัวเซ็นเซอร์ถึงผิวน้ำ ยิ่งไกลยิ่งน้ำน้อย
inline float waterPercent(float distCm, float emptyCm, float fullCm) {
  if (isnan(distCm) || !(emptyCm > fullCm + 5.0f)) return NAN;
  float p = (emptyCm - distCm) * 100.0f / (emptyCm - fullCm);
  if (p < 0.0f) p = 0.0f;
  if (p > 100.0f) p = 100.0f;
  return p;
}

// ขา ADC ลอย/ไม่ได้ต่อ อ่านได้ค่าต่ำมาก (หลักสิบ) ส่วนเซ็นเซอร์ที่ต่ออยู่ไม่ลงต่ำกว่านี้ -> ถือว่าไม่มีเซ็นเซอร์
inline bool soilRawPlausible(float raw) { return !isnan(raw) && raw >= 100.0f; }

// ขาลอยจะตามตัวดึงภายใน: ดึงลง (pulldown) ได้ต่ำ ดึงขึ้น (pullup) ได้สูง ต่างกันมาก
// เซ็นเซอร์ที่ต่ออยู่ขับขาเอง อ่านทั้งสองแบบได้ค่าใกล้กัน -> ถือว่ามีเซ็นเซอร์จริง
static constexpr float SOIL_PULL_MAX_DELTA = 800.0f;
inline bool soilDrivenBySensor(float rawPulldown, float rawPullup) {
  if (isnan(rawPulldown) || isnan(rawPullup)) return false;
  const float d = rawPullup - rawPulldown;
  return (d < 0 ? -d : d) < SOIL_PULL_MAX_DELTA;
}

// ความชื้นดิน %: ค่าแห้ง/เปียกจากการคาลิเบรต (ค่าแห้งสูงกว่าเปียกสำหรับเซ็นเซอร์แบบความต้านทาน/ capacitive)
inline float soilPercent(float raw, float dry, float wet) {
  if (isnan(raw) || dry == wet) return NAN;
  float p = (raw - dry) * 100.0f / (wet - dry);
  if (p < 0.0f) p = 0.0f;
  if (p > 100.0f) p = 100.0f;
  return p;
}

}  // namespace extra
