# ตั้งค่า Firebase (ล็อกอิน + สำรองข้อมูล) — Smart Farm+

บัญชีเป็น **ทางเลือก**: ไม่มี Firebase แอปก็ควบคุมกล่อง (Wi-Fi `SmartFarm-xxxxxx`) ได้ครบ
ล็อกอินใช้เพื่อ **สำรอง/กู้คืนรายการอุปกรณ์** เท่านั้น การสั่งรีเลย์ผ่านอินเทอร์เน็ตยังเป็นงานในอนาคต (บทที่ 5)

## สิ่งที่ผู้ใช้ต้องทำเอง (ฟรี แผน Spark)
1. เข้า https://console.firebase.google.com → สร้างโปรเจกต์ (ปิด Google Analytics ได้)
2. เพิ่มแอป **Android** ใส่ Package name ให้ตรงกับ `applicationId` ใน `flutter/android/app/build.gradle.kts`
   (ตอนนี้คือ `com.example.smart_farm` — จะเปลี่ยนก่อน release ก็ได้ แต่ต้องตรงกันทั้งสองที่)
3. ดาวน์โหลด `google-services.json` ไปวางที่ `flutter/android/app/google-services.json`
   **ห้าม commit ขึ้น GitHub** (อยู่ใน .gitignore แล้ว)
4. Authentication → Sign-in method → เปิด **Email/Password**
5. Firestore Database → Create database → ใส่ Rules:

```
rules_version = '2';
service cloud.firestore {
  match /databases/{database}/documents {
    match /users/{uid} {
      allow read, write: if request.auth != null && request.auth.uid == uid;
    }
  }
}
```
6. `cd flutter && flutter pub get && flutter run` แล้วไป ตั้งค่า → บัญชีและสำรองข้อมูล

## ตรวจสอบ
- ไม่มี `google-services.json` → build ผ่าน, หน้าบัญชีขึ้นว่า "ใช้งานแบบออฟไลน์"
- มีไฟล์ + เปิดเน็ต → สมัคร/เข้าสู่ระบบ/สำรอง/กู้คืน/ลบบัญชีได้
