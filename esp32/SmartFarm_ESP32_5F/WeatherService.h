#pragma once
#include <Arduino.h>
#include <ArduinoJson.h>
#include <Preferences.h>

// พยากรณ์ฝนจาก Open-Meteo (ฟรีสำหรับใช้ไม่เชิงพาณิชย์ ไม่ต้องใช้ key; ต้องระบุที่มา CC BY 4.0)
// ดึงทุก 30 นาทีใน task แยก ไม่บล็อก loop; ข้อมูลเก่ากว่า 2 ชม. ถือว่าไม่มี
namespace WeatherService {
void begin(Preferences &prefs);
int rainProb3h();  // % สูงสุดใน 3 ชม. ข้างหน้า, -1 = ยังไม่มี/เก่าเกิน
void writeJson(JsonObject out);
bool setLocation(float lat, float lon, String &error);
void requestRefresh();
}  // namespace WeatherService
