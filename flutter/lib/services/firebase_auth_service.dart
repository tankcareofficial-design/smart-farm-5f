import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart' as fb;
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/foundation.dart';
import 'package:google_sign_in/google_sign_in.dart';

import 'auth_service.dart';

/// Firebase (Auth อีเมล/รหัสผ่าน + Firestore)
/// ต้องมี android/app/google-services.json ตอน build ถ้าไม่มี [init] จะล้มเหลว
/// แบบเงียบ ๆ และแอปอยู่ในโหมดออฟไลน์ตามปกติ
class FirebaseAuthService extends AuthService {
  bool _ready = false;
  AuthUser? _user;
  StreamSubscription<fb.User?>? _sub;
  static const _wait = Duration(seconds: 15);

  @override
  bool get available => _ready;
  @override
  AuthUser? get user => _user;

  AuthUser? _map(fb.User? u) => u == null
      ? null
      : AuthUser(
          uid: u.uid,
          email: u.email ?? '',
          phone: u.phoneNumber ?? '',
          name: (u.displayName ?? '').trim().isNotEmpty
              ? u.displayName!.trim()
              : (u.email ?? '').isNotEmpty
              ? u.email!.split('@').first
              : _shortPhone(u.phoneNumber ?? ''),
        );

  static String _shortPhone(String e164) =>
      e164.startsWith('+66') ? '0${e164.substring(3)}' : e164;

  @override
  Future<void> init() async {
    try {
      if (Firebase.apps.isEmpty) await Firebase.initializeApp().timeout(_wait);
      _ready = true;
      _user = _map(fb.FirebaseAuth.instance.currentUser);
      _sub = fb.FirebaseAuth.instance.userChanges().listen((u) {
        _user = _map(u);
        notifyListeners();
      });
    } catch (e) {
      _ready = false; // ไม่มี google-services.json หรือ Play services มีปัญหา
      debugPrint('Firebase unavailable: $e');
    }
    notifyListeners();
  }

  Never _fail(Object e) {
    if (e is AuthFailure) throw e;
    if (e is fb.FirebaseAuthException) {
      throw AuthFailure(e.code, e.message ?? '');
    }
    if (e is TimeoutException) throw const AuthFailure('timeout');
    throw const AuthFailure('network');
  }

  @override
  Future<void> signUp(String email, String password, String name) async {
    try {
      final c = await fb.FirebaseAuth.instance
          .createUserWithEmailAndPassword(
            email: email.trim(),
            password: password,
          )
          .timeout(_wait);
      if (name.trim().isNotEmpty) {
        await c.user?.updateDisplayName(name.trim());
        await c.user?.reload();
      }
      _user = _map(fb.FirebaseAuth.instance.currentUser);
      notifyListeners();
    } catch (e) {
      _fail(e);
    }
  }

  @override
  Future<void> signIn(String email, String password) async {
    try {
      await fb.FirebaseAuth.instance
          .signInWithEmailAndPassword(email: email.trim(), password: password)
          .timeout(_wait);
    } catch (e) {
      _fail(e);
    }
  }

  @override
  Future<void> sendReset(String email) async {
    try {
      await fb.FirebaseAuth.instance
          .sendPasswordResetEmail(email: email.trim())
          .timeout(_wait);
    } catch (e) {
      _fail(e);
    }
  }

  @override
  Future<void> signOut() async {
    try {
      await fb.FirebaseAuth.instance.signOut();
    } catch (_) {}
    if (_googleReady) {
      try {
        // ให้เลือกบัญชี Google ใหม่ได้ในครั้งถัดไป
        await GoogleSignIn.instance.signOut();
      } catch (_) {}
    }
  }

  // ---------- Google ----------
  bool _googleReady = false;

  @override
  bool get supportsGoogle => _ready && !kIsWeb;

  @override
  Future<void> signInWithGoogle() async {
    try {
      final g = GoogleSignIn.instance;
      if (!_googleReady) {
        // ใช้ Web client ID จาก google-services.json (ต้องเพิ่ม SHA ก่อนดาวน์โหลด)
        await g.initialize();
        _googleReady = true;
      }
      final account = await g.authenticate();
      final idToken = account.authentication.idToken;
      if (idToken == null || idToken.isEmpty) {
        throw const AuthFailure('google-failed');
      }
      await fb.FirebaseAuth.instance
          .signInWithCredential(fb.GoogleAuthProvider.credential(idToken: idToken))
          .timeout(_wait);
    } on GoogleSignInException catch (e) {
      // ตั้งค่าผิด (เช่น ไม่มี SHA) Android ก็ตอบว่า canceled เหมือนกัน
      if (e.code == GoogleSignInExceptionCode.canceled) {
        throw AuthFailure('google-canceled', e.description ?? '');
      }
      throw AuthFailure('google-failed', '${e.code.name} ${e.description ?? ''}');
    } catch (e) {
      _fail(e);
    }
  }

  // ---------- เบอร์โทร ----------
  @override
  bool get supportsPhone => _ready && !kIsWeb;

  @override
  Future<String> sendPhoneCode(String phoneE164) async {
    final done = Completer<String>();
    try {
      await fb.FirebaseAuth.instance.verifyPhoneNumber(
        phoneNumber: phoneE164,
        timeout: const Duration(seconds: 60),
        verificationCompleted: (cred) async {
          // Android อ่าน SMS ได้เองบางรุ่น -> เข้าสู่ระบบทันที
          try {
            await fb.FirebaseAuth.instance.signInWithCredential(cred);
            if (!done.isCompleted) done.complete('');
          } catch (e) {
            if (!done.isCompleted) done.completeError(e);
          }
        },
        verificationFailed: (e) {
          if (!done.isCompleted) {
            done.completeError(AuthFailure(e.code, e.message ?? ''));
          }
        },
        codeSent: (id, _) {
          if (!done.isCompleted) done.complete(id);
        },
        codeAutoRetrievalTimeout: (_) {},
      );
      return await done.future.timeout(const Duration(seconds: 90));
    } catch (e) {
      _fail(e);
    }
  }

  @override
  Future<void> confirmPhoneCode(String verificationId, String code) async {
    try {
      await fb.FirebaseAuth.instance
          .signInWithCredential(
            fb.PhoneAuthProvider.credential(
              verificationId: verificationId,
              smsCode: code.trim(),
            ),
          )
          .timeout(_wait);
    } catch (e) {
      _fail(e);
    }
  }

  @override
  Future<void> deleteAccount() async {
    final u = fb.FirebaseAuth.instance.currentUser;
    if (u == null) return;
    try {
      await FirebaseFirestore.instance
          .doc('users/${u.uid}')
          .delete()
          .timeout(_wait);
      await u.delete(); // อาจต้องล็อกอินใหม่ (requires-recent-login)
    } catch (e) {
      _fail(e);
    }
  }

  @override
  Future<Map<String, dynamic>?> pullBackup() async {
    final u = _user;
    if (u == null) return null;
    try {
      final d = await FirebaseFirestore.instance
          .doc('users/${u.uid}')
          .get()
          .timeout(_wait);
      return d.data();
    } catch (_) {
      return null;
    }
  }

  @override
  Future<void> pushBackup(Map<String, dynamic> data) async {
    final u = _user;
    if (u == null) throw const AuthFailure('unavailable');
    try {
      await FirebaseFirestore.instance
          .doc('users/${u.uid}')
          .set({
            ...data,
            'updatedAt': FieldValue.serverTimestamp(),
          }, SetOptions(merge: true))
          .timeout(_wait);
    } catch (e) {
      _fail(e);
    }
  }

  @override
  void dispose() {
    _sub?.cancel();
    super.dispose();
  }
}
