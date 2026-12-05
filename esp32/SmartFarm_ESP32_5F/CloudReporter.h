#pragma once
#include <Arduino.h>
#include <ArduinoJson.h>
#include "CloudPayload.h"

// ส่งสถานะกล่องขึ้น Cloud Firestore (อ่านอย่างเดียวจากแอป) — แนวเดียวกับ SipBuddy
//  - ทำใน FreeRTOS task แยก: เน็ตช้า/หลุดไม่กระทบ loop() ตารางรดน้ำ รีเลย์ ฉุกเฉิน
//  - ล็อกอินด้วยบัญชีเฉพาะของกล่อง (แอปสร้างให้ตอนเชื่อมบัญชี) ผ่าน Identity Toolkit REST
//  - เขียนด้วย Firestore REST documents:commit (lastSeen = เวลาเซิร์ฟเวอร์)
//  - กล่องไม่รับคำสั่งจากคลาวด์ในรุ่นนี้ (ขั้นที่ 3)
class CloudReporter {
 public:
  static void begin(const String &deviceId);
  // เรียกจาก loop() ทุกรอบ (แค่คัดลอกค่า ไม่ต่อเน็ต)
  static void update(const CloudSnapshot &snapshot);

  // ตั้งค่าจากแอป (เก็บใน NVS namespace "cloud"); คืน false + errorCode ถ้าค่าไม่ถูกต้อง
  static bool configure(const String &apiKey, const String &projectId,
                        const String &email, const String &password,
                        String &errorCode);
  static void clear();
  static void writeJson(JsonObject out);
};
