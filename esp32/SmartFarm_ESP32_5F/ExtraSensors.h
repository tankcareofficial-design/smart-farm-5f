#pragma once
#include <Arduino.h>
#include <ArduinoJson.h>
#include <Preferences.h>

// เซ็นเซอร์เสริมบนกล่อง: ความชื้นดิน (ADC), ระดับน้ำ JSN-SR04T, แสง VEML7700, แรงดัน INA226
// ทุกตัวไม่บังคับ: ไม่ต่อ = ค่า NAN และ ok=false ไม่กระทบระบบอื่น
namespace ExtraSensors {
void begin(Preferences &prefs);
void update(float airTempC);  // เรียกใน loop (ภายในจำกัดความถี่)
float soilPercent();          // NAN ถ้าไม่ต่อ
float waterPercent();         // NAN ถ้าไม่ต่อ/อ่านไม่ได้
float lux();
float busVolts();
void writeJson(JsonObject out);
// what: soil_dry | soil_wet | tank_empty | tank_full  คืน false + error ถ้าไม่มีค่าให้จับ
bool calibrate(const String &what, String &error);
}  // namespace ExtraSensors
