import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:smart_farm/services/cloud_tunnel.dart';

class FakeTransport implements TunnelTransport {
  final calls = <String>[];
  var disposed = false;
  Duration delay = Duration.zero;

  @override
  Future<TunnelReply> call({
    required String id,
    required String method,
    required String path,
    required String body,
    required Duration timeout,
  }) async {
    calls.add('$method $path $body');
    if (delay > Duration.zero) await Future<void>.delayed(delay);
    return TunnelReply(200, '{"ok":true,"path":"$path"}');
  }

  @override
  void dispose() => disposed = true;
}

void main() {
  test('GET goes through tunnel and is cached briefly', () async {
    final t = FakeTransport();
    var now = DateTime(2026, 1, 1);
    final c = CloudTunnelClient(t, clock: () => now);
    final r1 = await c.get(Uri.parse('http://box.cloud/api/device'));
    expect(r1.statusCode, 200);
    expect(r1.body, contains('/api/device'));
    await c.get(Uri.parse('http://box.cloud/api/device'));
    expect(t.calls.length, 1);
    now = now.add(const Duration(seconds: 5));
    await c.get(Uri.parse('http://box.cloud/api/device'));
    expect(t.calls.length, 2);
    c.close();
    expect(t.disposed, isTrue);
  });

  test('POST sends body, clears cache', () async {
    final t = FakeTransport();
    final c = CloudTunnelClient(t);
    await c.get(Uri.parse('http://box.cloud/api/state'));
    await c.post(Uri.parse('http://box.cloud/api/relay?x=1'), body: '{"a":1}');
    await c.get(Uri.parse('http://box.cloud/api/state'));
    expect(t.calls, [
      'G /api/state ',
      'P /api/relay?x=1 {"a":1}',
      'G /api/state ',
    ]);
    c.close();
  });

  test('concurrent identical GETs share one request', () async {
    final t = FakeTransport()..delay = const Duration(milliseconds: 20);
    final c = CloudTunnelClient(t);
    final rs = await Future.wait([
      c.get(Uri.parse('http://box.cloud/api/a')),
      c.get(Uri.parse('http://box.cloud/api/a')),
    ]);
    expect(rs.every((r) => r.statusCode == 200), isTrue);
    expect(t.calls.length, 1);
    c.close();
  });

  test('markLive fires on start', () async {
    final t = FakeTransport();
    var n = 0;
    final c = CloudTunnelClient(t, markLive: () async => n++);
    await Future<void>.delayed(Duration.zero);
    expect(n, 1);
    c.close();
  });

  test('timeout propagates', () async {
    final t = _Hang();
    final c = CloudTunnelClient(t, timeout: const Duration(milliseconds: 10));
    expect(
      () => c.get(Uri.parse('http://box.cloud/api/x')),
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
  }) =>
      Completer<TunnelReply>().future.timeout(timeout);

  @override
  void dispose() {}
}
