import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;

import 'box_key_store.dart';

/// ผลตรวจเวอร์ชันแอปจาก Firebase Hosting (updates/app.json)
class AppUpdateInfo {
  const AppUpdateInfo({
    required this.latestVersion,
    required this.latestBuild,
    required this.hasUpdate,
    this.apkUrl,
    this.notes = '',
  });
  final String latestVersion;
  final int latestBuild;
  final bool hasUpdate;
  final String? apkUrl;
  final String notes;
}

/// อัปเดตแอป (ดาวน์โหลด APK ติดตั้งทับ) และเฟิร์มแวร์ ESP32 (OTA)
class UpdateService {
  UpdateService({http.Client? client}) : _client = client ?? http.Client();

  /// ไฟล์บอกรุ่นล่าสุด สร้างโดย CI ตอนออกรุ่น (docs/UPDATE_HOSTING_TH.md)
  static const String appManifest = 'https://ok-42fab.web.app/updates/app.json';

  final http.Client _client;

  static int compareVersion(String a, String b) {
    final x = a.split('.').map((e) => int.tryParse(e) ?? 0).toList();
    final y = b.split('.').map((e) => int.tryParse(e) ?? 0).toList();
    for (var i = 0; i < (x.length > y.length ? x.length : y.length); i++) {
      final p = i < x.length ? x[i] : 0;
      final q = i < y.length ? y[i] : 0;
      if (p != q) return p.compareTo(q);
    }
    return 0;
  }

  /// null = ตรวจไม่ได้ (ไม่มีเน็ต หรือยังไม่เคยเผยแพร่รุ่นใด)
  Future<AppUpdateInfo?> checkApp({
    required String currentVersion,
    required int currentBuild,
  }) async {
    try {
      final r = await _client
          .get(Uri.parse('$appManifest?t=${DateTime.now().millisecondsSinceEpoch ~/ 60000}'))
          .timeout(const Duration(seconds: 10));
      if (r.statusCode != 200) return null;
      final j = jsonDecode(utf8.decode(r.bodyBytes)) as Map<String, dynamic>;
      final version = '${j['version'] ?? ''}';
      if (!RegExp(r'^\d+(\.\d+)*$').hasMatch(version)) return null;
      final build = (j['build'] as num?)?.toInt() ?? 0;
      final raw = '${j['url'] ?? ''}';
      final url = raw.startsWith('https://') ? raw : null;
      // เลข build เพิ่มทุกครั้งที่ออกรุ่น เป็นตัวเดียวกับที่ Android ใช้ตัดสินว่าติดตั้งทับได้
      final c = compareVersion(version, currentVersion);
      final newer = build > 0 && currentBuild > 0 ? build > currentBuild : c > 0;
      return AppUpdateInfo(
        latestVersion: version,
        latestBuild: build,
        hasUpdate: newer && url != null,
        apkUrl: url,
        notes: '${j['notes'] ?? ''}'.trim(),
      );
    } catch (_) {
      return null;
    }
  }

  /// ส่งไฟล์ .bin ไปที่ Controller (ต้องต่อ Wi-Fi ของกล่องอยู่) คืน null เมื่อสำเร็จ
  /// หรือข้อความ error
  Future<String?> uploadFirmware({
    required String baseUrl,
    required File file,
    String? key,
    void Function(double)? onProgress,
  }) async {
    final base = baseUrl.endsWith('/')
        ? baseUrl.substring(0, baseUrl.length - 1)
        : baseUrl;
    final boxKey = key ?? await _resolveKey(base);
    if (boxKey == null) return 'ต้องจับคู่กับกล่องก่อน: กดปุ่ม BOOT บนกล่องหนึ่งครั้ง แล้วลองใหม่ภายใน 2 นาที';
    final length = await file.length();
    if (length < 100 * 1024) return 'ไฟล์เล็กผิดปกติ ไม่ใช่เฟิร์มแวร์';
    final head = await file.openRead(0, 1).first;
    if (head.first != 0xE9) return 'ไฟล์นี้ไม่ใช่ไฟล์อัปเดตของกล่องควบคุม';
    final req = http.MultipartRequest('POST', Uri.parse('$base/api/v3/ota'))
      ..headers['X-SF-Key'] = boxKey
      ..files.add(
        http.MultipartFile(
          'firmware',
          file.openRead(),
          length,
          filename: 'firmware.bin',
        ),
      );
    try {
      final res = await _client.send(req).timeout(const Duration(minutes: 3));
      final body = await res.stream.bytesToString();
      onProgress?.call(1);
      if (res.statusCode == 200) return null;
      try {
        final j = jsonDecode(body) as Map<String, dynamic>;
        return (j['message'] ?? j['error'] ?? body).toString();
      } catch (_) {
        return 'HTTP ${res.statusCode}';
      }
    } catch (e) {
      return 'เชื่อมต่อกล่องไม่ได้: $e';
    }
  }

  // ---- OTA ออนไลน์ (กล่องดาวน์โหลดเอง ผ่านอินเทอร์เน็ตของกล่อง) ----

  static String _b(String baseUrl) => baseUrl.endsWith('/')
      ? baseUrl.substring(0, baseUrl.length - 1)
      : baseUrl;

  /// สถานะ OTA ของกล่อง (`ota` object) หรือ null ถ้าต่อไม่ได้
  Future<Map<String, dynamic>?> otaStatus(String baseUrl) async {
    try {
      final r = await _client
          .get(Uri.parse('${_b(baseUrl)}/api/v3/ota/status'))
          .timeout(const Duration(seconds: 5));
      if (r.statusCode != 200) return null;
      final j = jsonDecode(utf8.decode(r.bodyBytes)) as Map<String, dynamic>;
      return (j['ota'] as Map?)?.cast<String, dynamic>();
    } catch (_) {
      return null;
    }
  }

  /// สั่งกล่องตรวจรุ่นล่าสุดบน Firebase Hosting คืน null เมื่อรับคำสั่งแล้ว
  Future<String?> otaStartCheck(String baseUrl) =>
      _post('${_b(baseUrl)}/api/v3/ota/check', const {});

  /// หารหัสประจำกล่อง: ใช้ที่จำไว้ ถ้าไม่มีให้จับคู่ (ผู้ใช้ต้องกดปุ่ม BOOT บนกล่อง) คืน null ถ้าจับคู่ไม่ได้
  Future<String?> _resolveKey(String base) async {
    try {
      final d = await _client
          .get(Uri.parse('$base/api/device'))
          .timeout(const Duration(seconds: 5));
      final id =
          (jsonDecode(utf8.decode(d.bodyBytes)) as Map)['deviceId']?.toString();
      if (id == null || id.isEmpty) return null;
      final saved = await BoxKeyStore.read(id);
      if (saved != null) return saved;
      final p = await _client
          .post(Uri.parse('$base/api/v3/pair'))
          .timeout(const Duration(seconds: 5));
      if (p.statusCode != 200) return null;
      final k = (jsonDecode(utf8.decode(p.bodyBytes)) as Map)['key']?.toString();
      if (k == null || k.isEmpty) return null;
      await BoxKeyStore.write(id, k);
      return k;
    } catch (_) {
      return null;
    }
  }

  /// สั่งกล่องดาวน์โหลดและติดตั้งเอง (ต้องจับคู่กับกล่องแล้ว)
  Future<String?> otaStartInstall(String baseUrl, {String? key}) async {
    final boxKey = key ?? await _resolveKey(_b(baseUrl));
    if (boxKey == null) return 'pair_required';
    return _post('${_b(baseUrl)}/api/v3/ota/install', {'X-SF-Key': boxKey});
  }

  Future<String?> _post(String url, Map<String, String> headers) async {
    try {
      final r = await _client
          .post(Uri.parse(url), headers: headers)
          .timeout(const Duration(seconds: 6));
      if (r.statusCode == 202 || r.statusCode == 200) return null;
      try {
        final j = jsonDecode(utf8.decode(r.bodyBytes)) as Map<String, dynamic>;
        return (j['error'] ?? j['code'] ?? 'HTTP ${r.statusCode}').toString();
      } catch (_) {
        return 'HTTP ${r.statusCode}';
      }
    } catch (e) {
      return 'network';
    }
  }
}
