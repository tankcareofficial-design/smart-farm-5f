#pragma once
// ตรรกะโหมดพ่นหมอก (ไม่ผูก Arduino/ฮาร์ดแวร์ ทดสอบบนคอมได้)
// หลักการ: กฎที่อธิบายได้ตัดสินใจ — พ่นเมื่อ "ร้อน และ อากาศแห้ง (VPD สูง)" และไม่มีเงื่อนไขห้าม
// ความปลอดภัย: เงื่อนไขห้ามใดๆ ตัดการพ่นทันที, พ่นเป็นรอบสั้น มีเวลาพัก, มีเพดานวินาทีพ่นต่อชั่วโมง
#include <cmath>
#include <cstdint>
#include "DataLogFormat.h"

namespace mist {

struct Config {
  bool enabled = false;       // ปิดไว้ก่อน ผู้ใช้ต้องเปิดเอง
  uint8_t channel = 7;        // รีเลย์ช่อง 8 (index 7)
  float tOn = 32.0f;          // °C เริ่มพ่นเมื่อ >= ค่านี้
  float vpdOn = 1.2f;         // kPa เริ่มพ่นเมื่อ >= ค่านี้
  float rhMax = 85.0f;        // %RH ห้ามพ่นเมื่อ >= ค่านี้ (กันโรค)
  uint16_t sprayS = 45;       // วินาทีต่อรอบ
  uint16_t restS = 300;       // พักขั้นต่ำระหว่างรอบ
  uint16_t hourCapS = 600;    // เพดานวินาทีพ่นรวมต่อชั่วโมง
  uint8_t startHour = 8;      // ช่วงเวลาทำงาน [start, end) ตามนาฬิกาท้องถิ่น
  uint8_t endHour = 18;
  bool needWater = false;     // เปิดเมื่อมีเซ็นเซอร์ระดับน้ำ: น้ำต่ำหรืออ่านไม่ได้ = งดพ่น (กันปั๊มเดินแห้ง)
  float waterMinPct = 15.0f;  // % ระดับน้ำขั้นต่ำ
};

// บีบค่าให้อยู่ในช่วงปลอดภัยเสมอ (ค่าจากแอปหรือ NVS ที่เพี้ยนจะไม่ทำให้ปั๊มเดินยาว)
inline void clamp(Config &c) {
  if (c.channel > 7) c.channel = 7;
  if (!(c.tOn >= 20.0f && c.tOn <= 50.0f)) c.tOn = 32.0f;
  if (!(c.vpdOn >= 0.3f && c.vpdOn <= 4.0f)) c.vpdOn = 1.2f;
  if (!(c.rhMax >= 50.0f && c.rhMax <= 100.0f)) c.rhMax = 85.0f;
  if (c.sprayS < 5) c.sprayS = 5;
  if (c.sprayS > 120) c.sprayS = 120;
  if (c.restS < 60) c.restS = 60;
  if (c.restS > 3600) c.restS = 3600;
  if (c.hourCapS < 10) c.hourCapS = 10;
  if (c.hourCapS > 1800) c.hourCapS = 1800;
  if (c.startHour > 23) c.startHour = 8;
  if (c.endHour > 24 || c.endHour == 0) c.endHour = 18;
  if (!(c.waterMinPct >= 5.0f && c.waterMinPct <= 50.0f)) c.waterMinPct = 15.0f;
}

struct Input {
  float temp = NAN;       // °C จาก SHT31
  float hum = NAN;        // %RH
  int hour = -1;          // ชั่วโมงท้องถิ่น 0–23, -1 = นาฬิกาใช้ไม่ได้
  bool rainSoon = false;  // พยากรณ์ฝนใน ~2 ชม. (ต่อ Open-Meteo ภายหลัง; ตอนนี้เป็น false)
  bool emergency = false;
  bool manualOverride = false;  // ผู้ใช้สั่งช่องนี้เองอยู่
  bool channelBusy = false;     // ช่องนี้ถูกตารางเวลา/กฎอื่นควบคุม
  float waterPct = NAN;         // ระดับน้ำในถัง % (NAN = ไม่มี/อ่านไม่ได้)
};

enum class Reason : uint8_t {
  Off, Idle, Spray, SprayEnd, Rest, Cap,
  LockSensor, LockRh, LockRain, LockEmergency, LockManual, LockBusy, OutOfHours, LockWater,
};

inline const char *reasonText(Reason r) {
  switch (r) {
    case Reason::Off: return "off";
    case Reason::Idle: return "idle";
    case Reason::Spray: return "spray_hot_dry";
    case Reason::SprayEnd: return "spray_done";
    case Reason::Rest: return "rest";
    case Reason::Cap: return "hour_cap";
    case Reason::LockSensor: return "lock_sensor";
    case Reason::LockRh: return "lock_rh";
    case Reason::LockRain: return "lock_rain";
    case Reason::LockEmergency: return "lock_emergency";
    case Reason::LockManual: return "lock_manual";
    case Reason::LockBusy: return "lock_busy";
    case Reason::OutOfHours: return "out_of_hours";
    case Reason::LockWater: return "lock_water";
  }
  return "?";
}

struct Decision {
  bool relayOn = false;
  Reason reason = Reason::Off;
  bool changed = false;  // เหตุผลหรือสถานะเปลี่ยนจากครั้งก่อน (ไว้บันทึก event)
};

class Logic {
 public:
  // เรียกทุก ~1 วินาที nowS = วินาทีนับจากบูต (monotonic)
  Decision step(const Config &cfg, const Input &in, uint32_t nowS) {
    Decision d = decide(cfg, in, nowS);
    d.changed = (d.reason != _lastReason) || (d.relayOn != _lastOn);
    _lastReason = d.reason;
    _lastOn = d.relayOn;
    return d;
  }
  bool spraying() const { return _spraying; }
  uint32_t hourSprayS() const { return _hourSec; }

 private:
  bool _spraying = false;
  uint32_t _sprayEndS = 0;
  uint32_t _lastEndS = 0;
  bool _hasEnded = false;
  uint32_t _hourIdx = 0xFFFFFFFFu;
  uint32_t _hourSec = 0;
  uint32_t _lastTickS = 0;
  Reason _lastReason = Reason::Off;
  bool _lastOn = false;

  void stop(uint32_t nowS) {
    if (_spraying) { _spraying = false; _lastEndS = nowS; _hasEnded = true; }
  }

  Decision decide(const Config &cfg, const Input &in, uint32_t nowS) {
    Decision d;
    // นับวินาทีพ่นสะสมต่อชั่วโมง (ตามเวลา monotonic)
    const uint32_t hIdx = nowS / 3600u;
    if (hIdx != _hourIdx) { _hourIdx = hIdx; _hourSec = 0; }
    if (_spraying && nowS > _lastTickS) _hourSec += nowS - _lastTickS;
    _lastTickS = nowS;

    if (!cfg.enabled) { stop(nowS); d.reason = Reason::Off; return d; }
    // เงื่อนไขห้าม: ตัดทันทีแม้กำลังพ่น
    if (in.emergency) { stop(nowS); d.reason = Reason::LockEmergency; return d; }
    if (in.manualOverride) { stop(nowS); d.reason = Reason::LockManual; return d; }
    if (in.channelBusy) { stop(nowS); d.reason = Reason::LockBusy; return d; }
    if (std::isnan(in.temp) || std::isnan(in.hum) || in.hum < 0.0f || in.hum > 100.0f ||
        in.temp < -10.0f || in.temp > 70.0f) {
      stop(nowS); d.reason = Reason::LockSensor; return d;
    }
    if (in.hum >= cfg.rhMax) { stop(nowS); d.reason = Reason::LockRh; return d; }
    if (in.rainSoon) { stop(nowS); d.reason = Reason::LockRain; return d; }
    if (cfg.needWater && (std::isnan(in.waterPct) || in.waterPct < cfg.waterMinPct)) {
      stop(nowS); d.reason = Reason::LockWater; return d;
    }

    if (_spraying) {
      if (nowS >= _sprayEndS || _hourSec >= cfg.hourCapS) {
        stop(nowS);
        d.reason = Reason::SprayEnd;
        return d;
      }
      d.relayOn = true;
      d.reason = Reason::Spray;
      return d;
    }
    // นาฬิกาใช้ไม่ได้ (hour = -1) -> ข้ามช่วงเวลา แต่เกณฑ์ T/VPD ยังคุม (กลางคืนไม่ร้อนอยู่แล้ว)
    if (in.hour >= 0) {
      const bool inWin = cfg.startHour < cfg.endHour
          ? (in.hour >= cfg.startHour && in.hour < cfg.endHour)
          : (in.hour >= cfg.startHour || in.hour < cfg.endHour);
      if (!inWin) { d.reason = Reason::OutOfHours; return d; }
    }
    const float v = datalog::vpdKpa(in.temp, in.hum);
    const bool hotDry = in.temp >= cfg.tOn && !std::isnan(v) && v >= cfg.vpdOn;
    if (!hotDry) { d.reason = Reason::Idle; return d; }
    if (_hasEnded && nowS - _lastEndS < cfg.restS) { d.reason = Reason::Rest; return d; }
    if (_hourSec + cfg.sprayS > cfg.hourCapS) { d.reason = Reason::Cap; return d; }
    _spraying = true;
    _sprayEndS = nowS + cfg.sprayS;
    d.relayOn = true;
    d.reason = Reason::Spray;
    return d;
  }
};

}  // namespace mist
