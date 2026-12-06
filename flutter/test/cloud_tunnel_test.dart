import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:smart_farm/services/cloud_tunnel.dart';

/// กล่องจำลองฝั่งคลาวด์: ตอบตาม path, รองรับคำขอรวม (B) ถ้า [batch] = true
class FakeTransport implements TunnelTransport {
  FakeTransport({this.batch = true});
  final bool batch;
  final calls = <String>[];
  var disposed = false;
  Duration delay = Duration.zero;

  String _body(String path) => '{"path":"$path"}';

  @override
  Future<TunnelReply> call({
    required String id,
    required String method,
    required String path,
    required String body,
    required Duration timeout,
  }) async {
    calls.add('$method $path $body'.trim());
    if (delay > Duration.zero) await Future<void>.delayed(delay);
    if (method == 'B') {
      if (!batch) return const TunnelReply(403, '{"error":"path_not_allowed"}');
      final r = path
          .split(',')
          .map((p) => {'s': 200, 'b': _body(p)})
          .toList();
      return TunnelReply(200, jsonEncode({'r': r}));
    }
    return TunnelReply(200, _body(path));
  }

  @override
  void dispose() => disposed = true;
}

Uri _u(String p) => Uri.parse('http://box.cloud$p');

void main() {
  test('poll set (state/clock/snapshot) costs one tunnel request', () async {
    final t = FakeTransport();
    final c = CloudTunnelClient(t);
    final a = await c.get(_u('/api/state'));
    final b = await c.get(_u('/api/v3/clock'));
    final s = await c.get(_u('/api/v3/snapshot'));
    expect(jsonDecode(a.body)['path'], '/api/state');
    expect(jsonDecode(b.body)['path'], '/api/v3/clock');
    expect(jsonDecode(s.body)['path'], '/api/v3/snapshot');
    expect(t.calls, ['B /api/state,/api/v3/clock,/api/v3/snapshot']);
    c.close();
    expect(t.disposed, isTrue);
  });

  test('old firmware/rules: batch refused -> single requests from then on', () async {
    final t = FakeTransport(batch: false);
    final c = CloudTunnelClient(t);
    final a = await c.get(_u('/api/state'));
    expect(a.statusCode, 200);
    expect(jsonDecode(a.body)['path'], '/api/state');
    await c.get(_u('/api/v3/clock'));
    expect(t.calls, [
      'B /api/state,/api/v3/clock,/api/v3/snapshot',
      'G /api/state',
      'G /api/v3/clock',
    ]);
    c.close();
  });

  test('GET outside poll set goes alone and is cached briefly', () async {
    final t = FakeTransport();
    var now = DateTime(2026, 1, 1);
    final c = CloudTunnelClient(t, clock: () => now);
    await c.get(_u('/api/device'));
    await c.get(_u('/api/device'));
    expect(t.calls.length, 1);
    now = now.add(const Duration(seconds: 6));
    await c.get(_u('/api/device'));
    expect(t.calls.length, 2);
    c.close();
  });

  test('POST sends body and clears cache', () async {
    final t = FakeTransport();
    final c = CloudTunnelClient(t);
    await c.get(_u('/api/device'));
    await c.post(_u('/api/relay?x=1'), body: '{"a":1}');
    await c.get(_u('/api/device'));
    expect(t.calls, [
      'G /api/device',
      'P /api/relay?x=1 {"a":1}',
      'G /api/device',
    ]);
    c.close();
  });

  test('concurrent identical GETs share one request', () async {
    final t = FakeTransport()..delay = const Duration(milliseconds: 20);
    final c = CloudTunnelClient(t);
    final rs = await Future.wait([
      c.get(_u('/api/state')),
      c.get(_u('/api/v3/snapshot')),
      c.get(_u('/api/state')),
    ]);
    expect(rs.every((r) => r.statusCode == 200), isTrue);
    expect(t.calls.length, 1);
    c.close();
  });

  test('markLive only when the tunnel is used, at most once per window', () async {
    final t = FakeTransport();
    var n = 0;
    final c = CloudTunnelClient(t, markLive: () async => n++);
    await Future<void>.delayed(Duration.zero);
    expect(n, 0); // เปิดหน้าแต่ยังไม่ใช้ท่อ (เช่นอยู่ในบ้าน) = ไม่เขียนคลาวด์
    await c.get(_u('/api/device'));
    await c.get(_u('/api/relays'));
    expect(n, 1);
    c.close();
  });

  test('timeout propagates', () async {
    final c = CloudTunnelClient(_Hang(), timeout: const Duration(milliseconds: 10));
    expect(
      () => c.get(_u('/api/device')),
      throwsA(isA<TimeoutException>()),
    );
  });

  test('is an http.Client', () {
    expect(CloudTunnelClient(FakeTransport()), isA<http.Client>());
  });
}

class _Hang implements TunnelTransport {
  @override
  Future<TunnelReply> call({
    required String id,
    required String method,
    required String path,
    required String body,
    required Duration timeout,
  }) => Completer<TunnelReply>().future.timeout(timeout);

  @override
  void dispose() {}
}
