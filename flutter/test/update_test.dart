import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:smart_farm/screens/update_screen.dart';
import 'package:smart_farm/services/update_service.dart';

void main() {
  otaTests();
  test('version comparison', () {
    expect(UpdateService.compareVersion('0.9.0', '0.8.13'), greaterThan(0));
    expect(UpdateService.compareVersion('0.8.13', '0.8.13'), 0);
  });

  UpdateService serving(Map<String, Object?> manifest) => UpdateService(
        client: MockClient((req) async {
          expect(req.url.host, 'ok-42fab.web.app');
          return http.Response(jsonEncode(manifest), 200);
        }),
      );

  test('checkApp: newer build with a link => hasUpdate', () async {
    final svc = serving({'version': '0.9.21', 'build': 160, 'url': 'https://x/a.apk', 'notes': 'n'});
    expect((await svc.checkApp(currentVersion: '0.9.20', currentBuild: 159))?.hasUpdate, isTrue);
    expect((await svc.checkApp(currentVersion: '0.9.21', currentBuild: 160))?.hasUpdate, isFalse);
    expect((await svc.checkApp(currentVersion: '0.9.22', currentBuild: 161))?.hasUpdate, isFalse);
  });

  test('checkApp: refuses links that are not https and broken manifests', () async {
    final insecure = serving({'version': '9.9.9', 'build': 999, 'url': 'http://x/a.apk'});
    expect((await insecure.checkApp(currentVersion: '0.1', currentBuild: 1))?.hasUpdate, isFalse);
    final broken = serving({'version': '<html>'});
    expect(await broken.checkApp(currentVersion: '0.1', currentBuild: 1), isNull);
  });

  test('checkApp: offline => null', () async {
    final svc = UpdateService(
      client: MockClient((_) async => throw Exception('x')),
    );
    expect(await svc.checkApp(currentVersion: '1', currentBuild: 1), isNull);
  });

  test('uploadFirmware sends key header and validates image', () async {
    final dir = Directory.systemTemp.createTempSync();
    final good = File('${dir.path}/ok.bin')
      ..writeAsBytesSync([0xE9, ...List.filled(200 * 1024, 1)]);
    final bad = File('${dir.path}/bad.bin')
      ..writeAsBytesSync(List.filled(200 * 1024, 7));
    String? key;
    final svc = UpdateService(
      client: MockClient.streaming((req, body) async {
        key = req.headers['X-SF-Key'];
        await body.drain<void>();
        return http.StreamedResponse(
          Stream.value(utf8.encode('{"ok":true}')),
          200,
        );
      }),
    );
    expect(
      await svc.uploadFirmware(baseUrl: 'http://192.168.4.1', file: bad, key: 'k1'),
      isNotNull,
    );
    expect(
      await svc.uploadFirmware(baseUrl: 'http://192.168.4.1/', file: good, key: 'k1'),
      isNull,
    );
    expect(key, 'k1');
  });

  testWidgets('update screen: check shows result', (t) async {
    final svc = UpdateService(
      client: MockClient(
        (_) async => http.Response(
          jsonEncode({'version': '0.0.1', 'build': 1}),
          200,
        ),
      ),
    );
    await t.pumpWidget(
      MaterialApp(
        home: UpdateScreen(
          controllerBaseUrl: 'http://192.168.4.1',
          service: svc,
        ),
      ),
    );
    await t.tap(find.byKey(const Key('upd_check')));
    await t.pumpAndSettle();
    expect(find.byKey(const Key('upd_result')), findsOneWidget);
    expect(find.byKey(const Key('upd_download')), findsNothing);
  });
}

void otaTests() {
  test(
    'otaStatus parses controller response and start calls map errors',
    () async {
      final calls = <String>[];
      final svc = UpdateService(
        client: MockClient((req) async {
          calls.add(
            '${req.method} ${req.url.path} ${req.headers['X-SF-Key'] ?? ''}',
          );
          if (req.url.path.endsWith('/status')) {
            return http.Response(
              jsonEncode({
                'ok': true,
                'ota': {
                  'state': 'checked',
                  'currentBuild': 1,
                  'latestBuild': 2,
                  'updateAvailable': true,
                },
              }),
              200,
            );
          }
          if (req.url.path.endsWith('/install')) {
            return req.headers['X-SF-Key'] == 'k1'
                ? http.Response('{"ok":true}', 202)
                : http.Response('{"error":"unauthorized"}', 401);
          }
          return http.Response('{"ok":true}', 202);
        }),
      );
      final st = await svc.otaStatus('http://192.168.4.1/');
      expect(st?['updateAvailable'], isTrue);
      expect(await svc.otaStartCheck('http://192.168.4.1'), isNull);
      expect(await svc.otaStartInstall('http://192.168.4.1', key: 'k1'), isNull);
      expect(
        await svc.otaStartInstall('http://192.168.4.1', key: 'bad'),
        'unauthorized',
      );
      expect(
        calls.any((c) => c.contains('/api/v3/ota/install k1')),
        isTrue,
      );
    },
  );

  testWidgets('firmware card: check then offers install', (t) async {
    final svc = UpdateService(
      client: MockClient((req) async {
        if (req.url.path.endsWith('/status')) {
          return http.Response(
            jsonEncode({
              'ota': {
                'state': 'checked',
                'currentBuild': 1,
                'latestBuild': 2,
                'updateAvailable': true,
              },
            }),
            200,
          );
        }
        return http.Response('{"ok":true}', 202);
      }),
    );
    await t.pumpWidget(
      MaterialApp(
        home: UpdateScreen(
          controllerBaseUrl: 'http://192.168.4.1',
          service: svc,
        ),
      ),
    );
    await t.ensureVisible(find.byKey(const Key('fw_check')));
    await t.tap(find.byKey(const Key('fw_check')));
    await t.pump(const Duration(seconds: 2));
    await t.pump();
    expect(find.byKey(const Key('fw_install')), findsOneWidget);
    expect(find.byKey(const Key('fw_versions')), findsOneWidget);
  });
}
