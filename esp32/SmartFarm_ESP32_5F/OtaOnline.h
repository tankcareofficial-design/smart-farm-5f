#pragma once
#include <Arduino.h>
#include <ArduinoJson.h>

// OTA ออนไลน์: กล่องดาวน์โหลดเฟิร์มแวร์เองผ่าน HTTPS จาก GitHub Release
//  - ทำงานใน FreeRTOS task แยก ไม่บล็อก loop() (ตารางรดน้ำ/รีเลย์ทำงานต่อ)
//  - ตรวจ manifest (firmware.json) -> เทียบ build -> ดาวน์โหลด -> ตรวจ SHA-256 -> เขียน -> รีบูต
//  - ยอมรับเฉพาะ URL ใน repo ที่กำหนด (OTA_URL_PREFIX)
//  - rollback: หลังบูตรุ่นใหม่ผ่าน self-test (ทำงานต่อเนื่อง 45 วินาที) จึงยืนยัน
//    ถ้าค้าง/รีเซ็ตก่อนยืนยัน bootloader จะย้อนกลับรุ่นเดิม (ถ้า core เปิด rollback)
class OtaOnline {
 public:
  enum class State : uint8_t {
    Idle,
    Checking,
    Checked,
    Downloading,
    Verifying,
    Rebooting,
    Error
  };

  static void begin();
  static void loop();

  // คืน false ถ้ากำลังทำงานอยู่
  static bool startCheck();
  static bool startInstall();

  static void writeJson(JsonObject out);
};
