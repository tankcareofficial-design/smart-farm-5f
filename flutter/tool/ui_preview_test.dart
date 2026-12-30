// ignore_for_file: invalid_use_of_visible_for_testing_member
// ถ่ายภาพหน้าจอจริงของแอปด้วยข้อมูลตัวอย่าง (ใช้ตรวจหน้าตา ไม่ใช่เทสต์ผ่าน/ไม่ผ่าน)
// รันบน CI: flutter test --update-goldens tool/ui_preview_test.dart  -> tool/preview/*.png
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:smart_farm/ai/ai_store.dart';
import 'package:smart_farm/alerts/alert_rules.dart';
import 'package:smart_farm/alerts/alert_storage.dart';
import 'package:smart_farm/alerts/phone_notifier.dart';
import 'package:smart_farm/controllers/smart_farm_controller.dart';
import 'package:smart_farm/core/localization/app_localizations.dart';
import 'package:smart_farm/core/theme/sf_theme.dart';
import 'package:smart_farm/core/ui/farm_kit.dart';
import 'package:smart_farm/devices_v2/devices_tab.dart';
import 'package:smart_farm/graphs/graphs_screen.dart';
import 'package:smart_farm/pages/box_wifi_lock_page.dart';
import 'package:smart_farm/pages/sensor_lab_page.dart';
import 'package:smart_farm/screens/dashboard_screen.dart';
import 'package:smart_farm/screens/home_screen.dart';
import 'package:smart_farm/screens/notification_settings_page.dart';
import 'package:smart_farm/screens/settings_screen.dart';
import 'package:smart_farm/screens/update_screen.dart';
import 'package:smart_farm/services/auth_scope.dart';
import 'package:smart_farm/services/cloud_farm_service.dart';
import 'package:smart_farm/services/esp32_http_service.dart';
import 'package:smart_farm/services/update_service.dart';
import 'package:smart_farm/stores/device_store.dart';
import 'package:smart_farm/stores/sensor_store.dart';
import 'package:smart_farm/stores/settings_store.dart';

import '../test/fakes/cloud_fakes.dart';

Map<String, Object?> _rule(int ch, String name, String type, String mode, {Map<String, Object?>? schedule, List<Object?> conditions = const <Object?>[]}) => <String, Object?>{
      'id': 'device-d$ch',
      'deviceId': 'd$ch',
      'name': name,
      'deviceType': type,
      'controlMode': mode,
      'enabled': true,
      'trigger': <String, Object?>{
        'schedule': <String, Object?>{
          'enabled': false,
          'hour': 6,
          'minute': 0,
          'endHour': 6,
          'endMinute': 15,
          'mode': 'always',
          'daysOfWeek': <int>[1, 2, 3, 4, 5, 6, 7],
          ...?schedule,
        },
      },
      'conditions': conditions,
      'actions': <Object?>[
        <String, Object?>{'type': 'relay_pulse', 'relayChannel': ch - 1, 'durationSeconds': 900},
      ],
      'safety': <String, Object?>{'maxRuntimeSeconds': 1800, 'cooldownSeconds': 60},
    };

Map<String, Object?> _runtime(int ch, String state, String why) => <String, Object?>{
      'deviceId': 'd$ch',
      'ruleId': 'device-d$ch',
      'relayChannel': ch - 1,
      'requestedState': 'off',
      'actualRelayState': 'off',
      'runtimeState': state,
      'waitingReason': why,
      'remainingSeconds': 0,
    };

http.Client _box() => MockClient((req) async {
      Object body;
      switch (req.url.path) {
        case '/api/device':
          body = <String, Object?>{'ok': true, 'deviceId': 'sf-64B9509FC114', 'firmwareVersion': '0.9.0-5f-r8.18-cloud-19', 'relayCount': 8, 'hardwareProfile': 'smart_farm_8ch_v1'};
        case '/api/state':
          body = <String, Object?>{
            'ok': true,
            'deviceId': 'sf-64B9509FC114',
            'firmwareVersion': '0.9.0-5f-r8.18-cloud-19',
            'rssi': -58,
            'metrics': <String, Object?>{'soilMoisture': 46.0, 'temperature': 33.4, 'humidity': 61.0, 'waterLevel': 72.0, 'lux': 18400, 'busVolts': 12.31},
            'relays': <Object?>[
              for (var i = 0; i < 8; i++) <String, Object?>{'channel': i, 'name': 'Relay ${i + 1}', 'on': i == 0 || i == 2},
            ],
            'manualOverrides': <Object?>[
              <String, Object?>{'channel': 0, 'active': true, 'forcedOn': true, 'remainingSeconds': 840},
            ],
          };
        case '/api/v3/sensors':
          body = <String, Object?>{
            'ok': true,
            'soil': <String, Object?>{'present': true, 'probe': 'open', 'raw': 4095, 'pct': null, 'dry': 3000, 'wet': 1200, 'drySet': false, 'wetSet': false, 'calibrated': false},
            'water': <String, Object?>{'ok': true, 'cm': 31.4, 'pct': null, 'emptyCm': 100, 'fullCm': 25, 'emptySet': true, 'fullSet': false, 'calibrated': false, 'guard': true, 'pumpCut': false},
            'light': <String, Object?>{'ok': true, 'lux': 18400},
            'power': <String, Object?>{'ok': false, 'volts': null},
          };
        case '/api/v3/ap':
          body = <String, Object?>{'ok': true, 'ssid': 'SmartFarm-09FC11', 'locked': true, 'password': 'k7m2pq9xwd'};
        case '/api/v3/clock':
          body = <String, Object?>{'clock': <String, Object?>{'available': true, 'valid': true, 'source': 'ds3231', 'quality': 'rtc', 'dateTimeLocal': '2026-12-26T09:41:00'}};
        case '/api/v3/snapshot':
          body = <String, Object?>{
            'ok': true,
            'schemaVersion': 3,
            'revision': 7,
            'rules': <Object?>[
              _rule(1, 'ปั๊มน้ำหลังบ้าน', 'pump', 'manual'),
              _rule(2, 'รดน้ำผักบุ้ง', 'valve', 'automatic', conditions: <Object?>[
                <String, Object?>{'type': 'sensor', 'sensorId': 's', 'metric': 'soil_moisture', 'operator': '<', 'value': 40, 'valueHigh': 55},
              ]),
              _rule(3, 'พัดลมโรงเรือน', 'fan', 'automatic', conditions: <Object?>[
                <String, Object?>{'type': 'sensor', 'sensorId': 't', 'metric': 'temperature', 'operator': '>', 'value': 32, 'valueHigh': 30},
              ]),
              _rule(4, 'ไฟแปลงเพาะ', 'light', 'schedule', schedule: <String, Object?>{'enabled': true, 'mode': 'window', 'hour': 18, 'minute': 0, 'endHour': 21, 'endMinute': 0}),
            ],
            'runtime': <Object?>[
              _runtime(2, 'waiting', 'soil_moisture=46.0 not < 40.0'),
              _runtime(3, 'running', ''),
              _runtime(4, 'waiting', 'outside_time_condition'),
            ],
            'health': <String, Object?>{'score': 100, 'ready': true, 'status': 'healthy'},
          };
        case '/api/v3/ai':
          body = <String, Object?>{'ok': true, 'plots': <Object?>[], 'mist': <String, Object?>{'enabled': false}};
        case '/api/v3/events':
          body = <String, Object?>{'ok': true, 'channels': <Object?>[], 'events': <Object?>[]};
        case '/api/v3/ota/status':
          body = <String, Object?>{'ota': <String, Object?>{'state': 'checked', 'currentBuild': 16, 'latestBuild': 17, 'updateAvailable': true}};
        default:
          body = <String, Object?>{'ok': true};
      }
      return http.Response.bytes(utf8.encode(jsonEncode(body)), 200, headers: const <String, String>{'content-type': 'application/json'});
    });

class _Storage extends AlertStorage {
  @override
  Future<AlertPrefs> loadPrefs() async => const AlertPrefs();
  @override
  Future<void> savePrefs(AlertPrefs prefs) async {}
}

class _Notifier implements PhoneNotifier {
  @override
  Future<bool> allowed() async => true;
  @override
  Future<bool> requestPermission() async => true;
  @override
  Future<void> show(FarmAlert alert) async {}
}

/// true = จอแคบ 340 dp ตัวอักษรใหญ่ 130% (แบบที่ผู้สูงอายุตั้งไว้)
bool _big = false;

Future<void> _loadFonts() async {
  final dir = Platform.environment['THAI_FONT_DIR'] ?? '/usr/share/fonts/opentype/tlwg';
  final roboto = FontLoader('Roboto');
  for (final f in const <String>['Loma.otf', 'Loma-Bold.otf']) {
    final file = File('$dir/$f');
    if (file.existsSync()) roboto.addFont(Future<ByteData>.value(ByteData.sublistView(file.readAsBytesSync())));
  }
  await roboto.load();
  final manifest = jsonDecode(await rootBundle.loadString('FontManifest.json')) as List<dynamic>;
  for (final f in manifest.cast<Map<String, dynamic>>()) {
    final loader = FontLoader(f['family'] as String);
    for (final a in (f['fonts'] as List<dynamic>).cast<Map<String, dynamic>>()) {
      loader.addFont(rootBundle.load(a['asset'] as String));
    }
    await loader.load();
  }
}

void main() {
  setUpAll(_loadFonts);
  setUp(() => SharedPreferences.setMockInitialValues(<String, Object>{'output_devices_v2_live': '[]'}));

  Widget app(Widget home, {bool dark = false, double width = 390, double text = 1, FakeAuth? auth}) => AuthScope(
        auth: auth ?? FakeAuth(signedIn: true),
        child: MaterialApp(
          debugShowCheckedModeBanner: false,
          theme: SFTheme.light,
          darkTheme: SFTheme.dark,
          themeMode: dark ? ThemeMode.dark : ThemeMode.light,
          locale: const Locale('th'),
          supportedLocales: AppLocalizations.supportedLocales,
          localizationsDelegates: const <LocalizationsDelegate<Object>>[
            AppLocalizations.delegate,
            GlobalMaterialLocalizations.delegate,
            GlobalWidgetsLocalizations.delegate,
            GlobalCupertinoLocalizations.delegate,
          ],
          home: MediaQuery(data: MediaQueryData(disableAnimations: true, size: Size(width, 844), textScaler: TextScaler.linear(text)), child: home),
        ),
      );

  Future<void> shot(WidgetTester t, String name, Widget page, {double height = 844, bool dark = false, Future<void> Function()? act}) async {
    t.view.devicePixelRatio = 2;
    final width = _big ? 340.0 : 390.0;
    t.view.physicalSize = Size(width * 2, height * 2);
    addTearDown(t.view.reset);
    await t.pumpWidget(app(page, dark: dark, width: width, text: _big ? 1.3 : 1));
    for (var i = 0; i < 8; i++) {
      await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 30)));
      await t.pump(const Duration(milliseconds: 200));
    }
    if (act != null) {
      await act();
      for (var i = 0; i < 6; i++) {
        await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
        await t.pump(const Duration(milliseconds: 200));
      }
    }
    await expectLater(find.byType(MaterialApp), matchesGoldenFile('preview/$name.png'));
    await t.pumpWidget(const SizedBox());
    await t.pump(const Duration(seconds: 1));
  }

  Future<(SmartFarmController, DeviceStore, AiStore, SensorStore)> connect(WidgetTester t) async {
    late SmartFarmController c;
    late DeviceStore d;
    late AiStore ai;
    final sensors = SensorStore();
    await t.runAsync(() async {
      c = SmartFarmController(
        httpService: Esp32HttpService(client: _box()),
        pollInterval: const Duration(hours: 1),
      );
      d = DeviceStore(controller: c);
      ai = AiStore(c);
      await Future<void>.delayed(const Duration(milliseconds: 50));
      await c.connect();
      await ai.refresh();
      await Future<void>.delayed(const Duration(milliseconds: 100));
    });
    return (c, d, ai, sensors);
  }

  for (final s in <String>['', '_dark', '_big']) {
    final dark = s == '_dark';
    testWidgets('home$s', (t) async {
      _big = s == '_big';
      final (c, d, ai, sensors) = await connect(t);
      await shot(
        t,
        '1_home$s',
        AppBackground(
          child: DashboardScreen(store: d, sensorStore: sensors, controller: c, onNavigate: (_) {}, settingsStore: SettingsStore(), aiStore: ai),
        ),
        height: 2000,
        dark: dark,
      );
      c.dispose();
    });
    testWidgets('devices$s', (t) async {
      _big = s == '_big';
      final (c, d, ai, sensors) = await connect(t);
      final page = AppBackground(child: DevicesTab(store: d, sensorStore: sensors, controller: c, ai: ai));
      await shot(t, '2_devices$s', page, dark: dark);
      await shot(t, '3_device_sheet$s', page, dark: dark, act: () async {
        await t.tap(find.text('ปั๊มน้ำหลังบ้าน'));
        await t.pump();
      });
      c.dispose();
    });
    testWidgets('settings$s', (t) async {
      _big = s == '_big';
      final (c, d, _, sensors) = await connect(t);
      await shot(t, '4_settings$s', AppBackground(child: SettingsScreen(store: SettingsStore(), controller: c, asTab: true, devices: d, sensors: sensors)), height: 1500, dark: dark);
      c.dispose();
    });
    testWidgets('alerts$s', (t) async {
      _big = s == '_big';
      await shot(t, '5_alerts$s', NotificationSettingsPage(store: SettingsStore(), notifier: _Notifier(), storage: _Storage()), height: 1050, dark: dark);
    });
    testWidgets('sensors$s', (t) async {
      _big = s == '_big';
      final (c, _, _, _) = await connect(t);
      await shot(t, '9_sensors$s', SensorLabPage(controller: c), height: 1650, dark: dark, act: () async {
        expect(find.text('โพรบหลุด'), findsOneWidget);
        expect(find.text('บันทึกค่าแห้ง'), findsOneWidget);
        expect(find.text('31 ซม.'), findsOneWidget);
      });
      c.dispose();
    });
    testWidgets('wifi_lock$s', (t) async {
      _big = s == '_big';
      final (c, _, _, _) = await connect(t);
      await shot(t, '10_wifi_lock$s', BoxWifiLockPage(controller: c), dark: dark);
      c.dispose();
    });
    testWidgets('updates$s', (t) async {
      _big = s == '_big';
      await shot(
        t,
        '6_updates$s',
        UpdateScreen(
          controllerBaseUrl: 'http://box',
          box: Esp32HttpService(client: _box()),
          service: UpdateService(
            client: MockClient((_) async => http.Response.bytes(utf8.encode(jsonEncode(<String, Object?>{'version': '0.9.24', 'build': 163, 'url': 'https://x/a.apk', 'notes': 'แจ้งเตือนเข้ามือถือ'})), 200)),
          ),
        ),
        dark: dark,
        act: () async {
          await t.tap(find.byKey(const Key('upd_check')));
          await t.pump(const Duration(milliseconds: 100));
        },
      );
    });
    testWidgets('graphs$s', (t) async {
      _big = s == '_big';
      final (c, d, ai, _) = await connect(t);
      await shot(t, '7_graphs$s', AppBackground(child: GraphsScreen(controller: c, ai: ai, store: d)), height: 1200, dark: dark);
      c.dispose();
    });
    testWidgets('farms$s', (t) async {
      _big = s == '_big';
      final cloud = FakeCloud();
      await shot(t, '8_farms$s', HomeScreen(settingsStore: SettingsStore(), cloud: cloud, clock: () => DateTime(2026, 12, 26, 9, 41)), dark: dark, act: () async {
        cloud.ctrl.add(<CloudDevice>[
          CloudDevice(id: 'sf-1', name: 'สวนหลังบ้าน', lastSeen: DateTime(2026, 12, 26, 9, 41), relayMask: 5, soil: 46, temp: 33.4, hum: 61, water: 72),
          CloudDevice(id: 'sf-2', name: 'โรงเรือนวิทยาลัย', lastSeen: DateTime(2026, 12, 26, 7, 12), soil: 31, temp: 30, hum: 70),
        ]);
        await t.pump();
      });
    });
  }
}
