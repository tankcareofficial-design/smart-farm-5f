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

## 3) OTA ออนไลน์ (กล่องดาวน์โหลดเอง) — แบบที่ระบบจริงใช้
กลไกเดียวกับ ESP-IDF / ESP RainMaker: manifest + ตรวจความถูกต้อง + สล็อต OTA สองชุด + ยืนยันรุ่นหลังบูต
1. ออกรุ่น: เพิ่ม `FW_BUILD` ใน `esp32/SmartFarm_ESP32_5F/Config.h` → push tag `vX.Y.Z+N`
   CI (`android-release.yml`) จะ compile แล้วแนบ `smartfarm-fw-<build>.bin` + `firmware.json`
   (version, build, size, sha256, url) ไว้ใน GitHub Release
2. กล่อง (ต้องต่อ Wi-Fi ที่มีอินเทอร์เน็ต) เรียก `firmware.json` จาก Release ล่าสุด เทียบ `build`
   ถ้าสูงกว่าจึงดาวน์โหลดผ่าน HTTPS (ตรวจใบรับรองด้วย CA bundle) ยอมรับเฉพาะ URL ใน repo นี้
3. คำนวณ SHA-256 ระหว่างดาวน์โหลด ถ้าไม่ตรง manifest ยกเลิกและเฟิร์มแวร์เดิมยังอยู่
4. ทำงานใน task แยก ตารางรดน้ำ/รีเลย์ไม่หยุด แล้วรีบูตเข้ารุ่นใหม่
5. หลังบูตรุ่นใหม่ทำงานต่อเนื่อง 45 วินาทีจึงยืนยัน ถ้าค้าง/รีเซ็ตก่อนยืนยัน bootloader ย้อนกลับรุ่นเดิม
   (ต้องให้ core เปิด rollback — **ยังไม่ได้ยืนยันบนบอร์ดจริง**)
- API: `POST /api/v3/ota/check`, `GET /api/v3/ota/status`, `POST /api/v3/ota/install` (header `X-OTA-Key`)
- ในแอป: ตั้งค่า → อัปเดต → "ตรวจสอบเฟิร์มแวร์ออนไลน์" → "อัปเดตออนไลน์"
- ข้อจำกัด: ต้อง compile ผ่านบน CI แล้ว (ผ่านแล้ว ขนาด 1.26MB จาก 3MB) แต่ **ยังไม่ได้ทดสอบกับบอร์ดจริง**
  ครั้งแรกต้องแฟลชรุ่นที่มี OTA ลงบอร์ดด้วย USB ก่อน
