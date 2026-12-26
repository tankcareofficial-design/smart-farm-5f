import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

/// เส้นทางที่แอปใช้คุยกับกล่องอยู่ตอนนี้
enum BoxRoute {
  /// กำลังหาเส้นทาง (เพิ่งเปิดหน้า)
  connecting,

  /// คุยตรงในวง Wi-Fi เดียวกัน (เร็ว ไม่ใช้โควตาคลาวด์)
  local,

  /// คุยผ่านอินเทอร์เน็ต (Firebase)
  cloud,

  /// ไม่มีเส้นทางให้ใช้
  none,
}

/// http.Client ที่เลือกเส้นทางเองแบบแอปกล้อง:
///  1. ลองคุยตรงในบ้านก่อน (ยืนยันว่าเป็นกล่องเครื่องเดียวกันจาก deviceId)
///  2. ไม่ได้ -> สลับไปผ่านอินเทอร์เน็ตทันที โดยส่งคำขอเดิมซ้ำเฉพาะที่ปลอดภัย
///  3. ระหว่างใช้ผ่านอินเทอร์เน็ต ตรวจเป็นระยะว่ากลับมาในบ้านได้หรือยัง แล้วสลับกลับเอง
///
/// คำขอที่ส่งเข้ามาใช้แค่ path/query ส่วน host ถูกแทนด้วยเส้นทางที่เลือก
class HybridBoxClient extends http.BaseClient {
  HybridBoxClient({
    required List<String> localBases,
    this.expectedDeviceId,
    this.cloud,
    http.Client? localClient,
    this.localTimeout = const Duration(seconds: 4),
    this.probeTimeout = const Duration(milliseconds: 1500),
    this.probeEvery = const Duration(seconds: 20),
  }) : _localBases = _normalize(localBases),
       _local = localClient ?? http.Client();

  final List<String> _localBases;
  final String? expectedDeviceId;

  /// ท่อผ่านอินเทอร์เน็ต (null = ใช้ได้เฉพาะในบ้าน)
  final http.Client? cloud;
  final http.Client _local;
  final Duration localTimeout;
  final Duration probeTimeout;
  final Duration probeEvery;

  final ValueNotifier<BoxRoute> route = ValueNotifier(BoxRoute.connecting);
  String? _activeLocal;
  Future<String?>? _finding;
  Timer? _probeTimer;
  bool _closed = false;

  /// ที่อยู่ในบ้านที่ใช้อยู่ (ถ้าคุยตรง)
  String? get activeLocalBase => _activeLocal;

  static List<String> _normalize(List<String> bases) {
    final out = <String>[];
    for (var b in bases) {
      b = b.trim();
      if (b.isEmpty) continue;
      if (!b.startsWith('http://') && !b.startsWith('https://')) b = 'http://$b';
      while (b.endsWith('/')) {
        b = b.substring(0, b.length - 1);
      }
      if (!out.contains(b)) out.add(b);
    }
    return out;
  }

  void _setRoute(BoxRoute r) {
    if (_closed || route.value == r) return;
    route.value = r;
    if (r == BoxRoute.cloud) {
      _probeTimer ??= Timer.periodic(probeEvery, (_) => _probeBack());
    } else {
      _probeTimer?.cancel();
      _probeTimer = null;
    }
  }

  /// เช็กว่าที่อยู่นี้คือกล่องเครื่องที่ต้องการจริง
  Future<bool> _probe(String base) async {
    try {
      final r = await _local
          .get(Uri.parse('$base/api/device'))
          .timeout(probeTimeout);
      if (r.statusCode != 200) return false;
      final want = expectedDeviceId;
      if (want == null || want.isEmpty) return true;
      final data = jsonDecode(utf8.decode(r.bodyBytes));
      final got = data is Map ? data['deviceId'] : null;
      return got is String && got.toLowerCase() == want.toLowerCase();
    } catch (_) {
      return false;
    }
  }

  /// ลองทุกที่อยู่พร้อมกัน คืนที่อยู่แรกที่ตอบ (null = ไม่อยู่ในบ้าน)
  Future<String?> _findLocal() {
    if (_localBases.isEmpty) return Future.value(null);
    return _finding ??= () async {
      try {
        final done = Completer<String?>();
        var left = _localBases.length;
        for (final b in _localBases) {
          unawaited(
            _probe(b).then((ok) {
              left--;
              if (ok && !done.isCompleted) done.complete(b);
              if (left == 0 && !done.isCompleted) done.complete(null);
            }),
          );
        }
        return await done.future;
      } finally {
        _finding = null;
      }
    }();
  }

  Future<void> _probeBack() async {
    if (_closed || route.value != BoxRoute.cloud) return;
    final b = await _findLocal();
    if (b != null && !_closed) {
      _activeLocal = b;
      _setRoute(BoxRoute.local);
    }
  }

  /// การเชื่อมต่อยังไม่เกิดขึ้นเลย -> ส่งซ้ำทางอื่นได้โดยกล่องไม่ทำคำสั่งซ้ำ
  static bool _neverReached(Object e) {
    if (e is SocketException) return true;
    final s = e.toString();
    return s.contains('Connection refused') ||
        s.contains('Network is unreachable') ||
        s.contains('No route to host') ||
        s.contains('Failed host lookup') ||
        s.contains('Connection failed');
  }

  /// งานเหล่านี้กล่องไม่รับผ่านอินเทอร์เน็ต ต้องจับคู่ในบ้านเท่านั้น
  static bool _cloudAllowed(String path) =>
      path != '/api/v3/ota' &&
      !path.startsWith('/api/v3/cloud') &&
      !path.startsWith('/api/v3/pair') &&
      !path.startsWith('/api/wifi');

  http.BaseRequest _copy(http.BaseRequest src, String base, Uint8List body) {
    final q = src.url.hasQuery ? '?${src.url.query}' : '';
    final r = http.Request(src.method, Uri.parse('$base${src.url.path}$q'))
      ..headers.addAll(src.headers)
      ..followRedirects = src.followRedirects
      ..persistentConnection = src.persistentConnection;
    if (body.isNotEmpty) r.bodyBytes = body;
    return r;
  }

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    if (_closed) throw http.ClientException('closed', request.url);
    final body = await request.finalize().toBytes();
    final isGet = request.method.toUpperCase() == 'GET';

    if (route.value != BoxRoute.cloud || cloud == null) {
      final base = _activeLocal ?? await _findLocal();
      if (base != null) {
        try {
          final res = await _local
              .send(_copy(request, base, body))
              .timeout(localTimeout);
          // อ่านทั้งก้อนภายในเวลา เพื่อไม่ค้างกลางทาง
          final bytes = await res.stream.toBytes().timeout(localTimeout);
          _activeLocal = base;
          _setRoute(BoxRoute.local);
          // มือถือเครื่องนี้ยังไม่ได้จับคู่กับกล่องใน Wi-Fi บ้าน (401 = กล่องไม่ได้ทำคำสั่ง)
          // แต่เข้าสู่ระบบเป็นเจ้าของแล้ว: ออกจาก try ไปส่งผ่านบัญชีด้านล่างแทน
          // ผู้ใช้ไม่ต้องไปกดปุ่มที่กล่อง
          final useAccount = res.statusCode == 401 &&
              !isGet &&
              cloud != null &&
              _cloudAllowed(request.url.path);
          if (!useAccount) {
            return http.StreamedResponse(
              Stream.value(bytes),
              res.statusCode,
              headers: res.headers,
              request: request,
              reasonPhrase: res.reasonPhrase,
            );
          }
        } catch (e) {
          _activeLocal = null;
          if (cloud == null) {
            _setRoute(BoxRoute.none);
            rethrow;
          }
          _setRoute(BoxRoute.cloud);
          // POST ที่อาจถึงกล่องแล้ว (เช่น หมดเวลา) ห้ามส่งซ้ำ กันสั่งงานสองครั้ง
          if (!isGet && !_neverReached(e)) rethrow;
        }
      } else if (cloud == null) {
        _setRoute(BoxRoute.none);
        throw http.ClientException('box not reachable', request.url);
      } else {
        _setRoute(BoxRoute.cloud);
      }
    }
    return cloud!.send(_copy(request, 'http://box.cloud', body));
  }

  @override
  void close() {
    _closed = true;
    _probeTimer?.cancel();
    _local.close();
    cloud?.close();
  }
}
