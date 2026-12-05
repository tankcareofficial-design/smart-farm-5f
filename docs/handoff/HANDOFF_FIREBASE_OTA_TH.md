# Handoff: Firebase + OTA (Smart Farm+ / FarmCart) — 2026-12-05

## บริบทโครงการ
โครงงาน ปวส. อิเล็กทรอนิกส์: ระบบควบคุมฟาร์ม ESP32-S3 (รีเลย์ 8 ช่อง, DS3231) + แอป Flutter
หลักการ: **กล่องเป็นผู้ตัดสินใจเสมอ** (รันตารางเองถ้าเน็ตหลุด) แอปเป็น client
เป้าหมายล่าสุดของผู้ใช้: โหมดอัตโนมัติ = ใกล้กล่องคุยตรง / อยู่ไกลผ่านคลาวด์ (Firebase) ต้องล็อกอิน

## Repo และ branch
- Repo: `tankcareofficial-design/smart-farm-5f` (public)
- **branch งานปัจจุบัน: `feature/firebase-login-r8.17`** (ตั้งบน `candidate/r8.17-app-zone-simulator-20261121`)
- `main` ยังเป็น R8.13 เก่า; `feature/firebase-login` เก่า ไม่ใช้แล้ว; ยังไม่ได้เปิด PR
- CI: `Smart Farm CI` (analyze+test, ESP32 compile, debug APK) และ `Android APK` (`.github/workflows/android-release.yml`: APK เซ็นจริง + firmware bin/firmware.json) ผ่านทั้งหมดบน branch นี้
- รัน `Android APK` แบบกดเองได้เมื่อไฟล์อยู่บน main เท่านั้น ตอนนี้ทำงานเมื่อ push branch/tag `v*`

## ทำเสร็จแล้ว (ผ่าน CI)
1. **ล็อกอิน Firebase (อีเมล/รหัสผ่าน) เป็นทางเลือก** `lib/services/auth_service.dart`, `firebase_auth_service.dart`, `auth_scope.dart`, `lib/screens/account_screen.dart`
   สำรอง/กู้คืนรายการอุปกรณ์ที่ Firestore `users/{uid}` ผู้ใช้ลงแอปและเห็นหน้าจอแล้ว (ยังไม่ได้ทดสอบสมัครจริง/Firestore)
2. **Firebase project:** ชื่อ "ok google" ID `ok-42fab` แผน Spark; Authentication เปิด Email/Password, Phone, Google; ยังไม่ยืนยันว่าสร้าง Firestore + วางกฎแล้ว (กฎอยู่ใน `docs/FIREBASE_SETUP_TH.md`)
3. **ชื่อแพ็กเกจ `com.boraibicec.smartfarm`** + keystore ตัวเดียวสำหรับติดตั้งทับ (secrets ใน GitHub: `ANDROID_KEYSTORE_B64`, `ANDROID_KEY_PROPERTIES_B64`, `GOOGLE_SERVICES_JSON_B64` ผู้ใช้ใส่ครบแล้ว) ห้ามให้ keystore หาย
4. **อัปเดตแอป:** หน้า ตั้งค่า → อัปเดต ตรวจ GitHub Releases (tag `vX.Y.Z+N` + ไฟล์ .apk) แล้วเปิดดาวน์โหลดติดตั้งทับ
5. **OTA เฟิร์มแวร์ 2 แบบ** (`esp32/SmartFarm_ESP32_5F/OtaOnline.*`, `WiFiTransport.cpp`)
   - อัปโหลดไฟล์เอง: `POST /api/v3/ota` (header `X-OTA-Key`)
   - ออนไลน์: กล่องดึง `firmware.json` จาก Release ล่าสุด ตรวจ SHA-256 ผ่าน HTTPS ทำใน task แยก
     `POST /api/v3/ota/check`, `GET /api/v3/ota/status`, `POST /api/v3/ota/install`; อัปเดตเมื่อ build ใน manifest > `FW_BUILD` (ตอนนี้ 1)
6. `DEVELOPMENT_CLEAR_WIFI_ON_FIRMWARE_CHANGE=false` (ค่าเดิมล้าง Wi-Fi เฉพาะตอน `WIFI_PROVISIONING_VERSION` เปลี่ยน)

## ยังไม่ได้ทำ / ยังไม่ยืนยัน
- **ยังไม่ได้ทดสอบบนบอร์ดจริง:** OTA ทั้งสองแบบ, rollback หลังบูต (ต้องให้ core เปิด rollback), ไม่เคยแฟลชรุ่นนี้ลงบอร์ด
- ยังไม่ได้ทดสอบ Firebase จริง (สมัคร/ล็อกอิน/สำรอง) และยังไม่มี Release ที่มี firmware.json
- รหัส OTA ค่าเริ่มต้น `smartfarm-ota` (Config.h + แอปตายตัว) ควรเปลี่ยน
- ล็อกอิน Google/Phone ยังไม่ได้ทำในแอป (Google ต้องเพิ่ม SHA-1 ใน Firebase)
- เทสต์: Flutter ทั้งชุด 66+ ข้อผ่านบน R8.17

## ขั้นต่อไป (ตามที่ตกลง)
2. กล่องส่งสถานะ/เซ็นเซอร์ขึ้น **Firebase Realtime Database** แบบอ่านอย่างเดียว (แนว device shadow: `devices/{id}/reported` กล่องเขียน, `desired` แอปเขียน, heartbeat `lastSeen`; บัญชีอีเมลเฉพาะของกล่อง; กฎให้เจ้าของเท่านั้น) + หน้าดูระยะไกลในแอป (ต้องล็อกอิน)
3. สั่งรีเลย์จากไกล: คำสั่งมี `commandId` + เวลาหมดอายุ กล่องตรวจสิทธิ์/ฉุกเฉิน/ตารางก่อนทำ แล้วรายงานสถานะจริงกลับ
4. สลับโหมดอัตโนมัติในแอป (ลองกล่องตรงก่อน ไม่ได้ค่อยใช้คลาวด์) แสดงโหมดปัจจุบัน
ผู้ใช้ต้องทำใน Firebase Console: สร้าง Realtime Database + บัญชีอีเมลของกล่อง (ผู้ช่วยเขียนขั้นตอนและกฎให้)
เล่มโครงงานเดิมเขียน remote เป็น "งานอนาคต บทที่ 5" — จะบอกว่าทำแล้วได้ต่อเมื่อทดสอบจริง

## ข้อควรจำ
- ไม่ commit `google-services.json`, keystore, `key.properties` (อยู่ใน .gitignore)
- การเปลี่ยนค่าฮาร์ดแวร์ (ขาพิน DS3231/รีเลย์ Active HIGH) ต้องมีหลักฐาน
- ผู้ใช้เป็นนักศึกษา ปวส. ใช้ภาษาไทยเป็นหลัก; ที่ยังค้างเรื่องเล่ม: งบรวม 5,760 vs 5,940, เลือกจอ, ตัดโซลาร์, ข้อมูลกรรมการ/วันสอบ
