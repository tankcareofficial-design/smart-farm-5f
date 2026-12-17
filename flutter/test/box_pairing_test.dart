import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:smart_farm/services/esp32_http_service.dart';

http.Response _json(int code, Map<String, dynamic> body) =>
    http.Response(jsonEncode(body), code, headers: {'content-type': 'application/json'});

void main() {
  setUp(() => SharedPreferences.setMockInitialValues(<String, Object>{}));

  test('401 -> pairs once (BOOT pressed) and retries with the key', () async {
    var pairCalls = 0;
    var relayCalls = 0;
    final client = MockClient((req) async {
      if (req.url.path == '/api/device') {
        return _json(200, {'ok': true, 'deviceId': 'sf-1'});
      }
      if (req.url.path == '/api/v3/pair') {
        pairCalls++;
        return _json(200, {'ok': true, 'deviceId': 'sf-1', 'key': 'abc'});
      }
      relayCalls++;
      return req.headers['X-SF-Key'] == 'abc'
          ? _json(200, {'ok': true})
          : _json(401, {'error': 'unauthorized', 'message': 'Not paired'});
    });
    final svc = Esp32HttpService(client: client);
    await svc.getDevice();
    await svc.setRelay(channel: 1, on: true);
    await svc.setRelay(channel: 2, on: false);
    expect(pairCalls, 1);
    expect(relayCalls, 3); // ครั้งแรกถูกปฏิเสธ + ส่งซ้ำ + ครั้งที่สอง
    expect(svc.boxKey, 'abc');
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getString('sf_box_key_sf-1'), 'abc');
  });

  test('stored key is reused after getDevice (no pairing needed)', () async {
    SharedPreferences.setMockInitialValues(<String, Object>{'sf_box_key_sf-1': 'abc'});
    var pairCalls = 0;
    final client = MockClient((req) async {
      if (req.url.path == '/api/device') {
        return _json(200, {'ok': true, 'deviceId': 'sf-1'});
      }
      if (req.url.path == '/api/v3/pair') pairCalls++;
      return req.headers['X-SF-Key'] == 'abc'
          ? _json(200, {'ok': true})
          : _json(401, {'error': 'unauthorized'});
    });
    final svc = Esp32HttpService(client: client);
    await svc.getDevice();
    await svc.setRelay(channel: 0, on: true);
    expect(pairCalls, 0);
  });

  test('BOOT not pressed -> clear Thai message with pair_required', () async {
    final client = MockClient((req) async {
      if (req.url.path == '/api/device') {
        return _json(200, {'ok': true, 'deviceId': 'sf-1'});
      }
      if (req.url.path == '/api/v3/pair') {
        return _json(403, {'error': 'pair_required', 'message': 'Press BOOT'});
      }
      return _json(401, {'error': 'unauthorized'});
    });
    final svc = Esp32HttpService(client: client);
    await svc.getDevice();
    expect(
      () => svc.setRelay(channel: 0, on: true),
      throwsA(
        isA<Esp32HttpException>()
            .having((e) => e.errorCode, 'errorCode', 'pair_required')
            .having((e) => e.message, 'message', contains('BOOT')),
      ),
    );
  });
}
