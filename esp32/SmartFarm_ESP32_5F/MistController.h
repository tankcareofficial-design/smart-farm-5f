#pragma once
#include <Arduino.h>
#include <ArduinoJson.h>
#include <Preferences.h>
#include "AutomationEngine.h"
#include "ClockService.h"
#include "EventLog.h"
#include "MistLogic.h"
#include "RelayManager.h"
#include "StateManager.h"

// โหมดพ่นหมอก: ใช้รีเลย์ 1 ช่องที่ผู้ใช้เลือก ทำงานเองในกล่อง (ไม่พึ่งเน็ต)
// ตั้งค่า/สถานะผ่าน GET|POST /api/v3/mist — ไม่เขียนสถานะรีเลย์ลง NVS (ไฟดับ = ปั๊มหยุดเสมอ)
namespace MistController {
void begin(Preferences &prefs);
// เรียกใน loop (ภายในจำกัดความถี่เป็น 1 ครั้ง/วินาที)
void update(RelayManager &relays, AutomationEngine &automation, StateManager &state,
            ClockService &clock, EventLog &events, bool emergency, uint32_t scheduleMask);
void writeStatus(JsonObject out);
// รับ JSON ที่ส่งมาแค่ฟิลด์ที่เปลี่ยน คืน false ถ้า JSON ผิด
bool applyConfig(JsonObjectConst in, String &error);
// ช่องที่โหมดพ่นหมอกกำลังเปิดอยู่ (-1 = ไม่ได้เปิด) และช่องที่ตั้งไว้ (-1 = ปิดโหมด)
int drivingChannel();
int configuredChannel();
}  // namespace MistController
