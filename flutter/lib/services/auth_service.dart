import 'package:flutter/foundation.dart';

/// ผู้ใช้ที่ล็อกอินอยู่ (เก็บเฉพาะข้อมูลบัญชี ไม่เก็บรหัสผ่าน)
class AuthUser {
  const AuthUser({required this.uid, required this.email, required this.name});
  final String uid;
  final String email;
  final String name;
}

/// ข้อผิดพลาดพร้อมรหัสสั้น ๆ ให้ UI แปลงเป็นข้อความไทย/อังกฤษ
class AuthFailure implements Exception {
  const AuthFailure(this.code, [this.detail = '']);
  final String code;
  final String detail;
  @override
  String toString() => 'AuthFailure($code $detail)';
}

/// บัญชี + สำรองข้อมูลบนคลาวด์
///
/// หลักการ Local-first: แอปต้องควบคุม Controller ผ่าน Wi-Fi ของกล่องได้ครบ
/// โดยไม่ต้องล็อกอินและไม่ต้องมีอินเทอร์เน็ต เมื่อ [available] เป็น false
/// (build นี้ไม่มี Firebase config) ฟีเจอร์ออนไลน์ทั้งหมดจะถูกซ่อน/ปิดไว้
abstract class AuthService extends ChangeNotifier {
  bool get available;
  AuthUser? get user;

  Future<void> init();
  Future<void> signUp(String email, String password, String name);
  Future<void> signIn(String email, String password);
  Future<void> sendReset(String email);
  Future<void> signOut();
  Future<void> deleteAccount();

  /// ข้อมูลสำรองบนคลาวด์ หรือ null ถ้าไม่มี/ออฟไลน์
  Future<Map<String, dynamic>?> pullBackup();

  /// เขียนข้อมูลสำรอง 1 เอกสารที่ users/{uid}
  Future<void> pushBackup(Map<String, dynamic> data);
}

/// ใช้เมื่อไม่ได้ตั้งค่า Firebase (และในเทสต์ส่วนใหญ่)
class NoAuthService extends AuthService {
  @override
  bool get available => false;
  @override
  AuthUser? get user => null;
  @override
  Future<void> init() async {}
  @override
  Future<void> signUp(String email, String password, String name) =>
      throw const AuthFailure('unavailable');
  @override
  Future<void> signIn(String email, String password) =>
      throw const AuthFailure('unavailable');
  @override
  Future<void> sendReset(String email) =>
      throw const AuthFailure('unavailable');
  @override
  Future<void> signOut() async {}
  @override
  Future<void> deleteAccount() async {}
  @override
  Future<Map<String, dynamic>?> pullBackup() async => null;
  @override
  Future<void> pushBackup(Map<String, dynamic> data) async {}
}
