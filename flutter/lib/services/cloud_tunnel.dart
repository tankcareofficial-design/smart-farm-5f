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
  Future<TunnelReply> call({
    required String id,
    required String method, // 'G' | 'P'
    required String path,
    required String body,
    required Duration timeout,
  });

  void dispose();
}

/// ข้อมูลที่ MainScreen ใช้เปิดแอปเดิมแบบผ่านเน็ต
class CloudRoute {
  const CloudRoute({
    required this.deviceId,
    required this.name,
    required this.transport,
    required this.markLive,
  });

  final String deviceId;
  final String name;
  final TunnelTransport transport;

  /// บอกกล่องว่าเปิดแอปอยู่ (กล่องจะถามคำขอถี่ขึ้น)
  final Future<void> Function() markLive;
}

class _Cached {
  _Cached(this.at, this.reply);
  final DateTime at;
  final TunnelReply reply;
}

/// http.Client ที่ส่งทุกคำขอผ่านท่อ: ทีละคำขอ, GET ซ้ำภายในไม่กี่วินาทีใช้ค่าเดิม
class CloudTunnelClient extends http.BaseClient {
  CloudTunnelClient(
    this.transport, {
    Future<void> Function()? markLive,
    this.cacheTtl = const Duration(seconds: 4),
    this.timeout = const Duration(seconds: 28),
    this.liveEvery = const Duration(seconds: 45),
    DateTime Function()? clock,
  }) : _markLive = markLive,
       _clock = clock ?? DateTime.now {
    _live();
    if (_markLive != null) {
      _timer = Timer.periodic(liveEvery, (_) => _live());
    }
  }

  final TunnelTransport transport;
  final Future<void> Function()? _markLive;
  final Duration cacheTtl;
  final Duration timeout;
  final Duration liveEvery;
  final DateTime Function() _clock;

  final _rand = Random.secure();
  final _cache = <String, _Cached>{};
  final _inflight = <String, Future<TunnelReply>>{};
  Future<void> _tail = Future<void>.value();
  Timer? _timer;
  bool _closed = false;

  void _live() {
    final f = _markLive;
    if (f == null || _closed) return;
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

  Future<TunnelReply> _call(String method, String path, String body) => _serial(
    () => transport.call(
      id: _newId(),
      method: method,
      path: path,
      body: body,
      timeout: timeout,
    ),
  );

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    if (_closed) throw StateError('tunnel closed');
    final body = await request.finalize().bytesToString();
    final path = request.url.hasQuery
        ? '${request.url.path}?${request.url.query}'
        : request.url.path;
    final isGet = request.method.toUpperCase() == 'GET';
    final key = path;

    late TunnelReply reply;
    if (isGet) {
      final hit = _cache[key];
      if (hit != null && _clock().difference(hit.at) < cacheTtl) {
        reply = hit.reply;
      } else {
        // คำขอเดียวกันที่กำลังรอคำตอบอยู่ ใช้คำตอบร่วมกัน (ลดจำนวนครั้งที่เขียนขึ้นคลาวด์)
        final pending = _inflight[key];
        if (pending != null) {
          reply = await pending;
        } else {
          final f = _call('G', path, '');
          _inflight[key] = f;
          try {
            reply = await f;
            _cache[key] = _Cached(_clock(), reply);
          } finally {
            _inflight.remove(key);
          }
        }
      }
    } else {
      _cache.clear(); // สถานะอาจเปลี่ยนแล้ว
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
    _timer?.cancel();
    transport.dispose();
  }
}
