import 'dart:async';

import 'package:smart_farm/models/wifi_network.dart';
import 'package:smart_farm/services/auth_service.dart';
import 'package:smart_farm/services/box_wifi.dart';
import 'package:smart_farm/services/cloud_farm_service.dart';
import 'package:smart_farm/stores/add_controller_flow.dart';

class FakeAuth extends AuthService {
  FakeAuth({
    bool signedIn = false,
    this.isAvailable = true,
    this.google = false,
    this.phone = false,
  })
    : _u = signedIn
          ? const AuthUser(uid: 'u1', email: 'a@b.com', name: 'สมชาย')
          : null;
  final bool isAvailable;
  final bool google;
  final bool phone;
  AuthUser? _u;
  String? codeSentTo;

  @override
  bool get supportsGoogle => google;
  @override
  bool get supportsPhone => phone;

  @override
  Future<void> signInWithGoogle() async {
    _u = const AuthUser(uid: 'g1', email: 'g@gmail.com', name: 'ป้าสมศรี');
    notifyListeners();
  }

  @override
  Future<String> sendPhoneCode(String phoneE164) async {
    codeSentTo = phoneE164;
    return 'verif-1';
  }

  @override
  Future<void> confirmPhoneCode(String verificationId, String code) async {
    if (verificationId != 'verif-1' || code != '123456') {
      throw const AuthFailure('invalid-verification-code');
    }
    _u = AuthUser(uid: 'p1', email: '', name: '0812345678', phone: codeSentTo ?? '');
    notifyListeners();
  }

  @override
  bool get available => isAvailable;
  @override
  AuthUser? get user => _u;
  @override
  Future<void> init() async {}
  @override
  Future<void> signUp(String email, String password, String name) async {
    _u = AuthUser(uid: 'u1', email: email, name: name);
    notifyListeners();
  }

  @override
  Future<void> signIn(String email, String password) async {
    if (password != 'good-pass') throw const AuthFailure('wrong-password');
    _u = AuthUser(uid: 'u1', email: email, name: 'สมชาย');
    notifyListeners();
  }

  @override
  Future<void> sendReset(String email) async {}
  @override
  Future<void> signOut() async {
    _u = null;
    notifyListeners();
  }

  @override
  Future<void> deleteAccount() async {}
  @override
  Future<Map<String, dynamic>?> pullBackup() async => null;
  @override
  Future<void> pushBackup(Map<String, dynamic> data) async {}
}

class FakeCloud implements CloudFarmService {
  final ctrl = StreamController<List<CloudDevice>>.broadcast();
  final claims = <String, String>{};
  final names = <String, String>{};
  final unlinked = <String>[];
  AuthFailure? loginError;
  AuthFailure? claimError;
  int logins = 0;

  @override
  Stream<List<CloudDevice>> watchMine(String uid) => ctrl.stream;

  @override
  Future<DeviceLogin> createDeviceLogin(String deviceId) async {
    if (loginError != null) throw loginError!;
    logins++;
    return const DeviceLogin(
      uid: 'box-uid',
      email: 'sf-new-abc@p.firebaseapp.com',
      password: 'pppppppppppppppppppppppppppppppp',
      apiKey: 'AIzaTESTKEY0123456789',
      projectId: 'p',
    );
  }

  @override
  Future<void> claim({
    required String deviceId,
    required String deviceUid,
    required String name,
  }) async {
    if (claimError != null) throw claimError!;
    claims[deviceId] = deviceUid;
    names[deviceId] = name;
  }

  @override
  Future<void> rename(String deviceId, String name) async =>
      names[deviceId] = name;

  @override
  Future<void> unlink(String deviceId) async => unlinked.add(deviceId);

  final sent = <Map<String, Object>>[];
  AuthFailure? sendError;
  int live = 0;

  @override
  Future<String> sendRelay({
    required String deviceId,
    required int channel,
    required bool on,
    required int seconds,
  }) async {
    if (sendError != null) throw sendError!;
    final id = 'cmd${sent.length + 1}';
    sent.add({'id': id, 'device': deviceId, 'ch': channel, 'on': on, 'secs': seconds});
    return id;
  }

  @override
  Future<void> markLive(String deviceId) async => live++;
}

class FakeBox implements BoxSetupApi {
  bool reachable = true;
  bool supportsCloud = true;
  bool wifiOk = true;
  DeviceLogin? sentLogin;
  String? joinedSsid;
  BoxWifiResult autoResult = BoxWifiResult.unsupported;
  int joinCalls = 0;
  int leaveCalls = 0;

  @override
  Future<BoxWifiResult> joinBoxWifi() async {
    joinCalls++;
    return autoResult;
  }

  @override
  Future<void> leaveBoxWifi() async {
    leaveCalls++;
  }

  @override
  Future<String> findBox() async {
    if (!reachable) throw Exception('not found');
    return 'sf-00AA11BB22CC';
  }

  @override
  Future<List<WifiNetwork>> scanWifi() async => const [
    WifiNetwork(ssid: 'บ้านสวน', rssi: -50, secure: true),
    WifiNetwork(ssid: 'Neighbour', rssi: -80, secure: true),
  ];

  @override
  Future<String> joinHomeWifi(String ssid, String password) async {
    if (!wifiOk) throw Exception('bad password');
    joinedSsid = ssid;
    return '192.168.1.20';
  }

  @override
  Future<bool> sendCloudLogin(DeviceLogin login) async {
    sentLogin = login;
    return supportsCloud;
  }
}
