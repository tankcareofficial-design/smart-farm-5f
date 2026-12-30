#pragma once
// สมอง AI รดน้ำในกล่อง (ไม่ผูกฮาร์ดแวร์ ทดสอบบนคอมได้)
// หลัก FAO-56: รดเมื่อน้ำที่พืชใช้ไปแล้ว (depletion) ถึงสัดส่วน p ของน้ำที่ดินเก็บได้ (TAW)
//   p ปรับตามความร้อน: p_adj = p + 0.04 (5 - ETc)  (FAO-56 Table 22 footnote)
//   นาทีรด = น้ำที่ต้องเติม (mm) / อัตราให้น้ำ (mm/นาที)
// กฎความปลอดภัย/ประหยัด: เซ็นเซอร์พัง → ไม่สั่ง, ฉุกเฉิน/สั่งมือ/ตารางเวลา → ไม่แตะ,
//   ฝนน่าจะตก → รอ (ยกเว้นแห้งมาก), กลางคืน → รอ (ยกเว้นแห้งมาก), หลังรดพักให้น้ำซึม 30 นาที
#include <math.h>
#include <stdint.h>
#include "RobustLogic.h"

namespace brain {

struct Crop {
  const char *key;
  float p;   // สัดส่วนที่ใช้ได้ก่อนพืชเครียด (FAO-56 Table 22; ผักบุ้ง = ASSUMPTION)
  float zr;  // ความลึกราก m (แปลงยกร่องตื้น)
};

static constexpr Crop CROPS[] = {
    {"water_spinach", 0.35f, 0.30f},  // ผักบุ้งจีน (ASSUMPTION: ใกล้ผักใบรากตื้น)
    {"kale", 0.45f, 0.50f},           // คะน้า (ตัวแทน: Cabbage)
    {"lettuce", 0.30f, 0.30f},        // ผักสลัด
    {"chili", 0.30f, 0.50f},          // พริก (ตัวแทน: Sweet pepper)
    {"tomato", 0.40f, 0.70f},         // มะเขือเทศ
    {"other", 0.40f, 0.40f},          // อื่นๆ
};
static constexpr uint8_t CROP_COUNT = sizeof(CROPS) / sizeof(CROPS[0]);

// ดินร่วน (loam): ความชื้นที่ความจุสนาม / จุดเหี่ยวถาวร m3/m3 (ใช้ค่าเดียวกับตัวจำลอง ai/sim)
static constexpr float SOIL_FC = 0.270f, SOIL_WP = 0.117f;

struct Config {
  bool enabled = false;
  uint8_t channel = 0;   // รีเลย์ 0–7
  uint8_t crop = 0;
  bool act = false;      // false = โหมดเงา (คิดและแนะนำ แต่ไม่สั่งรีเลย์)
  float flowLpm = 4.0f;  // อัตราไหลปั๊ม ลิตร/นาที
  float areaM2 = 1.0f;   // พื้นที่แปลงที่ปั๊มรด
};

inline void clamp(Config &c) {
  if (c.channel > 7) c.channel = 0;
  if (c.crop >= CROP_COUNT) c.crop = 0;
  if (!(c.flowLpm >= 0.2f && c.flowLpm <= 100.0f)) c.flowLpm = 4.0f;
  if (!(c.areaM2 >= 0.1f && c.areaM2 <= 1000.0f)) c.areaM2 = 1.0f;
}

struct Input {
  float soilPct = NAN;     // 0–100 (0 = ค่าแห้งที่คาลิเบรต, 100 = เปียก ≈ ความจุสนาม)
  float temp = NAN;
  float hum = NAN;
  int hour = -1;           // -1 = นาฬิกาใช้ไม่ได้
  int rainProb = -1;       // % ฝนใน 3 ชม. ข้างหน้า, -1 = ยังไม่มีพยากรณ์
  bool emergency = false;
  bool manual = false;
  bool waterLow = false;   // น้ำในถังหมด ห้ามเดินปั๊ม
  bool busy = false;       // ช่องนี้ถูกตารางเวลาหรือพ่นหมอกใช้อยู่
};

enum class Action : uint8_t {
  Off, NoSensor, LockEmergency, LockManual, LockBusy,
  Ok,         // ดินยังชื้นพอ
  Water,      // ถึงจุดต้องรด (โหมดเงา = แนะนำ / โหมดจริง = เริ่มรด)
  Watering,   // กำลังรด
  HoldRain,   // ถึงจุดแล้วแต่ฝนน่าจะตก
  HoldNight,  // ถึงจุดแล้วแต่เป็นกลางคืน
  Soak,       // เพิ่งรด รอให้น้ำซึม
  HoldWater,  // น้ำในถังหมด รอเติม
  CheckPump,  // รดหลายรอบแล้วดินไม่ชื้นขึ้น: หยุดรอให้คนตรวจปั๊ม/เซ็นเซอร์
};

inline const char *actionText(Action a) {
  switch (a) {
    case Action::Off: return "off";
    case Action::NoSensor: return "no_sensor";
    case Action::LockEmergency: return "lock_emergency";
    case Action::LockManual: return "lock_manual";
    case Action::LockBusy: return "lock_busy";
    case Action::Ok: return "ok";
    case Action::Water: return "water";
    case Action::Watering: return "watering";
    case Action::HoldRain: return "hold_rain";
    case Action::HoldNight: return "hold_night";
    case Action::Soak: return "soak";
    case Action::HoldWater: return "water_low";
    case Action::CheckPump: return "check_pump";
  }
  return "?";
}

struct Decision {
  Action action = Action::Off;
  bool relayOn = false;
  float depletion = NAN;  // 0–1 น้ำที่ใช้ไปแล้ว (สัดส่วนของ TAW)
  float pBase = NAN, pAdj = NAN;
  float etcEst = NAN;     // mm/วัน (ประมาณจากอุณหภูมิ)
  float tawMm = NAN;
  float minutes = 0;      // นาทีที่ควรรด (ถ้ารดตอนนี้)
  float waterL = 0;       // ลิตรที่จะใช้
  uint8_t confidence = 0; // 50–99: ยิ่งห่างจากจุดตัดสินใจยิ่งมั่นใจ
  uint32_t remainS = 0;   // เหลือกี่วินาที (กำลังรด / รอซึม)
  bool changed = false;
};

static constexpr uint32_t SOAK_S = 1800;       // พักหลังรด 30 นาที
static constexpr uint8_t NO_EFFECT_ROUNDS = 3;     // รดกี่รอบแล้วดินไม่ขึ้น 3% จึงหยุด
static constexpr uint32_t NO_EFFECT_LOCK_MS = 6UL * 3600UL * 1000UL;
static constexpr float SEVERE_EXTRA = 0.20f;   // แห้งเกินจุด +20% = แห้งมาก รดแม้ฝน/กลางคืน
static constexpr int RAIN_HOLD_PCT = 60;
static constexpr float MAX_MINUTES = 20.0f;

// ETc แบบหยาบจากอุณหภูมิอากาศ (ใช้ปรับ p เท่านั้น): 25°C≈4, +0.3 ต่อองศา, จำกัด 2–8 mm/วัน
inline float etcFromTemp(float t) {
  if (isnan(t)) return 5.0f;
  float e = 4.0f + (t - 25.0f) * 0.3f;
  return e < 2.0f ? 2.0f : (e > 8.0f ? 8.0f : e);
}

class Logic {
 public:
  Decision step(const Config &cfg, const Input &in, uint32_t nowS) {
    Decision d = decide(cfg, in, nowS);
    d.changed = d.action != _last;
    _last = d.action;
    return d;
  }
  bool watering() const { return _watering; }
  void userChanged() { _guard.reset(); _judge = false; }  // ผู้ใช้แก้ค่า/แก้ปั๊มแล้ว ให้ลองใหม่ได้
  uint32_t lastWaterEndS() const { return _lastEnd; }

 private:
  bool _watering = false;
  uint32_t _wateringEnd = 0, _lastEnd = 0;
  bool _hasEnded = false;
  bool _judge = false;  // รอวัดผลหลังน้ำซึม
  robust::NoEffectGuard _guard{NO_EFFECT_ROUNDS, 3.0f, NO_EFFECT_LOCK_MS};
  Action _last = Action::Off;

  void stop(uint32_t nowS) {
    if (_watering) { _watering = false; _lastEnd = nowS; _hasEnded = true; }
  }

  Decision decide(const Config &cfg, const Input &in, uint32_t nowS) {
    Decision d;
    const Crop &crop = CROPS[cfg.crop < CROP_COUNT ? cfg.crop : 0];
    d.pBase = crop.p;
    d.tawMm = 1000.0f * (SOIL_FC - SOIL_WP) * crop.zr;
    d.etcEst = etcFromTemp(in.temp);
    float p = crop.p + 0.04f * (5.0f - d.etcEst);
    if (p < 0.10f) p = 0.10f;
    if (p > 0.80f) p = 0.80f;
    d.pAdj = p;

    if (!cfg.enabled) { stop(nowS); d.action = Action::Off; return d; }
    if (in.emergency) { stop(nowS); d.action = Action::LockEmergency; return d; }
    if (in.manual) { stop(nowS); d.action = Action::LockManual; return d; }
    if (in.busy) { stop(nowS); d.action = Action::LockBusy; return d; }
    if (in.waterLow) {  // รอบที่ถูกตัดกลางทางไม่นับว่ารดไม่ได้ผล และไม่ต้องรอซึม
      if (_watering) { _watering = false; _judge = false; _guard.reset(); }
      d.action = Action::HoldWater;
      return d;
    }
    if (isnan(in.soilPct) || in.soilPct < 0.0f || in.soilPct > 100.0f) {
      stop(nowS); d.action = Action::NoSensor; return d;
    }
    float dep = 1.0f - in.soilPct / 100.0f;
    if (dep < 0.0f) dep = 0.0f;
    d.depletion = dep;
    const float mmPerMin = cfg.flowLpm / cfg.areaM2;
    float mins = dep * d.tawMm / mmPerMin;
    if (mins > MAX_MINUTES) mins = MAX_MINUTES;
    if (mins < 1.0f) mins = 1.0f;
    d.minutes = mins;
    d.waterL = mins * cfg.flowLpm;
    const float margin = fabsf(dep - p) / p;  // ห่างจากจุดตัดสินใจกี่เท่าของ p
    int conf = 50 + (int)(margin * 100.0f);
    d.confidence = (uint8_t)(conf > 99 ? 99 : conf);

    if (_watering) {
      if (nowS >= _wateringEnd || in.soilPct >= 95.0f) { stop(nowS); }
      else {
        d.action = Action::Watering; d.relayOn = true; d.remainS = _wateringEnd - nowS; return d;
      }
    }
    if (_hasEnded && nowS - _lastEnd < SOAK_S) {
      d.action = Action::Soak; d.remainS = SOAK_S - (nowS - _lastEnd); return d;
    }
    if (_judge) { _judge = false; _guard.onEnd(in.soilPct, nowS * 1000UL); }
    if (dep < p) { _guard.reset(); d.action = Action::Ok; return d; }
    if (cfg.act && _guard.locked(nowS * 1000UL)) { d.action = Action::CheckPump; return d; }
    const bool severe = dep >= p + SEVERE_EXTRA;
    if (!severe && in.rainProb >= RAIN_HOLD_PCT) { d.action = Action::HoldRain; return d; }
    if (!severe && in.hour >= 0 && (in.hour >= 19 || in.hour < 5)) { d.action = Action::HoldNight; return d; }
    d.action = Action::Water;
    if (cfg.act) {
      _watering = true;
      _judge = true;
      _guard.onStart(in.soilPct);
      _wateringEnd = nowS + (uint32_t)(mins * 60.0f + 0.5f);
      d.action = Action::Watering;
      d.relayOn = true;
      d.remainS = _wateringEnd - nowS;
    }
    return d;
  }
};

}  // namespace brain
