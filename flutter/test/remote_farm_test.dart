import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:smart_farm/screens/remote_farm_screen.dart';
import 'package:smart_farm/services/auth_scope.dart';
import 'package:smart_farm/services/auth_service.dart';
import 'package:smart_farm/services/cloud_farm_service.dart';

class _Auth extends AuthService {
  _Auth({this.signedIn = true});
  final bool signedIn;
  @override
  bool get available => true;
  @override
  AuthUser? get user =>
      signedIn ? const AuthUser(uid: 'u1', email: 'a@b.com', name: 'a') : null;
  @override
  Future<void> init() async {}
  @override
  Future<void> signUp(String email, String password, String name) async {}
  @override
  Future<void> signIn(String email, String password) async {}
  @override
  Future<void> sendReset(String email) async {}
  @override
  Future<void> signOut() async {}
  @override
  Future<void> deleteAccount() async {}
  @override
  Future<Map<String, dynamic>?> pullBackup() async => null;
  @override
  Future<void> pushBackup(Map<String, dynamic> data) async {}
}

class _Cloud implements CloudFarmService {
  final ctrl = StreamController<List<CloudDevice>>.broadcast();
  final claims = <String, String>{};
  final unlinked = <String>[];
  String? watchedUid;
  bool claimDenied = false;

  @override
  Stream<List<CloudDevice>> watchMine(String uid) {
    watchedUid = uid;
    return ctrl.stream;
  }

  @override
  Future<DeviceLogin> createDeviceLogin(String deviceId) async => DeviceLogin(
    uid: 'dev-$deviceId',
    email: '${deviceId.toLowerCase()}-x@p.firebaseapp.com',
    password: 'p' * 32,
    apiKey: 'AIzaTESTKEY0123456789',
    projectId: 'p',
  );

  @override
  Future<void> claim({
    required String deviceId,
    required String deviceUid,
    required String name,
  }) async {
    if (claimDenied) throw const AuthFailure('permission-denied');
    claims[deviceId] = deviceUid;
  }

  @override
  Future<void> unlink(String deviceId) async => unlinked.add(deviceId);
}

class _Box implements CloudBoxApi {
  _Box({this.id = 'sf-00AA11BB22CC', this.reachable = true});
  final String id;
  final bool reachable;
  DeviceLogin? configured;

  @override
  Future<String> readDeviceId() async {
    if (!reachable) throw const AuthFailure('box-unreachable');
    return id;
  }

  @override
  Future<void> configure(DeviceLogin login) async => configured = login;
}

final _now = DateTime(2026, 12, 6, 12, 0);

Widget _host(AuthService auth, _Cloud cloud, _Box box) => MaterialApp(
  home: AuthScope(
    auth: auth,
    child: RemoteFarmScreen(
      controllerBaseUrl: 'http://192.168.4.1',
      cloud: cloud,
      box: box,
      clock: () => _now,
    ),
  ),
);

void main() {
  group('CloudDevice', () {
    test('parses Firestore fields and relay bits', () {
      final d = CloudDevice.fromMap('sf-00AA11BB22CC', {
        'name': '  แปลงผัก ',
        'relays': 5,
        'emergency': true,
        'soil': 45,
        'temp': 30.5,
        'hum': null,
        'fw': '0.9.0',
      }, lastSeen: _now);
      expect(d.name, 'แปลงผัก');
      expect(d.relayOn(0), isTrue);
      expect(d.relayOn(1), isFalse);
      expect(d.relayOn(2), isTrue);
      expect(d.soil, 45.0);
      expect(d.hum, isNull);
      expect(d.emergency, isTrue);
    });

    test('missing name falls back to id; offline after 3 minutes', () {
      final d = CloudDevice.fromMap(
        'sf-1',
        {},
        lastSeen: _now.subtract(const Duration(minutes: 2)),
      );
      expect(d.name, 'sf-1');
      expect(d.isOnline(_now), isTrue);
      expect(d.isOnline(_now.add(const Duration(minutes: 2))), isFalse);
      expect(CloudDevice.fromMap('x', {}).isOnline(_now), isFalse);
    });

    test('device id format', () {
      expect(isValidDeviceId('sf-00AA11BB22CC'), isTrue);
      expect(isValidDeviceId('sf-00aa11bb22cc'), isFalse);
      expect(isValidDeviceId('../users/x'), isFalse);
    });
  });

  group('linkController', () {
    test('creates login, claims, then configures the box', () async {
      final cloud = _Cloud(), box = _Box();
      final id = await linkController(cloud: cloud, box: box, name: 'Farm');
      expect(id, 'sf-00AA11BB22CC');
      expect(cloud.claims['sf-00AA11BB22CC'], 'dev-sf-00AA11BB22CC');
      expect(box.configured?.uid, 'dev-sf-00AA11BB22CC');
    });

    test('bad id from box is refused before anything is created', () async {
      final cloud = _Cloud(), box = _Box(id: '');
      await expectLater(
        linkController(cloud: cloud, box: box, name: 'Farm'),
        throwsA(isA<AuthFailure>()),
      );
      expect(cloud.claims, isEmpty);
      expect(box.configured, isNull);
    });

    test('claim refused: box is not configured', () async {
      final cloud = _Cloud()..claimDenied = true;
      final box = _Box();
      await expectLater(
        linkController(cloud: cloud, box: box, name: 'Farm'),
        throwsA(isA<AuthFailure>()),
      );
      expect(box.configured, isNull);
    });
  });

  group('RemoteFarmScreen', () {
    testWidgets('signed out: asks to sign in', (t) async {
      await t.pumpWidget(_host(_Auth(signedIn: false), _Cloud(), _Box()));
      expect(find.byKey(const Key('remote_signin')), findsOneWidget);
      expect(find.byKey(const Key('remote_link')), findsNothing);
    });

    testWidgets('shows online device with relays and sensors', (t) async {
      final cloud = _Cloud();
      await t.pumpWidget(_host(_Auth(), cloud, _Box()));
      expect(cloud.watchedUid, 'u1');
      cloud.ctrl.add([
        CloudDevice(
          id: 'sf-00AA11BB22CC',
          name: 'แปลงผัก',
          lastSeen: _now.subtract(const Duration(seconds: 20)),
          relayMask: 1,
          soil: 41.0,
          temp: 29.5,
        ),
      ]);
      await t.pump();
      expect(find.text('แปลงผัก'), findsOneWidget);
      expect(
        find.textContaining('ออนไลน์'),
        findsOneWidget,
      );
      expect(find.text('CH1 เปิด'), findsOneWidget);
      expect(find.text('CH2 ปิด'), findsOneWidget);
      expect(find.text('41.0%'), findsOneWidget);
      expect(find.text('29.5°C'), findsOneWidget);
      await cloud.ctrl.close();
    });

    testWidgets('old lastSeen shows offline note and emergency banner', (t) async {
      final cloud = _Cloud();
      await t.pumpWidget(_host(_Auth(), cloud, _Box()));
      cloud.ctrl.add([
        CloudDevice(
          id: 'sf-00AA11BB22CC',
          name: 'A',
          lastSeen: _now.subtract(const Duration(minutes: 10)),
          emergency: true,
        ),
      ]);
      await t.pump();
      expect(find.textContaining('ออฟไลน์'), findsOneWidget);
      expect(find.textContaining('10 นาทีที่แล้ว'), findsOneWidget);
      expect(
        find.byKey(const Key('remote_emergency_sf-00AA11BB22CC')),
        findsOneWidget,
      );
      await cloud.ctrl.close();
    });

    testWidgets('link button links the connected controller', (t) async {
      final cloud = _Cloud(), box = _Box();
      await t.pumpWidget(_host(_Auth(), cloud, box));
      cloud.ctrl.add(const []);
      await t.pump();
      await t.tap(find.byKey(const Key('remote_link')));
      await t.pumpAndSettle();
      expect(box.configured, isNotNull);
      expect(find.textContaining('เชื่อมกล่องกับบัญชีแล้ว'), findsOneWidget);
      await cloud.ctrl.close();
    });

    testWidgets('unreachable controller shows friendly error', (t) async {
      final cloud = _Cloud();
      await t.pumpWidget(_host(_Auth(), cloud, _Box(reachable: false)));
      cloud.ctrl.add(const []);
      await t.pump();
      await t.tap(find.byKey(const Key('remote_link')));
      await t.pumpAndSettle();
      expect(find.textContaining('ไม่พบกล่องควบคุม'), findsOneWidget);
      expect(cloud.claims, isEmpty);
      await cloud.ctrl.close();
    });

    testWidgets('unlink asks first, then removes', (t) async {
      final cloud = _Cloud();
      await t.pumpWidget(_host(_Auth(), cloud, _Box()));
      cloud.ctrl.add([
        CloudDevice(id: 'sf-00AA11BB22CC', name: 'A', lastSeen: _now),
      ]);
      await t.pump();
      await t.tap(find.byKey(const Key('remote_menu_sf-00AA11BB22CC')));
      await t.pumpAndSettle();
      await t.tap(find.text('ยกเลิกการเชื่อม').last);
      await t.pumpAndSettle();
      expect(cloud.unlinked, isEmpty);
      await t.tap(find.byKey(const Key('remote_unlink_yes')));
      await t.pumpAndSettle();
      expect(cloud.unlinked, ['sf-00AA11BB22CC']);
      await cloud.ctrl.close();
    });
  });
}
