import 'package:flutter/foundation.dart';

/// ผู้ใช้ที่ล็อกอินอยู่ (เก็บเฉพาะข้อมูลบัญชี ไม่เก็บรหัสผ่าน)
class AuthUser {
  const AuthUser({
    required this.uid,
    required this.email,
    required this.name,
    this.phone = '',
  });
  final String uid;
  final String email;
  final String name;

  /// เบอร์โทร (+66...) ถ้าเข้าสู่ระบบด้วยเบอร์โทร
  final String phone;

  /// ข้อความที่แสดงว่าเป็นบัญชีไหน
  String get label => email.isNotEmpty ? email : phone;
}

/// แปลงเบอร์ที่ผู้ใช้พิมพ์ (เช่น 081-234-5678) เป็นรูปแบบสากล +66812345678
/// คืน '' ถ้าไม่ใช่เบอร์มือถือ/บ้านไทยที่ถูกต้อง
String normalizeThaiPhone(String input) {
  var d = input.replaceAll(RegExp(r'[\s\-().]'), '');
  if (d.startsWith('+66')) {
    d = d.substring(3);
  } else if (d.startsWith('66') && d.length == 11) {
    d = d.substring(2);
  } else if (d.startsWith('0')) {
    d = d.substring(1);
  } else if (d.startsWith('+')) {
    return '';
  }
  if (!RegExp(r'^[1-9][0-9]{7,8}$').hasMatch(d)) return '';
  return '+66$d';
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

  /// เข้าสู่ระบบด้วยบัญชี Google (ถ้า build นี้รองรับ)
  bool get supportsGoogle => false;
  Future<void> signInWithGoogle() async => throw const AuthFailure('unavailable');

  /// เข้าสู่ระบบด้วยเบอร์โทร: ส่งรหัส SMS แล้วยืนยัน
  bool get supportsPhone => false;

  /// คืนรหัสอ้างอิงสำหรับ [confirmPhoneCode]
  /// คืน '' ถ้าโทรศัพท์ยืนยันเองอัตโนมัติและเข้าสู่ระบบแล้ว
  Future<String> sendPhoneCode(String phoneE164) async =>
      throw const AuthFailure('unavailable');
  Future<void> confirmPhoneCode(String verificationId, String code) async =>
      throw const AuthFailure('unavailable');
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
