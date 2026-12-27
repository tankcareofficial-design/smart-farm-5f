#pragma once
#include <Arduino.h>
#include <ArduinoJson.h>
#include <Preferences.h>

// พยากรณ์ฝนจาก Open-Meteo (ฟรีสำหรับใช้ไม่เชิงพาณิชย์ ไม่ต้องใช้ key; ต้องระบุที่มา CC BY 4.0)
// ดึงทุก 30 นาทีใน task แยก ไม่บล็อก loop; ข้อมูลเก่ากว่า 2 ชม. ถือว่าไม่มี
namespace WeatherService {
void begin(Preferences &prefs);
// อุณหภูมิ (องศา) และรหัสอากาศ WMO ของวันนี้; ช่วง 0=เช้า 09:00 1=บ่าย 14:00 2=ค่ำ 20:00
struct Today {
  bool ok = false;
  float now = NAN, part[3] = {NAN, NAN, NAN};
  int code = -1, partCode[3] = {-1, -1, -1};
  int partRain[3] = {-1, -1, -1};  // โอกาสฝนสูงสุดของช่วง %
};
Today today();
int rainProb3h();  // % สูงสุดใน 3 ชม. ข้างหน้า, -1 = ยังไม่มี/เก่าเกิน
void writeJson(JsonObject out);
bool setLocation(float lat, float lon, String &error);
void requestRefresh();
}  // namespace WeatherService
