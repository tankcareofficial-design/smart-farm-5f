#pragma once
#include <Arduino.h>
#include <ArduinoJson.h>
#include "CloudPayload.h"

// ส่งสถานะกล่องขึ้น Cloud Firestore (อ่านอย่างเดียวจากแอป) — แนวเดียวกับ SipBuddy
//  - ทำใน FreeRTOS task แยก: เน็ตช้า/หลุดไม่กระทบ loop() ตารางรดน้ำ รีเลย์ ฉุกเฉิน
//  - ล็อกอินด้วยบัญชีเฉพาะของกล่อง (แอปสร้างให้ตอนเชื่อมบัญชี) ผ่าน Identity Toolkit REST
//  - เขียนด้วย Firestore REST documents:commit (lastSeen = เวลาเซิร์ฟเวอร์)
//  - รับคำสั่งรีเลย์จากแอป: ถามเอกสารเป็นระยะ (3 วินาทีตอนแอปเปิดอยู่, 20 วินาทีตอนปกติ)
//    คำสั่งต้องสด (<90 วินาทีตามนาฬิกาเซิร์ฟเวอร์) จึงไม่ทำคำสั่งเก่าตอนกลับมาออนไลน์
//    ตัวคำสั่งทำใน loop() ผ่าน takeCommand()/reportResult() ไม่แตะรีเลย์จาก task เครือข่าย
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

  // เรียกจาก loop(): ถ้ามีคำสั่งใหม่ คืน true และเติม out (ใช้แล้วต้องเรียก reportResult)
  static bool takeCommand(CloudCommand &out);
  static void reportResult(const char *id, bool ok, const char *reason);
  static void writeJson(JsonObject out);
};
