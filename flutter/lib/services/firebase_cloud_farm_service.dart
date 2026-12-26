import 'dart:async';
import 'dart:math';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart' as fb;
import 'package:firebase_core/firebase_core.dart';

import 'auth_service.dart';
import 'cloud_farm_service.dart';

/// Firestore: devices/{deviceId}
///   ownerUid, deviceUid, name, linkedAt     <- แอป (เจ้าของ)
///   cmd {id, ch, on, secs, at}, live      <- แอป (สั่งรีเลย์ / กำลังเปิดแอปอยู่)
///   relays, emergency, soil, temp, hum, rssi, fw, build, ip, lastSeen, ack  <- กล่อง
/// กฎอยู่ที่ docs/FIRESTORE_RULES_TH.txt
class FirebaseCloudFarmService implements CloudFarmService {
  static const _wait = Duration(seconds: 15);
  static const _setupAppName = 'sf-device-setup';
  final _rand = Random.secure();

  String _randomText(int length, String alphabet) => List.generate(
    length,
    (_) => alphabet[_rand.nextInt(alphabet.length)],
  ).join();

  Never _fail(Object e) {
    if (e is AuthFailure) throw e;
    if (e is fb.FirebaseAuthException) throw AuthFailure(e.code, e.message ?? '');
    if (e is FirebaseException) throw AuthFailure(e.code, e.message ?? '');
    if (e is TimeoutException) throw const AuthFailure('timeout');
    throw const AuthFailure('network');
  }

  static List<CloudDevice> _toDevices(QuerySnapshot<Map<String, dynamic>> q) =>
      q.docs.map((d) {
        final data = d.data();
        final seen = data['lastSeen'];
        return CloudDevice.fromMap(
          d.id,
          data,
          lastSeen: seen is Timestamp ? seen.toDate() : null,
        );
      }).toList()..sort((a, b) => a.name.compareTo(b.name));

  Query<Map<String, dynamic>> _mine(String uid) => FirebaseFirestore.instance
      .collection('devices')
      .where('ownerUid', isEqualTo: uid);

  @override
  Stream<List<CloudDevice>> watchMine(String uid) =>
      _mine(uid).snapshots().map(_toDevices);

  /// อ่านครั้งเดียวจากเซิร์ฟเวอร์ (งานแจ้งเตือนเบื้องหลัง) ไม่ใช้แคช เพราะแคชเก่าทำให้เตือนผิด
  Future<List<CloudDevice>> fetchMine(String uid) async => _toDevices(
    await _mine(uid).get(const GetOptions(source: Source.server)).timeout(_wait),
  );

  Future<FirebaseApp> _setupApp() async {
    for (final a in Firebase.apps) {
      if (a.name == _setupAppName) return a;
    }
    return Firebase.initializeApp(
      name: _setupAppName,
      options: Firebase.app().options,
    );
  }

  @override
  Future<DeviceLogin> createDeviceLogin(String deviceId) async {
    try {
      final options = Firebase.app().options;
      // ใช้ FirebaseApp ตัวที่สอง เพื่อไม่ให้ผู้ใช้หลุดจากบัญชีของตัวเอง
      final auth = fb.FirebaseAuth.instanceFor(app: await _setupApp());
      const lower = 'abcdefghijkmnpqrstuvwxyz23456789';
      const mixed =
          'ABCDEFGHJKLMNPQRSTUVWXYZabcdefghijkmnpqrstuvwxyz23456789';
      final email =
          '${deviceId.toLowerCase()}-${_randomText(6, lower)}@${options.projectId}.firebaseapp.com';
      final password = _randomText(32, mixed);
      final cred = await auth
          .createUserWithEmailAndPassword(email: email, password: password)
          .timeout(_wait);
      final uid = cred.user?.uid ?? '';
      await auth.signOut();
      if (uid.isEmpty) throw const AuthFailure('network');
      return DeviceLogin(
        uid: uid,
        email: email,
        password: password,
        apiKey: options.apiKey,
        projectId: options.projectId,
      );
    } catch (e) {
      _fail(e);
    }
  }

  @override
  Future<void> claim({
    required String deviceId,
    required String deviceUid,
    required String name,
  }) async {
    final me = fb.FirebaseAuth.instance.currentUser;
    if (me == null) throw const AuthFailure('unavailable');
    try {
      await FirebaseFirestore.instance
          .doc('devices/$deviceId')
          .set({
            'ownerUid': me.uid,
            'deviceUid': deviceUid,
            'name': name.isEmpty ? deviceId : name,
            'linkedAt': FieldValue.serverTimestamp(),
          }, SetOptions(merge: true))
          .timeout(_wait);
    } catch (e) {
      _fail(e);
    }
  }

  @override
  Future<void> rename(String deviceId, String name) async {
    try {
      await FirebaseFirestore.instance
          .doc('devices/$deviceId')
          .update({'name': name, 'linkedAt': FieldValue.serverTimestamp()})
          .timeout(_wait);
    } catch (e) {
      _fail(e);
    }
  }

  @override
  Future<void> unlink(String deviceId) async {
    try {
      await FirebaseFirestore.instance
          .doc('devices/$deviceId')
          .delete()
          .timeout(_wait);
    } catch (e) {
      _fail(e);
    }
  }

  @override
  Future<String> sendRelay({
    required String deviceId,
    required int channel,
    required bool on,
    required int seconds,
  }) async {
    final id = _randomText(14, 'abcdefghijklmnopqrstuvwxyz0123456789');
    try {
      final ref = FirebaseFirestore.instance.doc('devices/$deviceId');
      // ใช้ transaction: ถ้าโทรศัพท์ไม่มีเน็ตจะล้มเหลวทันที ไม่ค้างคิวไปส่งทีหลัง
      // (เวลาของคำสั่งเป็นเวลาเซิร์ฟเวอร์ ถ้าส่งช้ากล่องจะเห็นเป็นคำสั่งใหม่)
      await FirebaseFirestore.instance
          .runTransaction((tx) async {
            tx.update(ref, {
              'cmd': {
                'id': id,
                'ch': channel,
                'on': on,
                'secs': seconds,
                'at': FieldValue.serverTimestamp(),
              },
            });
          }, timeout: _wait)
          .timeout(_wait + const Duration(seconds: 5));
      return id;
    } catch (e) {
      _fail(e);
    }
  }

  @override
  Future<void> markLive(String deviceId) async {
    try {
      await FirebaseFirestore.instance
          .doc('devices/$deviceId')
          .update({'live': FieldValue.serverTimestamp()})
          .timeout(_wait);
    } catch (e) {
      _fail(e);
    }
  }
}
