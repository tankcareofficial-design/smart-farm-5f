#pragma once
// ตัดปั๊มเมื่อน้ำในถังหมด ครอบทุกทางสั่ง: ตารางเวลา เซ็นเซอร์ AI พ่นหมอก สั่งเองในแอป/จอ/คลาวด์
// เรียกใน loop() ก่อน setOverrideMasks เพื่อให้ตารางเห็นว่าคำสั่งมือถูกยกเลิกแล้วในรอบเดียวกัน
#include "AutomationEngine.h"
#include "EventLog.h"
#include "RelayManager.h"
#include "ScheduleAutomationEngine.h"

namespace pumpguard {
// extraMask = ช่องของ AI/พ่นหมอก ที่ไม่ได้อยู่ในรายการอุปกรณ์
inline void enforce(bool waterLow, uint32_t extraMask, RelayManager &relays, AutomationEngine &manual,
                    ScheduleAutomationEngine &schedule, EventLog &events, Protocol &protocol) {
  const uint32_t mask = waterLow ? (schedule.pumpMask() | extraMask) : 0;
  for (size_t i = 0; i < RELAY_COUNT; ++i) {
    if (!(mask & (1UL << i)) || relays.blocked(i) || !relays.get(i)) continue;
    if (manual.overrideOnMask() & (1UL << i)) manual.clearManualOverride(i, protocol);
    events.add("safety", "Tank is low: pump turned OFF", "", static_cast<int>(i));
  }
  relays.setBlocked(mask);
  schedule.setBlockedMask(mask);
}
}  // namespace pumpguard
