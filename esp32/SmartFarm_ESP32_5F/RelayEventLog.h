#pragma once
#include <Arduino.h>
#include <ArduinoJson.h>
#include <Preferences.h>
#include "RelayEventFormat.h"

// บันทึกเหตุการณ์เปิด-ปิดรีเลย์ลง FFat (/events.csv) + ข้อมูลช่อง (อัตราไหล/กำลังไฟ) สำหรับคำนวณน้ำและไฟในแอป
namespace RelayEventLog {
void begin(Preferences &prefs);
// เรียกใน loop (~1 วินาที) srcOf(ch) บอกว่าใครเปิดช่องนั้น
void update(uint32_t epochLocal, uint8_t relayMask, relayev::Src (*srcOf)(uint8_t));
// เหตุการณ์ล่าสุด (สูงสุด maxEvents) + ช่องที่เปิดอยู่ + ข้อมูลช่อง
void writeJson(JsonObject out, uint16_t maxEvents);
// ch 0-7; ค่าลบ = ไม่เปลี่ยน
bool setChannel(uint8_t ch, float flowLpm, float watts, String &error);
}  // namespace RelayEventLog
