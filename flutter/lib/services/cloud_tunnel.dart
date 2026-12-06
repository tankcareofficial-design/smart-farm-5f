import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:http/http.dart' as http;

/// ท่อส่งคำขอ HTTP ไปกล่องผ่านอินเทอร์เน็ต (Firebase) ให้แอปเดิมใช้ได้โดยไม่ต้องแก้หน้าจอ
/// แอป -> เขียน rpc -> กล่อง (ถามเป็นระยะ) เรียก API ของตัวเอง -> เขียน res -> แอปอ่าน

class TunnelReply {
  const TunnelReply(this.status, this.body);
  final int status;
  final String body;
}

/// ส่วนที่คุยกับ Firestore (แยกไว้ให้เทสต์ได้)
abstract class TunnelTransport {
  /// ส่งคำขอแล้วรอคำตอบ (id ไม่ซ้ำ) ถ้าหมดเวลาโยน [TimeoutException]
  /// method: 'G' = GET, 'P' = POST, 'B' = GET หลาย path ในครั้งเดียว (path คั่นด้วย ,)
  Future<TunnelReply> call({
    required String id,
    required String method,
    required String path,
    required String body,
    required Duration timeout,
  });

  void dispose();
}

class _Cached {
  _Cached(this.at, this.reply);
  final DateTime at;
  final TunnelReply reply;
}

/// http.Client ที่ส่งทุกคำขอผ่านท่อ
///  - ทีละคำขอ (กล่องรับได้ทีละรายการ)
///  - GET ชุดที่หน้าแอปถามทุกรอบ (state/clock/snapshot) รวมเป็นคำขอเดียว
///    ลดทั้งเวลารอและจำนวนครั้งที่เขียน Firestore ลง ~3 เท่า
///  - GET ซ้ำภายในไม่กี่วินาทีใช้คำตอบเดิม
class CloudTunnelClient extends http.BaseClient {
  CloudTunnelClient(
    this.transport, {
    this.markLive,
    this.cacheTtl = const Duration(seconds: 5),
    this.timeout = const Duration(seconds: 25),
    this.liveEvery = const Duration(seconds: 45),
    this.batchPaths = const ['/api/state', '/api/v3/clock', '/api/v3/snapshot'],
    DateTime Function()? clock,
  }) : _clock = clock ?? DateTime.now;

  final TunnelTransport transport;

  /// บอกกล่องว่าเปิดแอปอยู่ (กล่องจะถามคำขอถี่ขึ้น)
  final Future<void> Function()? markLive;
  final Duration cacheTtl;
  final Duration timeout;
  final Duration liveEvery;
  final List<String> batchPaths;
  final DateTime Function() _clock;

  final _rand = Random.secure();
  final _cache = <String, _Cached>{};
  final _inflight = <String, Future<TunnelReply>>{};
  Future<void> _tail = Future<void>.value();
  DateTime? _liveAt;
  bool _closed = false;

  /// เฟิร์มแวร์หรือกฎรุ่นเก่าไม่รองรับคำขอรวม -> ถามทีละ path
  bool _batchOk = true;

  int requestCount = 0;

  /// บอกกล่องให้ถามถี่ขึ้น เฉพาะตอนที่ใช้ท่อจริง (ในบ้านไม่ต้องเขียนคลาวด์เลย)
  void _live() {
    final f = markLive;
    if (f == null || _closed) return;
    final now = _clock();
    final last = _liveAt;
    if (last != null && now.difference(last) < liveEvery) return;
    _liveAt = now;
    unawaited(f().catchError((Object _) {}));
  }

  String _newId() {
    const chars = 'abcdefghijklmnopqrstuvwxyz0123456789';
    return List.generate(14, (_) => chars[_rand.nextInt(chars.length)]).join();
  }

  Future<T> _serial<T>(Future<T> Function() job) {
    final c = Completer<T>();
    _tail = _tail.whenComplete(() async {
      try {
        c.complete(await job());
      } catch (e, s) {
        c.completeError(e, s);
      }
    });
    return c.future;
  }

  Future<TunnelReply> _call(String method, String path, String body) =>
      _serial(() {
        _live();
        requestCount++;
        return transport.call(
          id: _newId(),
          method: method,
          path: path,
          body: body,
          timeout: timeout,
        );
      });

  TunnelReply? _fresh(String key) {
    final hit = _cache[key];
    if (hit == null || _clock().difference(hit.at) >= cacheTtl) return null;
    return hit.reply;
  }

  /// ดึงทั้งชุดในครั้งเดียว แล้วเก็บแยกตาม path; false = ใช้คำขอรวมไม่ได้
  Future<bool> _fetchBatch() async {
    final reply = await _call('B', batchPaths.join(','), '');
    if (reply.status != 200) {
      _batchOk = false;
      return false;
    }
    final data = jsonDecode(reply.body);
    final list = data is Map ? data['r'] : null;
    if (list is! List || list.length != batchPaths.length) {
      _batchOk = false;
      return false;
    }
    final now = _clock();
    for (var i = 0; i < batchPaths.length; i++) {
      final item = list[i];
      if (item is! Map) continue;
      final s = item['s'];
      final b = item['b'];
      _cache[batchPaths[i]] = _Cached(
        now,
        TunnelReply(s is num ? s.toInt() : 502, b is String ? b : ''),
      );
    }
    return true;
  }

  Future<TunnelReply> _get(String path) async {
    final hit = _fresh(path);
    if (hit != null) return hit;
    final inBatch = _batchOk && batchPaths.contains(path);
    final key = inBatch ? '#batch' : path;
    // คำขอเดียวกันที่กำลังรอคำตอบอยู่ ใช้คำตอบร่วมกัน
    final pending = _inflight[key];
    if (pending != null) {
      final r = await pending;
      return inBatch ? (_fresh(path) ?? await _single(path)) : r;
    }
    final f = inBatch
        ? () async {
            try {
              if (await _fetchBatch()) {
                return _fresh(path) ?? const TunnelReply(502, '');
              }
            } on FormatException {
              _batchOk = false;
            } on Exception catch (e) {
              // ถูกกฎหรือกล่องรุ่นเก่าปฏิเสธ -> ถอยไปถามทีละ path
              if (!e.toString().contains('permission')) rethrow;
              _batchOk = false;
            }
            return _single(path);
          }()
        : _single(path);
    _inflight[key] = f;
    try {
      return await f;
    } finally {
      _inflight.remove(key);
    }
  }

  Future<TunnelReply> _single(String path) async {
    final r = await _call('G', path, '');
    _cache[path] = _Cached(_clock(), r);
    return r;
  }

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    if (_closed) throw StateError('tunnel closed');
    final body = await request.finalize().bytesToString();
    final path = request.url.hasQuery
        ? '${request.url.path}?${request.url.query}'
        : request.url.path;

    final TunnelReply reply;
    if (request.method.toUpperCase() == 'GET') {
      reply = await _get(path);
    } else {
      _cache.clear(); // สถานะกำลังจะเปลี่ยน
      reply = await _call('P', path, body);
      _cache.clear();
    }
    return http.StreamedResponse(
      Stream<List<int>>.value(utf8.encode(reply.body)),
      reply.status,
      headers: const {'content-type': 'application/json; charset=utf-8'},
      request: request,
    );
  }

  @override
  void close() {
    _closed = true;
    transport.dispose();
  }
}
