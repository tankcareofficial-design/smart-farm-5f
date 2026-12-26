#pragma once
#include <Arduino.h>
#include <ArduinoJson.h>
#include <Preferences.h>
#include "AutomationEngine.h"
#include "BrainLogic.h"
#include "ClockService.h"
#include "EventLog.h"
#include "RelayManager.h"
#include "StateManager.h"

// สมอง AI รดน้ำ: ดูแลได้ 4 แปลง (แต่ละแปลง = พืช + ช่องปั๊ม) คิดใหม่ทุก 5 วินาที ทำงานในกล่องแม้เน็ตหลุด
// GET /api/v3/ai = สิ่งที่ AI กำลังคิด, POST /api/v3/ai/plot = ตั้งค่าแปลง
namespace BrainController {
static constexpr uint8_t MAX_PLOTS = 4;
void begin(Preferences &prefs);
void update(RelayManager &relays, AutomationEngine &automation, StateManager &state, ClockService &clock,
            EventLog &events, bool emergency, uint32_t scheduleMask, int mistChannel, int rainProb);
void writeJson(JsonObject out);
bool applyPlot(JsonObjectConst in, String &error);
uint32_t configuredMask();  // ช่องที่ AI ดูแลจริง (โหมดสั่งปั๊ม)
bool drives(uint8_t channel);  // AI เป็นคนเปิดช่องนี้อยู่
}  // namespace BrainController
