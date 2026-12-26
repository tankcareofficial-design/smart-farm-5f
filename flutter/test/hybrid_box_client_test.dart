import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:smart_farm/services/hybrid_box_client.dart';

/// ท่อผ่านเน็ตจำลอง: จดคำขอ ตอบ 200
class _Cloud extends http.BaseClient {
  final calls = <String>[];
  @override
  Future<http.StreamedResponse> send(http.BaseRequest r) async {
    calls.add('${r.method} ${r.url.path}');
    return http.StreamedResponse(
      Stream.value(utf8.encode('{"via":"cloud"}')),
      200,
    );
  }
}

const _id = 'sf-64B9509FC114';

void main() {
  late bool home; // มือถืออยู่ใน Wi-Fi เดียวกับกล่องไหม
  late bool hang; // Wi-Fi ค้าง (ส่งไปแล้วไม่ตอบ)
  late List<String> localCalls;
  late String deviceIdOnLan;

  MockClient lan() => MockClient((r) async {
    localCalls.add('${r.method} ${r.url}');
    if (hang) {
      await Future<void>.delayed(const Duration(seconds: 1));
    }
    if (!home) throw const SocketException('No route to host');
    if (r.url.path == '/api/device') {
      return http.Response('{"deviceId":"$deviceIdOnLan"}', 200);
    }
    return http.Response('{"via":"local"}', 200);
  });

  setUp(() {
    home = true;
    hang = false;
    localCalls = [];
    deviceIdOnLan = _id;
  });

  HybridBoxClient make(_Cloud cloud, {Duration probeEvery = const Duration(hours: 1)}) =>
      HybridBoxClient(
        localBases: ['192.168.1.50', 'http://192.168.4.1/'],
        expectedDeviceId: _id,
        cloud: cloud,
        localClient: lan(),
        localTimeout: const Duration(milliseconds: 200),
        probeTimeout: const Duration(milliseconds: 200),
        probeEvery: probeEvery,
      );

  test('at home: talks directly, never touches the cloud', () async {
    final cloud = _Cloud();
    final c = make(cloud);
    final r = await c.get(Uri.parse('http://box/api/state'));
    expect(jsonDecode(r.body)['via'], 'local');
    expect(c.route.value, BoxRoute.local);
    expect(cloud.calls, isEmpty);
    expect(localCalls.last, contains('/api/state'));
  });

  test('away from home: falls back to the cloud', () async {
    home = false;
    final cloud = _Cloud();
    final c = make(cloud);
    final r = await c.get(Uri.parse('http://box/api/state'));
    expect(jsonDecode(r.body)['via'], 'cloud');
    expect(c.route.value, BoxRoute.cloud);
    // ใช้เน็ตแล้วไม่ต้องลองในบ้านซ้ำทุกคำขอ
    final before = localCalls.length;
    await c.get(Uri.parse('http://box/api/v3/clock'));
    expect(localCalls.length, before);
  });

  test('another box on the same address is not trusted', () async {
    deviceIdOnLan = 'sf-000000000000';
    final cloud = _Cloud();
    final c = make(cloud);
    final r = await c.get(Uri.parse('http://box/api/state'));
    expect(jsonDecode(r.body)['via'], 'cloud');
  });

  test('Wi-Fi drops mid-session: GET retried via cloud and route switches', () async {
    final cloud = _Cloud();
    final c = make(cloud);
    await c.get(Uri.parse('http://box/api/state'));
    expect(c.route.value, BoxRoute.local);
    home = false;
    final r = await c.get(Uri.parse('http://box/api/state'));
    expect(jsonDecode(r.body)['via'], 'cloud');
    expect(c.route.value, BoxRoute.cloud);
  });

  test('POST that may have reached the box is not sent twice', () async {
    final cloud = _Cloud();
    final c = make(cloud);
    await c.get(Uri.parse('http://box/api/state'));
    hang = true; // คำสั่งไปถึงแล้วแต่ไม่ได้คำตอบ
    await expectLater(
      c.post(Uri.parse('http://box/api/relay'), body: '{"ch":1}'),
      throwsA(isA<TimeoutException>()),
    );
    expect(cloud.calls, isEmpty);
    expect(c.route.value, BoxRoute.cloud); // คำขอถัดไปไปทางเน็ต
  });

  test('POST that never reached the box is sent via cloud', () async {
    final cloud = _Cloud();
    final c = make(cloud);
    await c.get(Uri.parse('http://box/api/state'));
    home = false;
    final r = await c.post(Uri.parse('http://box/api/relay'), body: '{"ch":1}');
    expect(jsonDecode(r.body)['via'], 'cloud');
    expect(cloud.calls, ['POST /api/relay']);
  });

  test('comes back home: switches back to direct automatically', () async {
    home = false;
    final cloud = _Cloud();
    final c = make(cloud, probeEvery: const Duration(milliseconds: 50));
    await c.get(Uri.parse('http://box/api/state'));
    expect(c.route.value, BoxRoute.cloud);
    home = true;
    await Future<void>.delayed(const Duration(milliseconds: 400));
    expect(c.route.value, BoxRoute.local);
    final r = await c.get(Uri.parse('http://box/api/state'));
    expect(jsonDecode(r.body)['via'], 'local');
    c.close();
  });

  test('no cloud configured and not at home: clear error, route none', () async {
    home = false;
    final c = HybridBoxClient(
      localBases: ['192.168.1.50'],
      expectedDeviceId: _id,
      localClient: lan(),
      probeTimeout: const Duration(milliseconds: 100),
    );
    await expectLater(
      c.get(Uri.parse('http://box/api/state')),
      throwsA(isA<http.ClientException>()),
    );
    expect(c.route.value, BoxRoute.none);
  });

  test('unpaired phone at home: commands go through the account instead', () async {
    final cloud = _Cloud();
    final c = HybridBoxClient(
      localBases: ['192.168.1.50'],
      expectedDeviceId: _id,
      cloud: cloud,
      localClient: MockClient((r) async => r.url.path == '/api/device'
          ? http.Response('{"deviceId":"$_id"}', 200)
          : r.method == 'POST'
              ? http.Response('{"error":"unauthorized"}', 401)
              : http.Response('{"via":"local"}', 200)),
    );
    final relay = await c.post(Uri.parse('http://box/api/relay'), body: '{}');
    expect(jsonDecode(relay.body)['via'], 'cloud');
    // การส่งไฟล์เฟิร์มแวร์และตั้ง Wi-Fi ต้องจับคู่ในบ้านเท่านั้น
    expect((await c.post(Uri.parse('http://box/api/v3/ota'))).statusCode, 401);
    expect((await c.post(Uri.parse('http://box/api/wifi/connect'))).statusCode, 401);
    expect(cloud.calls, ['POST /api/relay']);
    c.close();
  });
}
