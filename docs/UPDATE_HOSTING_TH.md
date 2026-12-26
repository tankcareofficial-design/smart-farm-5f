# ระบบอัปเดตผ่าน Firebase Hosting (แอปและกล่องเช็กรุ่นใหม่เอง)

แอปอ่าน `https://ok-42fab.web.app/updates/app.json` และกล่องอ่าน `https://ok-42fab.web.app/updates/firmware.json`
กล่องรับเฉพาะไฟล์จากที่อยู่นี้ ตรวจใบรับรอง HTTPS และ SHA-256 ก่อนติดตั้ง ถ้ารุ่นใหม่บูตไม่ขึ้นจะย้อนกลับรุ่นเดิม

## ตั้งค่าครั้งเดียว (เจ้าของโปรเจกต์ทำเอง)
1. Firebase Console > โปรเจกต์ `ok-42fab` > Hosting > Get started (กดผ่านจนจบ ไม่ต้องรันคำสั่ง)
2. Project settings > Service accounts > Generate new private key ได้ไฟล์ .json
   **ห้ามส่งไฟล์นี้ให้ใคร และห้ามวางในแชต**
3. แปลงไฟล์เป็นข้อความบรรทัดเดียว (PowerShell) ค่าจะอยู่ในคลิปบอร์ด
   `[Convert]::ToBase64String([IO.File]::ReadAllBytes("C:\path\key.json")) | Set-Clipboard`
4. GitHub > repo > Settings > Secrets and variables > Actions > New repository secret
   ชื่อ `FIREBASE_SERVICE_ACCOUNT_B64` วางค่า แล้วลบไฟล์ .json ทิ้ง

## ไฟล์แอป (.apk)
Firebase แผนฟรี (Spark) ไม่อนุญาตให้วางไฟล์ .apk บน Hosting เลือกอย่างใดอย่างหนึ่งที่แท็บ Variables:
- เปลี่ยนเป็นแผน Blaze แล้วตั้ง `HOSTING_APK` = `true`
- หรือวาง APK ที่ลิงก์สาธารณะอื่น แล้วตั้ง `APK_URL` = ลิงก์นั้น
ไม่ตั้งเลย: กล่องอัปเดตเองได้ปกติ แต่แอปจะยังไม่ขึ้นปุ่มดาวน์โหลด

## ออกรุ่นใหม่
1. เพิ่ม `version:` ใน `flutter/pubspec.yaml` และ `lib/core/app_info.dart` (เลข build ต้องมากขึ้น)
   เฟิร์มแวร์: เพิ่ม `FW_BUILD` และ `FW_VERSION` ใน `esp32/SmartFarm_ESP32_5F/Config.h`
2. แก้ข้อความ `docs/RELEASE_NOTES_APP_TH.txt`
3. `git tag v0.9.21+160 && git push origin v0.9.21+160` แล้ว CI build, ลงนาม, เผยแพร่ และตรวจ SHA-256 ให้เอง

## สถานะ
- รุ่นที่ใช้ระบบนี้ได้: กล่อง cloud-16 ขึ้นไป (ต้องลงด้วยไฟล์ .bin หรือ USB ก่อนหนึ่งครั้ง), แอป 0.9.21 ขึ้นไป
- NOT TESTED: ยังไม่เคยเผยแพร่จริง และยังไม่ได้ทดสอบดาวน์โหลดบนบอร์ดจริง
