import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:smart_farm/screens/add_controller_screen.dart';
import 'package:smart_farm/services/auth_service.dart';
import 'package:smart_farm/services/box_wifi.dart';
import 'package:smart_farm/stores/add_controller_flow.dart';

import 'fakes/cloud_fakes.dart';

Widget _still(Widget child) => MaterialApp(
  builder: (c, w) => MediaQuery(
    data: MediaQuery.of(c).copyWith(disableAnimations: true),
    child: w!,
  ),
  home: child,
);

Future<void> _settle(WidgetTester t) async {
  // หน้าที่มีวงหมุน (ไม่สิ้นสุด) ใช้ pump ตามเวลาแทน pumpAndSettle
  for (var i = 0; i < 4; i++) {
    await t.pump(const Duration(milliseconds: 200));
  }
}

void main() {
  group('AddControllerFlow', () {
    test('happy path: account -> box -> wifi -> connect -> claim -> name', () async {
      final cloud = FakeCloud(), box = FakeBox();
      final f = AddControllerFlow(cloud: cloud, box: box);
      expect(f.step, AddStep.prepare);
      await f.prepareAccount();
      expect(f.step, AddStep.joinBox);
      expect(await f.tryFindBox(), isTrue);
      expect(f.step, AddStep.chooseWifi);
      expect(f.deviceId, 'sf-00AA11BB22CC');
      expect(f.networks.first.ssid, 'บ้านสวน');
      f.chooseWifi('บ้านสวน');
      expect(f.step, AddStep.password);
      await f.connect('secret');
      expect(box.sentLogin?.uid, 'box-uid');
      expect(box.joinedSsid, 'บ้านสวน');
      expect(f.stationIp, '192.168.1.20');
      expect(f.step, AddStep.backHome);
      expect(await f.tryClaim('กล่องควบคุมฟาร์ม'), isTrue);
      expect(f.step, AddStep.done);
      expect(cloud.claims['sf-00AA11BB22CC'], 'box-uid');
      await f.rename('แปลงผัก');
      expect(cloud.names['sf-00AA11BB22CC'], 'แปลงผัก');
    });

    test('no internet at start: stays and asks to connect', () async {
      final cloud = FakeCloud()..loginError = const AuthFailure('network');
      final f = AddControllerFlow(cloud: cloud, box: FakeBox());
      await f.prepareAccount();
      expect(f.step, AddStep.account);
      expect(f.error, 'need-internet');
      cloud.loginError = null;
      await f.prepareAccount();
      expect(f.step, AddStep.joinBox);
    });

    test('auto join: phone joins the box Wi-Fi itself and finds the box', () async {
      final box = FakeBox()..autoResult = BoxWifiResult.joined;
      final f = AddControllerFlow(cloud: FakeCloud(), box: box);
      await f.prepareAccount();
      await f.autoJoin();
      expect(box.joinCalls, 1);
      expect(f.joinResult, BoxWifiResult.joined);
      expect(f.step, AddStep.chooseWifi);
    });

    test('auto join refused: stays on the manual instructions', () async {
      final box = FakeBox()
        ..autoResult = BoxWifiResult.cancelled
        ..reachable = false;
      final f = AddControllerFlow(cloud: FakeCloud(), box: box);
      await f.prepareAccount();
      await f.autoJoin();
      expect(f.step, AddStep.joinBox);
      expect(f.joinResult, BoxWifiResult.cancelled);
      expect(f.joiningBox, isFalse);
    });

    test('phone is released from the box Wi-Fi once the box is on home Wi-Fi', () async {
      final box = FakeBox()..autoResult = BoxWifiResult.joined;
      final f = AddControllerFlow(cloud: FakeCloud(), box: box);
      await f.prepareAccount();
      await f.autoJoin();
      f.chooseWifi('บ้านสวน');
      expect(box.leaveCalls, 0);
      await f.connect('secret');
      expect(f.step, AddStep.backHome);
      expect(box.leaveCalls, 1);
    });

    test('box not found yet: keeps waiting quietly', () async {
      final box = FakeBox()..reachable = false;
      final f = AddControllerFlow(cloud: FakeCloud(), box: box);
      await f.prepareAccount();
      expect(await f.tryFindBox(), isFalse);
      expect(f.step, AddStep.joinBox);
      expect(f.findTries, 1);
      expect(f.error, isNull);
    });

    test('wrong wifi password: back to password with message', () async {
      final box = FakeBox()..wifiOk = false;
      final f = AddControllerFlow(cloud: FakeCloud(), box: box);
      await f.prepareAccount();
      await f.tryFindBox();
      f.chooseWifi('บ้านสวน');
      await f.connect('bad');
      expect(f.step, AddStep.password);
      expect(f.error, 'wifi-failed');
    });

    test('old firmware: finishes for home use without claiming', () async {
      final cloud = FakeCloud();
      final box = FakeBox()..supportsCloud = false;
      final f = AddControllerFlow(cloud: cloud, box: box);
      await f.prepareAccount();
      await f.tryFindBox();
      f.chooseWifi('บ้านสวน');
      await f.connect('secret');
      expect(f.step, AddStep.done);
      expect(f.cloudSupported, isFalse);
      expect(cloud.claims, isEmpty);
      await f.rename('x');
      expect(cloud.names, isEmpty);
    });

    test('box owned by another account: explains, keeps step', () async {
      final cloud = FakeCloud()
        ..claimError = const AuthFailure('permission-denied');
      final f = AddControllerFlow(cloud: cloud, box: FakeBox());
      await f.prepareAccount();
      await f.tryFindBox();
      f.chooseWifi('บ้านสวน');
      await f.connect('secret');
      expect(await f.tryClaim('n'), isFalse);
      expect(f.step, AddStep.backHome);
      expect(f.error, 'owned-by-other');
    });
  });

  testWidgets('screen walks through every step and returns the result', (t) async {
    final cloud = FakeCloud(), box = FakeBox();
    final flow = AddControllerFlow(cloud: cloud, box: box);
    AddedController? result;
    await t.pumpWidget(
      _still(
        Builder(
          builder: (c) => Scaffold(
            body: Center(
              child: TextButton(
                onPressed: () async {
                  result = await Navigator.of(c).push<AddedController>(
                    MaterialPageRoute(
                      builder: (_) =>
                          AddControllerScreen(flow: flow, pollEnabled: false),
                    ),
                  );
                },
                child: const Text('open'),
              ),
            ),
          ),
        ),
      ),
    );
    await t.tap(find.text('open'));
    await _settle(t);
    expect(find.text('เสียบปลั๊กกล่องควบคุม'), findsOneWidget);

    await t.tap(find.byKey(const Key('add_start')));
    await _settle(t);
    expect(find.text('เชื่อมโทรศัพท์กับกล่อง'), findsOneWidget);
    // ยังไม่ลองต่ออัตโนมัติ (เทสต์ปิดการโพล) จึงไม่ต้องแสดงวิธีมือ
    expect(find.text('smartfarm123'), findsNothing);

    await flow.tryFindBox();
    await _settle(t);
    expect(find.text('เลือก Wi-Fi บ้าน'), findsOneWidget);

    await t.tap(find.byKey(const Key('add_wifi_บ้านสวน')));
    await _settle(t);
    await t.enterText(find.byType(TextField), 'secret');
    await t.tap(find.byKey(const Key('add_connect')));
    await _settle(t);
    expect(find.text('กลับไปใช้ Wi-Fi บ้าน'), findsOneWidget);

    await flow.tryClaim('กล่องควบคุมฟาร์ม');
    await _settle(t);
    expect(find.text('เพิ่มกล่องเรียบร้อยแล้ว'), findsOneWidget);

    await t.enterText(find.byType(TextField), 'แปลงผักหลังบ้าน');
    await t.tap(find.byKey(const Key('add_finish')));
    await _settle(t);
    expect(result?.deviceId, 'sf-00AA11BB22CC');
    expect(result?.name, 'แปลงผักหลังบ้าน');
    expect(result?.stationIp, '192.168.1.20');
    expect(cloud.names['sf-00AA11BB22CC'], 'แปลงผักหลังบ้าน');
  });

  testWidgets('no internet shows a polite message and retry', (t) async {
    final cloud = FakeCloud()..loginError = const AuthFailure('network');
    final flow = AddControllerFlow(cloud: cloud, box: FakeBox());
    await t.pumpWidget(
      _still(AddControllerScreen(flow: flow, pollEnabled: false)),
    );
    await t.tap(find.byKey(const Key('add_start')));
    await _settle(t);
    expect(find.byKey(const Key('add_error')), findsOneWidget);
    expect(find.textContaining('ยังไม่มีอินเทอร์เน็ต'), findsOneWidget);
    expect(find.byKey(const Key('add_retry_account')), findsOneWidget);
  });
}
