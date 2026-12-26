#pragma once
// ตรรกะความทนทานของกล่อง (ไม่พึ่ง Arduino) ทดสอบบนคอมได้: esp32/tests/test_robust_logic.cpp
#include <math.h>
#include <stdint.h>

namespace robust {

static constexpr uint32_t USER_PAUSE_MS = 30UL * 60UL * 1000UL;    // ผู้ใช้กดปิดเอง: พักอัตโนมัติ 30 นาที
static constexpr uint32_t SENSOR_LOST_STOP_MS = 60UL * 1000UL;     // เซ็นเซอร์หายระหว่างทำงานเกินนี้: ปิด
static constexpr uint32_t ORPHAN_OFF_MS = 10UL * 1000UL;           // รีเลย์เปิดโดยไม่มีเจ้าของเกินนี้: ปิด
static constexpr int32_t RTC_MAX_DRIFT_S = 2;

// อ่านเซ็นเซอร์พลาดชั่วคราว: คงค่าล่าสุดไว้ไม่เกิน maxMiss ครั้ง แล้วจึงถือว่าหาย
class HoldLast {
 public:
  explicit HoldLast(uint8_t maxMiss = 3) : _maxMiss(maxMiss) {}
  float feed(float v) {
    if (!isnan(v)) { _last = v; _miss = 0; return v; }
    if (isnan(_last)) return NAN;
    if (++_miss > _maxMiss) { _last = NAN; _miss = 0; return NAN; }
    return _last;
  }
 private:
  float _last = NAN;
  uint8_t _miss = 0, _maxMiss;
};

// กันปั๊มเดินไม่หยุดเมื่อรดแล้วดินไม่ชื้นขึ้นเลย (เซ็นเซอร์ค้าง/สายหลุด/ปั๊มไม่ออกน้ำ/น้ำหมด)
// ครบ maxCycles รอบโดยค่าไม่ขึ้น >= minRise -> พัก lockMs แล้วให้ลองใหม่ทีละ 1 รอบ
class NoEffectGuard {
 public:
  NoEffectGuard(uint8_t maxCycles, float minRise, uint32_t lockMs)
      : _limit(maxCycles), _rise(minRise), _lockMs(lockMs) {}
  void onStart(float soil) { if (_cycles == 0 || isnan(_base)) _base = soil; }
  void onEnd(float soil, uint32_t nowMs) {
    if (isnan(soil) || isnan(_base)) return;
    if (soil - _base >= _rise) { reset(); return; }
    if (_cycles < 255) ++_cycles;
    if (_cycles >= _limit) { _locked = true; _lockedAt = nowMs; }
  }
  bool locked(uint32_t nowMs) {
    if (!_locked) return false;
    if (static_cast<uint32_t>(nowMs - _lockedAt) >= _lockMs) {
      _locked = false;
      _cycles = _limit > 0 ? static_cast<uint8_t>(_limit - 1) : 0;  // ลองใหม่ 1 รอบ ถ้ายังไม่ขึ้นพักต่อ
      return false;
    }
    return true;
  }
  bool isLocked() const { return _locked; }
  void reset() { _cycles = 0; _locked = false; _base = NAN; }
  uint8_t cycles() const { return _cycles; }
 private:
  uint8_t _limit, _cycles = 0;
  float _rise, _base = NAN;
  uint32_t _lockMs, _lockedAt = 0;
  bool _locked = false;
};

// ช่องที่คืนสถานะ "เปิด" หลังไฟดับได้: ผู้ใช้สั่งเองเท่านั้น และไม่มีระบบอัตโนมัติเป็นเจ้าของ
inline uint32_t restorableMask(uint32_t persistedManual, uint32_t automationOwned) {
  return persistedManual & ~automationOwned & 0xFFUL;
}

// รีเลย์ที่เปิดอยู่โดยไม่มีใครเป็นเจ้าของติดต่อกันเกิน ORPHAN_OFF_MS (คืน mask ที่ต้องปิด)
class OrphanWatch {
 public:
  uint32_t feed(uint32_t onMask, uint32_t ownedMask, uint32_t nowMs) {
    uint32_t off = 0;
    for (uint8_t i = 0; i < 8; ++i) {
      const uint32_t b = 1UL << i;
      if ((onMask & b) && !(ownedMask & b)) {
        if (!(_seen & b)) { _seen |= b; _since[i] = nowMs; }
        else if (static_cast<uint32_t>(nowMs - _since[i]) >= ORPHAN_OFF_MS) { off |= b; _seen &= ~b; }
      } else {
        _seen &= ~b;
      }
    }
    return off;
  }
 private:
  uint32_t _seen = 0;
  uint32_t _since[8] = {0};
};

// นาฬิกาชิปเพี้ยนจากเวลาอินเทอร์เน็ตเกินกำหนดหรือไม่
inline bool rtcNeedsCorrection(uint32_t rtcEpoch, uint32_t ntpEpoch) {
  if (ntpEpoch < 1735689600UL) return false;  // เวลาเน็ตยังไม่พร้อม
  const int64_t d = static_cast<int64_t>(rtcEpoch) - static_cast<int64_t>(ntpEpoch);
  return d > RTC_MAX_DRIFT_S || d < -RTC_MAX_DRIFT_S;
}

inline bool elapsed(uint32_t sinceMs, uint32_t nowMs, uint32_t periodMs) {
  return static_cast<uint32_t>(nowMs - sinceMs) >= periodMs;
}

// เว้นช่วงต่อ Wi-Fi ใหม่: 15, 30, 60 วินาที; มีคนต่อ Wi-Fi ของกล่องอยู่ให้เว้น 60 วินาที (การค้นหาทำให้สัญญาณกล่องสะดุด)
inline uint32_t wifiRetryMs(uint8_t attempts, bool apClientConnected) {
  if (apClientConnected) return 60000UL;
  return attempts == 0 ? 15000UL : (attempts == 1 ? 30000UL : 60000UL);
}

}  // namespace robust
