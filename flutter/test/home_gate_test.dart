import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:smart_farm/screens/auth_gate.dart';
import 'package:smart_farm/screens/home_screen.dart';
import 'package:smart_farm/services/auth_scope.dart';
import 'package:smart_farm/services/auth_service.dart';
import 'package:smart_farm/services/cloud_farm_service.dart';
import 'package:smart_farm/stores/settings_store.dart';

import 'fakes/cloud_fakes.dart';

final _now = DateTime(2026, 12, 6, 12);

Widget _app(AuthService auth, Widget home) => AuthScope(
  auth: auth,
  child: MaterialApp(
    builder: (c, w) => MediaQuery(
      data: MediaQuery.of(c).copyWith(disableAnimations: true),
      child: w!,
    ),
    home: home,
  ),
);

void main() {
  group('AuthGate (sign-in required)', () {
    testWidgets('signed out shows the welcome page, not the farm', (t) async {
      await t.pumpWidget(
        _app(
          FakeAuth(),
          AuthGate(settingsStore: SettingsStore(), home: const Text('HOME')),
        ),
      );
      await t.pumpAndSettle();
      expect(find.byKey(const Key('welcome_submit')), findsOneWidget);
      expect(find.text('HOME'), findsNothing);
    });

    testWidgets('wrong password explains politely; right one opens home', (t) async {
      final auth = FakeAuth();
      await t.pumpWidget(
        _app(auth, AuthGate(settingsStore: SettingsStore(), home: const Text('HOME'))),
      );
      await t.pumpAndSettle();
      await t.enterText(find.byKey(const Key('welcome_email')), 'a@b.com');
      await t.enterText(find.byKey(const Key('welcome_pass')), 'nope');
      await t.tap(find.byKey(const Key('welcome_submit')));
      await t.pumpAndSettle();
      expect(find.byKey(const Key('welcome_error')), findsOneWidget);
      expect(find.text('HOME'), findsNothing);

      await t.enterText(find.byKey(const Key('welcome_pass')), 'good-pass');
      await t.tap(find.byKey(const Key('welcome_submit')));
      await t.pumpAndSettle();
      expect(find.text('HOME'), findsOneWidget);

      await auth.signOut();
      await t.pumpAndSettle();
      expect(find.byKey(const Key('welcome_submit')), findsOneWidget);
    });

    testWidgets('sign-up mode asks for a name', (t) async {
      await t.pumpWidget(
        _app(FakeAuth(), AuthGate(settingsStore: SettingsStore(), home: const Text('HOME'))),
      );
      await t.pumpAndSettle();
      expect(find.byKey(const Key('welcome_name')), findsNothing);
      await t.tap(find.byKey(const Key('welcome_mode_signup')));
      await t.pumpAndSettle();
      expect(find.byKey(const Key('welcome_name')), findsOneWidget);
    });
  });

  group('Google and phone sign-in', () {
    // จอสูงพอให้เห็นทุกปุ่มโดยไม่ต้องเลื่อน
    void tallScreen(WidgetTester t) {
      t.view.physicalSize = const Size(1200, 2600);
      t.view.devicePixelRatio = 1.0;
      addTearDown(t.view.reset);
    }

    testWidgets('buttons hidden when the build does not support them', (t) async {
      tallScreen(t);
      await t.pumpWidget(
        _app(FakeAuth(), AuthGate(settingsStore: SettingsStore(), home: const Text('HOME'))),
      );
      await t.pumpAndSettle();
      expect(find.byKey(const Key('welcome_google')), findsNothing);
      expect(find.byKey(const Key('welcome_phone')), findsNothing);
    });

    testWidgets('Google opens home', (t) async {
      tallScreen(t);
      await t.pumpWidget(
        _app(
          FakeAuth(google: true, phone: true),
          AuthGate(settingsStore: SettingsStore(), home: const Text('HOME')),
        ),
      );
      await t.pumpAndSettle();
      await t.tap(find.byKey(const Key('welcome_google')));
      await t.pumpAndSettle();
      expect(find.text('HOME'), findsOneWidget);
    });

    testWidgets('phone: number -> code -> home; wrong code explained', (t) async {
      tallScreen(t);
      final auth = FakeAuth(phone: true);
      await t.pumpWidget(
        _app(auth, AuthGate(settingsStore: SettingsStore(), home: const Text('HOME'))),
      );
      await t.pumpAndSettle();
      await t.tap(find.byKey(const Key('welcome_phone')));
      await t.pumpAndSettle();

      await t.enterText(find.byKey(const Key('phone_number')), '12345');
      await t.tap(find.byKey(const Key('phone_submit')));
      await t.pumpAndSettle();
      expect(find.byKey(const Key('phone_error')), findsOneWidget);
      expect(auth.codeSentTo, isNull);

      await t.enterText(find.byKey(const Key('phone_number')), '081-234-5678');
      await t.tap(find.byKey(const Key('phone_submit')));
      await t.pumpAndSettle();
      expect(auth.codeSentTo, '+66812345678');
      expect(find.byKey(const Key('phone_code')), findsOneWidget);

      await t.enterText(find.byKey(const Key('phone_code')), '000000');
      await t.tap(find.byKey(const Key('phone_submit')));
      await t.pumpAndSettle();
      expect(find.textContaining('รหัสยืนยันไม่ถูกต้อง'), findsOneWidget);

      await t.enterText(find.byKey(const Key('phone_code')), '123456');
      await t.tap(find.byKey(const Key('phone_submit')));
      await t.pumpAndSettle();
      expect(find.text('HOME'), findsOneWidget);
      expect(auth.user?.label, '+66812345678');
    });
  });

  test('normalizeThaiPhone', () {
    expect(normalizeThaiPhone('081-234-5678'), '+66812345678');
    expect(normalizeThaiPhone('0812345678'), '+66812345678');
    expect(normalizeThaiPhone('+66 81 234 5678'), '+66812345678');
    expect(normalizeThaiPhone('66812345678'), '+66812345678');
    expect(normalizeThaiPhone('02 123 4567'), '+6621234567');
    expect(normalizeThaiPhone('12345'), '');
    expect(normalizeThaiPhone('+1 650 555 1234'), '');
    expect(normalizeThaiPhone('0012345678'), '');
  });

  group('HomeScreen', () {
    late FakeCloud cloud;
    CloudDevice? opened;
    var addOpened = 0;

    Widget home() => _app(
      FakeAuth(signedIn: true),
      HomeScreen(
        settingsStore: SettingsStore(),
        cloud: cloud,
        clock: () => _now,
        openAdd: (_) async {
          addOpened++;
          return null;
        },
        openController: (_, d) => opened = d,
      ),
    );

    setUp(() {
      cloud = FakeCloud();
      opened = null;
      addOpened = 0;
    });

    testWidgets('empty: friendly invitation and big add button', (t) async {
      await t.pumpWidget(home());
      cloud.ctrl.add(const []);
      await t.pump();
      expect(find.byKey(const Key('home_empty')), findsOneWidget);
      expect(find.textContaining('สวัสดี คุณสมชาย'), findsOneWidget);
      await t.tap(find.byKey(const Key('home_add')));
      await t.pump();
      expect(addOpened, 1);
    });

    testWidgets('card shows online status, outputs and sensors; tap opens', (t) async {
      await t.pumpWidget(home());
      cloud.ctrl.add([
        CloudDevice(
          id: 'sf-00AA11BB22CC',
          name: 'แปลงผัก',
          lastSeen: _now.subtract(const Duration(seconds: 20)),
          relayMask: 5,
          soil: 41.2,
          temp: 29.6,
          ip: '192.168.1.20',
        ),
      ]);
      await t.pump();
      await t.pump(const Duration(milliseconds: 600));
      expect(find.text('แปลงผัก'), findsOneWidget);
      expect(find.text('ออนไลน์'), findsOneWidget);
      expect(find.text('เปิดอยู่ 2 อุปกรณ์'), findsOneWidget);
      expect(find.text('41%'), findsOneWidget);
      expect(find.text('30°'), findsOneWidget);
      await t.tap(find.text('แปลงผัก'));
      await t.pump();
      expect(opened?.id, 'sf-00AA11BB22CC');
    });

    testWidgets('offline card says when it was last seen; emergency shown', (t) async {
      await t.pumpWidget(home());
      cloud.ctrl.add([
        CloudDevice(
          id: 'sf-00AA11BB22CC',
          name: 'A',
          lastSeen: _now.subtract(const Duration(minutes: 10)),
          emergency: true,
        ),
      ]);
      await t.pump();
      await t.pump(const Duration(milliseconds: 600));
      expect(find.text('ออฟไลน์ · 10 นาทีที่แล้ว'), findsOneWidget);
      expect(find.byKey(const Key('farm_emergency_sf-00AA11BB22CC')), findsOneWidget);
      expect(find.text('ปิดทุกอุปกรณ์'), findsOneWidget);
    });

    testWidgets('remove asks first, then removes', (t) async {
      await t.pumpWidget(home());
      cloud.ctrl.add([CloudDevice(id: 'sf-00AA11BB22CC', name: 'A', lastSeen: _now)]);
      await t.pump();
      await t.pump(const Duration(milliseconds: 600));
      await t.tap(find.byKey(const Key('farm_menu_sf-00AA11BB22CC')));
      await t.pumpAndSettle();
      await t.tap(find.text('นำออกจากบัญชี'));
      await t.pumpAndSettle();
      expect(cloud.unlinked, isEmpty);
      await t.tap(find.byKey(const Key('home_remove_yes')));
      await t.pumpAndSettle();
      expect(cloud.unlinked, ['sf-00AA11BB22CC']);
    });
  });

  test('CloudDevice reads ip', () {
    final d = CloudDevice.fromMap('sf-1', {'ip': '10.0.0.7'});
    expect(d.ip, '10.0.0.7');
    expect(CloudDevice.fromMap('sf-1', {}).ip, '');
  });
}
