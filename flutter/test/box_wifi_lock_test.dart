import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:smart_farm/controllers/smart_farm_controller.dart';
import 'package:smart_farm/core/localization/app_localizations.dart';
import 'package:smart_farm/pages/box_wifi_lock_page.dart';
import 'package:smart_farm/services/esp32_http_service.dart';

void main() {
  setUp(() => SharedPreferences.setMockInitialValues(<String, Object>{}));

  Future<SmartFarmController> pump(WidgetTester t, http.Response Function(Map<String, dynamic> body) reply) async {
    final c = SmartFarmController(
      httpService: Esp32HttpService(client: MockClient((r) async {
        expect(r.url.path, '/api/v3/ap');
        return reply(jsonDecode(r.body) as Map<String, dynamic>);
      })),
      pollInterval: const Duration(hours: 1),
    );
    await t.pumpWidget(MaterialApp(
      locale: const Locale('th'),
      supportedLocales: AppLocalizations.supportedLocales,
      localizationsDelegates: const <LocalizationsDelegate<Object>>[
        AppLocalizations.delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      home: BoxWifiLockPage(controller: c),
    ));
    for (var i = 0; i < 5; i++) {
      await t.pump(const Duration(milliseconds: 200));
    }
    return c;
  }

  http.Response ok(bool locked) => http.Response(
      jsonEncode(<String, Object?>{'ok': true, 'ssid': 'SmartFarm-09FC11', 'locked': locked, 'password': locked ? 'k7m2pq9xwd' : 'smartfarm123'}), 200);

  testWidgets('locking asks first, then shows the password of this box', (t) async {
    final sent = <Object?>[];
    final c = await pump(t, (b) {
      sent.add(b['lock']);
      return ok(b['lock'] == true);
    });
    expect(find.text('ยังไม่ล็อก'), findsOneWidget);
    await t.tap(find.byKey(const Key('ap_lock')));
    await t.pump(const Duration(milliseconds: 400));
    expect(sent, <Object?>[null]); // ยังไม่ส่งจนกว่าจะยืนยัน
    await t.tap(find.text('ล็อก'));
    for (var i = 0; i < 5; i++) {
      await t.pump(const Duration(milliseconds: 200));
    }
    expect(sent, <Object?>[null, true]);
    expect(find.text('ล็อกอยู่'), findsOneWidget);
    expect(find.text('k7m2pq9xwd'), findsOneWidget);
    c.dispose();
  });

  testWidgets('away from home: says so and shows no switch', (t) async {
    final c = await pump(t, (_) => http.Response(jsonEncode(<String, Object?>{'ok': false, 'error': 'home_only', 'message': 'x (home_only)'}), 409));
    expect(find.textContaining('Wi-Fi เดียวกับกล่อง'), findsOneWidget);
    expect(find.byKey(const Key('ap_lock')), findsNothing);
    c.dispose();
  });
}
