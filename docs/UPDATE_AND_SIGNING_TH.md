# อัปเดตแอปและเฟิร์มแวร์ (OTA) — Smart Farm+

## 1) อัปเดตแอป (ติดตั้งทับ)
ติดตั้งทับได้เมื่อ **applicationId เดิม (`com.boraibicec.smartfarm`) + ลงนามด้วย keystore ตัวเดิม + versionCode สูงกว่า**
- keystore: `flutter/android/smartfarm-release.jks` และ `flutter/android/key.properties` (ไม่อยู่ใน Git)
  **สำรองไว้ในที่ปลอดภัย ถ้าหายจะอัปเดตทับไม่ได้อีก (ต้องลบแอปแล้วลงใหม่)**
- ออกรุ่นใหม่: เพิ่มเลข `version:` ใน `flutter/pubspec.yaml` (เช่น `0.8.14+137`) →
  `flutter build apk --release` → สร้าง GitHub Release ตั้ง tag `v0.8.14+137` แนบไฟล์ `.apk`
- ในแอป: ตั้งค่า → อัปเดต → ตรวจสอบอัปเดต → ดาวน์โหลดและติดตั้งทับ
  (ต้องให้ repo เป็น public หรือแนบ APK ที่ลิงก์สาธารณะ มิฉะนั้นแอปจะขึ้น "ตรวจสอบไม่ได้")
- หมายเหตุ: แอปรุ่นก่อนหน้าที่ใช้ `com.example.smart_farm` เป็นคนละแอป ต้องติดตั้งใหม่หนึ่งครั้ง

## 2) อัปเดตเฟิร์มแวร์ ESP32 (OTA)
- ครั้งแรกต้องแฟลชด้วยสาย USB และเลือก Partition Scheme ที่มี OTA (เช่น 16MB flash แบบมีสองสล็อต APP)
- สร้างไฟล์: Arduino IDE → Sketch → Export Compiled Binary → ใช้ไฟล์ `.ino.bin` (ไม่ใช่ bootloader/merged)
- ในแอป: ต่อ Wi-Fi `SmartFarm-xxxxxx` → ตั้งค่า → อัปเดต → เลือกไฟล์ .bin → ยืนยัน
- endpoint: `POST /api/v3/ota` (multipart, header `X-OTA-Key` = `OTA_KEY` ใน `Config.h`) แล้วกล่องรีสตาร์ตเอง
- **ยังไม่ได้ทดสอบบนบอร์ดจริง / ยังไม่ได้ compile** — ต้อง compile และทดสอบก่อนใช้งาน
