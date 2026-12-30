import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

import '../models/wifi_network.dart';
import 'box_key_store.dart';

class Esp32HttpException implements Exception {
  const Esp32HttpException(
    this.message, {
    this.statusCode,
    this.errorCode,
    this.path,
  });

  final String message;
  final int? statusCode;
  final String? errorCode;
  final String? path;

  @override
  String toString() {
    final code = statusCode;
    final route = path == null ? '' : ' [$path]';
    final apiCode = errorCode == null ? '' : ' ($errorCode)';
    return code == null
        ? '$message$apiCode$route'
        : 'HTTP $code: $message$apiCode$route';
  }
}

class Esp32HttpService {
  Esp32HttpService({
    String baseUrl = 'http://192.168.4.1',
    http.Client? client,
    this.timeout = const Duration(seconds: 4),
  }) : _baseUrl = _normalizeBaseUrl(baseUrl),
       _client = client ?? http.Client();

  final http.Client _client;
  final Duration timeout;

  String _baseUrl;
  String? _deviceId;
  String? _boxKey;

  /// รหัสประจำกล่องที่ใช้อยู่ (null = ยังไม่ได้จับคู่) ให้บริการอื่น เช่น อัปเดตเฟิร์มแวร์ ใช้ร่วมกัน
  String? get boxKey => _boxKey;
  String? get deviceId => _deviceId;

  String get baseUrl => _baseUrl;

  set baseUrl(String value) {
    _baseUrl = _normalizeBaseUrl(value);
  }

  Uri _uri(String path) => Uri.parse('$_baseUrl$path');

  Future<Map<String, dynamic>> getDevice() async {
    final data = await _getJsonWithRetry('/api/device');
    final id = data['deviceId']?.toString();
    if (id != null && id.isNotEmpty && id != _deviceId) {
      _deviceId = id;
      _boxKey = await BoxKeyStore.read(id);
    }
    return data;
  }

  /// จับคู่กับกล่อง: ผู้ใช้ต้องกดปุ่ม BOOT บนกล่องหนึ่งครั้งก่อน (หน้าต่าง 2 นาที)
  Future<String> pair() async {
    final response = await _rawPost('/api/v3/pair', const <String, dynamic>{});
    final data = _decodeResponse(response, '/api/v3/pair');
    final key = data['key']?.toString() ?? '';
    final id = data['deviceId']?.toString() ?? _deviceId ?? '';
    if (key.isEmpty) {
      throw const Esp32HttpException('กล่องไม่ส่งรหัสจับคู่กลับมา');
    }
    _boxKey = key;
    if (id.isNotEmpty) {
      _deviceId = id;
      await BoxKeyStore.write(id, key);
    }
    return key;
  }

  Future<Map<String, dynamic>> getState() {
    return _getJson('/api/state');
  }

  Future<Map<String, dynamic>> getRelays() {
    return _getJson('/api/relays');
  }

  Future<List<WifiNetwork>> scanWifi() async {
    const maxPolls = 30;
    for (var poll = 0; poll < maxPolls; poll++) {
      final data = await _getJson('/api/wifi/scan');
      if (data['scanning'] == true) {
        await Future<void>.delayed(const Duration(milliseconds: 350));
        continue;
      }

      final raw = data['networks'];
      if (raw is! List) return const <WifiNetwork>[];
      return raw
          .whereType<Map>()
          .map((item) => WifiNetwork.fromJson(Map<String, dynamic>.from(item)))
          .where((network) => network.ssid.isNotEmpty)
          .toList();
    }

    throw const Esp32HttpException(
      'การสแกน Wi-Fi ใช้เวลานานเกินไป กรุณาลองใหม่',
      errorCode: 'wifi_scan_timeout',
      path: '/api/wifi/scan',
    );
  }

  Future<Map<String, dynamic>> connectWifi({
    required String ssid,
    required String password,
  }) {
    return _postJson('/api/wifi/connect', <String, dynamic>{
      'ssid': ssid,
      'password': password,
    });
  }

  Future<Map<String, dynamic>> emergencyStop() {
    return _postJson('/api/emergency-stop', const <String, dynamic>{});
  }

  Future<Map<String, dynamic>> releaseEmergencyStop() {
    return _postJson('/api/emergency-release', const <String, dynamic>{});
  }

  Future<Map<String, dynamic>> getClock() => _getJson('/api/v3/clock');

  Future<Map<String, dynamic>> syncClock() {
    final now = DateTime.now();
    return _postJson('/api/v3/clock/sync', <String, dynamic>{
      'year': now.year,
      'month': now.month,
      'day': now.day,
      'dayOfWeek': now.weekday,
      'hour': now.hour,
      'minute': now.minute,
      'second': now.second,
      'source': 'phone_local',
    });
  }

  Future<Map<String, dynamic>> getSnapshot() => _getJson('/api/v3/snapshot');

  Future<Map<String, dynamic>> getRuntime() => _getJson('/api/v3/runtime');

  // บันทึกข้อมูลฟาร์ม (สำหรับเทรน AI)
  Future<Map<String, dynamic>> getLogInfo() => _getJson('/api/v3/log/info');

  Future<Map<String, dynamic>> getLogChunk({
    required int file,
    required int offset,
    int length = 12000,
  }) => _getJson('/api/v3/log/chunk?file=$file&offset=$offset&len=$length');

  // สมอง AI ในกล่อง: สิ่งที่กำลังคิด, ตั้งค่าแปลง, เหตุการณ์เปิด-ปิด, ข้อมูลช่อง, ตำแหน่งพยากรณ์
  Future<Map<String, dynamic>> getAi() => _getJson('/api/v3/ai');

  Future<Map<String, dynamic>> setAiPlot(Map<String, dynamic> plot) =>
      _postJson('/api/v3/ai/plot', plot);

  Future<Map<String, dynamic>> getRelayEvents({int count = 60}) =>
      _getJson('/api/v3/events?n=$count');

  Future<Map<String, dynamic>> setChannelInfo({
    required int channel,
    double? flowLpm,
    double? watts,
  }) => _postJson('/api/v3/channels', <String, dynamic>{
    'ch': channel,
    'flowLpm': ?flowLpm,
    'watts': ?watts,
  });

  // เซ็นเซอร์เสริม (ดิน/ระดับน้ำ/แสง/แรงดัน) และคาลิเบรต what = soil_dry|soil_wet|tank_empty|tank_full
  Future<Map<String, dynamic>> getSensors() => _getJson('/api/v3/sensors');

  Future<Map<String, dynamic>> calibrateSensor(String what) =>
      _postJson('/api/v3/sensors/cal', <String, dynamic>{'what': what});

  /// Wi-Fi ของกล่อง (ต้องอยู่บ้านเดียวกับกล่อง) lock = null คือดูสถานะอย่างเดียว
  Future<Map<String, dynamic>> boxAccessPoint({bool? lock}) =>
      _postJson('/api/v3/ap', <String, dynamic>{'lock': ?lock});

  // โหมดพ่นหมอก (GET = สถานะ+ค่าตั้ง, POST = ส่งเฉพาะฟิลด์ที่เปลี่ยน)
  Future<Map<String, dynamic>> getMist() => _getJson('/api/v3/mist');

  Future<Map<String, dynamic>> setMist(Map<String, dynamic> changes) =>
      _postJson('/api/v3/mist', changes);

  Future<Map<String, dynamic>> clearLog() =>
      _postJson('/api/v3/log/clear', const <String, dynamic>{});

  Future<Map<String, dynamic>> requestDevice({
    required String deviceId,
    required bool on,
    bool force = false,
    int overrideSeconds = 300,
  }) => _postJson('/api/v3/devices/request', <String, dynamic>{
    'deviceId': deviceId,
    'desiredState': on ? 'on' : 'off',
    'force': force,
    'overrideSeconds': overrideSeconds,
  });

  /// อัปเดตกล่องออนไลน์ (กล่องดาวน์โหลดเอง ตรวจ SHA-256) ใช้ได้ทั้งในบ้านและผ่านอินเทอร์เน็ต
  Future<Map<String, dynamic>> otaStatus() async {
    final data = await _getJsonWithRetry('/api/v3/ota/status');
    final ota = data['ota'];
    return ota is Map ? Map<String, dynamic>.from(ota) : <String, dynamic>{};
  }

  Future<void> otaCheck() => _postJson('/api/v3/ota/check', const <String, dynamic>{});
  Future<void> otaInstall() => _postJson('/api/v3/ota/install', const <String, dynamic>{});

  Future<Map<String, dynamic>> saveDeviceProfile(
    Map<String, dynamic> profile,
  ) => _postJson('/api/v3/devices/config', profile);

  Future<Map<String, dynamic>> deleteDeviceProfile(String deviceId) =>
      _postJson('/api/v3/devices/delete', <String, dynamic>{'deviceId': deviceId});

  Future<Map<String, dynamic>> evaluateDevice(String deviceId) => _postJson(
    '/api/v3/devices/evaluate',
    <String, dynamic>{'deviceId': deviceId},
  );

  Future<Map<String, dynamic>> getAutomations() =>
      _getJson('/api/v2/automations');

  Future<Map<String, dynamic>> saveAutomation(Map<String, dynamic> rule) =>
      _postJson('/api/v2/automations', rule);

  Future<Map<String, dynamic>> deleteAutomation(String id) =>
      _postJson('/api/v2/automations/delete', <String, dynamic>{'id': id});

  Future<Map<String, dynamic>> testAutomation(String id) =>
      _postJson('/api/v2/automations/test', <String, dynamic>{'id': id});

  Future<Map<String, dynamic>> setRelay({
    required int channel,
    required bool on,
    int overrideSeconds = 300,
  }) {
    return _postJson('/api/relay', <String, dynamic>{
      'channel': channel,
      'on': on,
      'overrideSeconds': overrideSeconds,
    });
  }


  /// ส่งบัญชีคลาวด์ให้กล่อง (ต้องจับคู่กับกล่องแล้ว)
  Future<Map<String, dynamic>> configureCloud({
    required String apiKey,
    required String projectId,
    required String email,
    required String password,
  }) => _postJson(
    '/api/v3/cloud/config',
    <String, dynamic>{
      'apiKey': apiKey,
      'projectId': projectId,
      'email': email,
      'password': password,
    },
  );

  Future<Map<String, dynamic>> getCloudStatus() =>
      _getJson('/api/v3/cloud/status');

  Future<Map<String, dynamic>> _getJsonWithRetry(String path) async {
    const delays = <Duration>[
      Duration.zero,
      Duration(milliseconds: 300),
      Duration(milliseconds: 800),
    ];
    Object? lastError;
    for (final delay in delays) {
      if (delay != Duration.zero) await Future<void>.delayed(delay);
      try {
        return await _getJson(path);
      } catch (error) {
        lastError = error;
      }
    }
    throw lastError ?? const Esp32HttpException('ไม่พบกล่องควบคุม');
  }

  Future<Map<String, dynamic>> _getJson(String path) async {
    try {
      final response = await _client
          .get(
            _uri(path),
            headers: const <String, String>{
              'Accept': 'application/json',
              'Cache-Control': 'no-cache',
            },
          )
          .timeout(timeout);

      return _decodeResponse(response, path);
    } on Esp32HttpException {
      rethrow;
    } catch (error) {
      throw Esp32HttpException('ติดต่อกล่องควบคุมไม่สำเร็จ: $error');
    }
  }

  Future<http.Response> _rawPost(
    String path,
    Map<String, dynamic> body, {
    Map<String, String> headers = const <String, String>{},
  }) async {
    try {
      if (kDebugMode) {
        final safeBody = Map<String, dynamic>.from(body);
        if (safeBody.containsKey('password')) safeBody['password'] = '***';
        if (safeBody.containsKey('apiKey')) safeBody['apiKey'] = '***';
        debugPrint('[ESP32 HTTP] POST $path ${jsonEncode(safeBody)}');
      }
      final key = _boxKey;
      final response = await _client
          .post(
            _uri(path),
            headers: <String, String>{
              'Accept': 'application/json',
              'Content-Type': 'application/json',
              'X-SF-Key': ?key,
              ...headers,
            },
            body: jsonEncode(body),
          )
          .timeout(timeout);

      if (kDebugMode) {
        debugPrint(
          '[ESP32 HTTP] ${response.statusCode} $path ${utf8.decode(response.bodyBytes)}',
        );
      }
      return response;
    } catch (error) {
      throw Esp32HttpException('ส่งคำสั่งไปกล่องควบคุมไม่สำเร็จ: $error');
    }
  }

  Future<Map<String, dynamic>> _postJson(
    String path,
    Map<String, dynamic> body, {
    Map<String, String> headers = const <String, String>{},
  }) async {
    var response = await _rawPost(path, body, headers: headers);
    if (response.statusCode == 401) {
      // ยังไม่ได้จับคู่ หรือรหัสเก่าใช้ไม่ได้ (เช่น รีเซ็ตกล่อง) ลองจับคู่แล้วส่งซ้ำหนึ่งครั้ง
      final stale = _deviceId;
      if (stale != null) await BoxKeyStore.clear(stale);
      _boxKey = null;
      try {
        await pair();
      } on Esp32HttpException catch (error) {
        if (error.errorCode == 'pair_required') {
          throw const Esp32HttpException(
            'ต้องจับคู่กับกล่องก่อน: กดปุ่ม BOOT บนกล่องหนึ่งครั้ง แล้วลองใหม่ภายใน 2 นาที',
            statusCode: 403,
            errorCode: 'pair_required',
          );
        }
        rethrow;
      }
      response = await _rawPost(path, body, headers: headers);
    }
    return _decodeResponse(response, path);
  }

  Map<String, dynamic> _decodeResponse(http.Response response, String path) {
    Map<String, dynamic> data;

    try {
      final decoded = jsonDecode(utf8.decode(response.bodyBytes));
      if (decoded is! Map) {
        throw const FormatException('JSON root is not an object');
      }
      data = Map<String, dynamic>.from(decoded);
    } catch (error) {
      throw Esp32HttpException(
        'กล่องควบคุมส่งข้อมูลที่อ่านไม่ได้: $error',
        statusCode: response.statusCode,
        path: path,
      );
    }

    if (response.statusCode < 200 || response.statusCode >= 300) {
      final message =
          data['message']?.toString() ??
          data['error']?.toString() ??
          'คำขอไม่สำเร็จ';
      throw Esp32HttpException(
        message,
        statusCode: response.statusCode,
        errorCode: data['error']?.toString(),
        path: path,
      );
    }

    if (data['ok'] == false) {
      throw Esp32HttpException(
        data['message']?.toString() ??
            data['error']?.toString() ??
            'กล่องควบคุมตอบกลับว่าไม่สำเร็จ',
        statusCode: response.statusCode,
        errorCode: data['error']?.toString(),
        path: path,
      );
    }

    return data;
  }

  void close() {
    _client.close();
  }

  static String _normalizeBaseUrl(String value) {
    var result = value.trim();

    if (result.isEmpty) {
      result = 'http://192.168.4.1';
    }

    if (!result.startsWith('http://') && !result.startsWith('https://')) {
      result = 'http://$result';
    }

    while (result.endsWith('/')) {
      result = result.substring(0, result.length - 1);
    }

    return result;
  }
}
