#pragma once
#include <Arduino.h>
#include <ArduinoJson.h>
#include "DataLogFormat.h"

// บันทึกข้อมูลฟาร์มลงหน่วยความจำของกล่อง (FFat 9 MB) ทุก 10 นาที
// ใช้เป็นข้อมูลเทรนโมเดล AI รดน้ำ ไม่ใช้โควตาคลาวด์ — ทำงานใน loop task เท่านั้น
namespace DataLogger {
void begin();
// เรียกทุก ~1 วินาที epochLocal = 0 ถ้านาฬิกายังไม่ถูกต้อง
void sample(uint32_t epochLocal, uint8_t relayMask, float temp, float hum, float soil,
            bool emergency, float lux = NAN, float vbus = NAN, float water = NAN);
void writeInfo(JsonObject out);
// file: 0 = ปัจจุบัน, 1 = ชุดก่อนหน้า คืน false ถ้าไม่มีไฟล์
bool readChunk(int file, size_t offset, size_t maxLen, String &data, size_t &total);
bool clear();
// อ่านท้ายไฟล์ (24 ชม. ล่าสุด) เติมลง out ที่ตั้ง now ไว้แล้ว
void readDay(datalog::DayHistory &out);
}  // namespace DataLogger
