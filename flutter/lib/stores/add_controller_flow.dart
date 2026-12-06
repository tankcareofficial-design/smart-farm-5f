import 'dart:async';

import 'package:flutter/foundation.dart';

import '../models/wifi_network.dart';
import '../services/auth_service.dart';
import '../services/box_wifi.dart';
import '../services/cloud_farm_service.dart';
import '../services/esp32_http_service.dart';

/// ขั้นตอนเพิ่มกล่องแบบแอปกล้อง
///  prepare        เตรียมกล่อง (เสียบปลั๊ก)
///  account        สร้างรหัสเข้าใช้ของกล่องบนคลาวด์ (ต้องมีอินเทอร์เน็ต)
///  joinBox        ให้โทรศัพท์เข้า Wi-Fi ของกล่อง แอปค้นหาเองทุก 2 วินาที
///  chooseWifi     เลือก Wi-Fi บ้าน
///  password       ใส่รหัส Wi-Fi บ้าน
///  connecting     ส่งค่าให้กล่อง (บัญชีกล่อง แล้วค่อย Wi-Fi)
///  backHome       ให้โทรศัพท์กลับไปใช้ Wi-Fi บ้าน แอปผูกกล่องกับบัญชีเองทุก 3 วินาที
///  done           เสร็จ ตั้งชื่อกล่อง
enum AddStep {
  prepare,
  account,
  joinBox,
  chooseWifi,
  password,
  connecting,
  backHome,
  done,
}

/// คุยกับกล่องตอนโทรศัพท์อยู่บน Wi-Fi ของกล่อง (192.168.4.1)
abstract class BoxSetupApi {
  /// คืนรหัสกล่อง หรือโยนข้อผิดพลาดถ้ายังไม่พบ
  Future<String> findBox();
  Future<List<WifiNetwork>> scanWifi();

  /// คืน IP ในบ้านของกล่อง
  Future<String> joinHomeWifi(String ssid, String password);

  /// false = เฟิร์มแวร์เก่าไม่มีระบบคลาวด์
  Future<bool> sendCloudLogin(DeviceLogin login);

  /// ให้แอปต่อ Wi-Fi ของกล่องเอง
  Future<BoxWifiResult> joinBoxWifi();

  /// คืนโทรศัพท์ให้กลับไปใช้ Wi-Fi บ้านหรืออินเทอร์เน็ตมือถือ
  Future<void> leaveBoxWifi();
}

class Esp32BoxSetup implements BoxSetupApi {
  Esp32BoxSetup({Esp32HttpService? http, BoxWifi? wifi})
    : _wifi = wifi ?? PlatformBoxWifi(),
      _http =
          http ??
          Esp32HttpService(
            baseUrl: 'http://192.168.4.1',
            timeout: const Duration(seconds: 25),
          );
  final Esp32HttpService _http;
  final BoxWifi _wifi;

  @override
  Future<BoxWifiResult> joinBoxWifi() => _wifi.join();

  @override
  Future<void> leaveBoxWifi() => _wifi.leave();

  @override
  Future<String> findBox() async {
    final d = await _http.getDevice().timeout(const Duration(seconds: 4));
    return (d['deviceId'] ?? '').toString();
  }

  @override
  Future<List<WifiNetwork>> scanWifi() async {
    final list = await _http.scanWifi();
    final seen = <String>{};
    final unique = <WifiNetwork>[];
    list.sort((a, b) => b.rssi.compareTo(a.rssi));
    for (final n in list) {
      if (seen.add(n.ssid)) unique.add(n);
    }
    return unique;
  }

  @override
  Future<String> joinHomeWifi(String ssid, String password) async {
    final r = await _http.connectWifi(ssid: ssid, password: password);
    final ip = (r['stationIp'] ?? r['ip'] ?? '').toString().trim();
    if (r['connected'] != true || ip.isEmpty || ip == '0.0.0.0') {
      throw const Esp32HttpException('wifi-failed');
    }
    return ip;
  }

  @override
  Future<bool> sendCloudLogin(DeviceLogin login) async {
    try {
      await _http.configureCloud(
        apiKey: login.apiKey,
        projectId: login.projectId,
        email: login.email,
        password: login.password,
      );
      return true;
    } on Esp32HttpException catch (e) {
      if (e.statusCode == 404) return false;
      rethrow;
    }
  }

  void close() => _http.close();
}

class AddControllerFlow extends ChangeNotifier {
  AddControllerFlow({required this.cloud, required this.box});

  final CloudFarmService cloud;
  final BoxSetupApi box;

  AddStep _step = AddStep.prepare;
  AddStep get step => _step;

  /// รหัสข้อความผิดพลาด (หน้าจอแปลงเป็นข้อความสุภาพ) หรือ null
  String? error;
  bool busy = false;
  int findTries = 0;
  List<WifiNetwork> networks = const [];
  String ssid = '';
  String deviceId = '';
  String stationIp = '';
  bool cloudSupported = true;

  /// แอปกำลังต่อ Wi-Fi ของกล่องให้ และผลล่าสุด (null = ยังไม่เคยลอง)
  bool joiningBox = false;
  BoxWifiResult? joinResult;

  /// 0 = กำลังส่งบัญชีกล่อง, 1 = กำลังต่อ Wi-Fi บ้าน, 2 = เสร็จ
  int connectStage = 0;
  DeviceLogin? _login;
  bool _disposed = false;

  void _go(AddStep s) {
    _step = s;
    error = null;
    _notify();
  }

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  /// ขั้นที่ 1 -> 2: เตรียมบัญชีกล่องตอนยังมีอินเทอร์เน็ต
  Future<void> prepareAccount() async {
    if (busy) return;
    _go(AddStep.account);
    busy = true;
    _notify();
    try {
      _login ??= await cloud.createDeviceLogin('sf-new');
      busy = false;
      _go(AddStep.joinBox);
    } on AuthFailure catch (e) {
      busy = false;
      error = e.code == 'timeout' || e.code == 'network' ||
              e.code == 'network-request-failed'
          ? 'need-internet'
          : 'account-failed';
      _notify();
    } catch (_) {
      busy = false;
      error = 'need-internet';
      _notify();
    }
  }

  /// ให้แอปต่อ Wi-Fi ของกล่องเอง (ระบบถามผู้ใช้หนึ่งครั้ง) แล้วหากล่องทันที
  Future<void> autoJoin() async {
    if (_step != AddStep.joinBox || joiningBox) return;
    joiningBox = true;
    _notify();
    BoxWifiResult r;
    try {
      r = await box.joinBoxWifi();
    } catch (_) {
      r = BoxWifiResult.failed;
    }
    joiningBox = false;
    joinResult = r;
    _notify();
    if (r == BoxWifiResult.joined) await tryFindBox();
  }

  /// เรียกซ้ำระหว่างรอผู้ใช้เข้า Wi-Fi ของกล่อง คืน true เมื่อพบ
  Future<bool> tryFindBox() async {
    if (_step != AddStep.joinBox || busy) return false;
    busy = true;
    try {
      final id = await box.findBox();
      if (!isValidDeviceId(id)) throw const FormatException('bad id');
      deviceId = id;
      networks = await box.scanWifi();
      busy = false;
      _go(AddStep.chooseWifi);
      return true;
    } catch (_) {
      findTries++;
      busy = false;
      _notify();
      return false;
    }
  }

  Future<void> rescan() async {
    if (busy) return;
    busy = true;
    error = null;
    _notify();
    try {
      networks = await box.scanWifi();
      if (networks.isEmpty) error = 'no-wifi';
    } catch (_) {
      error = 'box-lost';
    } finally {
      busy = false;
      _notify();
    }
  }

  void chooseWifi(String name) {
    ssid = name;
    _go(AddStep.password);
  }

  void back() {
    switch (_step) {
      case AddStep.password:
        _go(AddStep.chooseWifi);
      case AddStep.chooseWifi:
        _go(AddStep.joinBox);
      case AddStep.joinBox:
      case AddStep.account:
        unawaited(box.leaveBoxWifi());
        _go(AddStep.prepare);
      case AddStep.prepare:
      case AddStep.connecting:
      case AddStep.backHome:
      case AddStep.done:
        return;
    }
  }

  /// ส่งบัญชีกล่อง แล้วให้กล่องต่อ Wi-Fi บ้าน
  Future<void> connect(String password) async {
    if (busy || _login == null) return;
    busy = true;
    connectStage = 0;
    _go(AddStep.connecting);
    try {
      cloudSupported = await box.sendCloudLogin(_login!);
    } catch (_) {
      busy = false;
      _step = AddStep.password;
      error = 'box-lost';
      _notify();
      return;
    }
    connectStage = 1;
    _notify();
    try {
      stationIp = await box.joinHomeWifi(ssid, password);
    } catch (_) {
      busy = false;
      _step = AddStep.password;
      error = 'wifi-failed';
      _notify();
      return;
    }
    connectStage = 2;
    // กล่องอยู่ Wi-Fi บ้านแล้ว ให้โทรศัพท์กลับไปใช้เน็ตปกติ เพื่อผูกกล่องกับบัญชี
    try {
      await box.leaveBoxWifi();
    } catch (_) {}
    busy = false;
    _go(cloudSupported ? AddStep.backHome : AddStep.done);
  }

  /// เรียกซ้ำหลังผู้ใช้กลับไปใช้ Wi-Fi บ้าน คืน true เมื่อผูกกับบัญชีสำเร็จ
  Future<bool> tryClaim(String defaultName) async {
    if (_step != AddStep.backHome || busy || _login == null) return false;
    busy = true;
    try {
      await cloud.claim(
        deviceId: deviceId,
        deviceUid: _login!.uid,
        name: defaultName,
      );
      busy = false;
      _go(AddStep.done);
      return true;
    } on AuthFailure catch (e) {
      busy = false;
      if (e.code == 'permission-denied') {
        error = 'owned-by-other';
      }
      _notify();
      return false;
    } catch (_) {
      busy = false;
      _notify();
      return false;
    }
  }

  /// ตั้งชื่อกล่องตอนจบ (ไม่บังคับ)
  Future<void> rename(String name) async {
    final n = name.trim();
    if (n.isEmpty || !cloudSupported) return;
    try {
      await cloud.rename(deviceId, n.length > 40 ? n.substring(0, 40) : n);
    } catch (_) {
      // ชื่อเริ่มต้นยังใช้ได้ เปลี่ยนทีหลังจากหน้าแรกได้
    }
  }

  @override
  void dispose() {
    _disposed = true;
    if (_step != AddStep.done) unawaited(box.leaveBoxWifi());
    super.dispose();
  }
}
