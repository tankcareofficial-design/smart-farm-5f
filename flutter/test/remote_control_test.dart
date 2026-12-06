import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:smart_farm/screens/remote_control_screen.dart';
import 'package:smart_farm/services/cloud_farm_service.dart';

import 'fakes/cloud_fakes.dart';

final _t0 = DateTime(2026, 12, 6, 10, 0, 0);

CloudDevice _dev({
  int relays = 0,
  bool emergency = false,
  DateTime? seen,
  String ackId = '',
  bool ackOk = false,
  String ackReason = '',
}) => CloudDevice.fromMap(
  'sf-00AA11BB22CC',
  {
    'name': 'บ้าน',
    'relays': relays,
    'emergency': emergency,
    'soil': 40,
    'temp': 31,
    'hum': 70,
    'ack': ackId.isEmpty ? null : {'id': ackId, 'ok': ackOk, 'reason': ackReason},
  },
  lastSeen: seen ?? _t0.subtract(const Duration(seconds: 20)),
);

Future<void> _pump(WidgetTester t, FakeCloud cloud) async {
  t.view.physicalSize = const Size(900, 2400);
  t.view.devicePixelRatio = 1.0;
  addTearDown(t.view.reset);
  await t.pumpWidget(
    MaterialApp(
      builder: (c, w) => MediaQuery(
        data: MediaQuery.of(c).copyWith(disableAnimations: true),
        child: w!,
      ),
      home: RemoteControlScreen(
        cloud: cloud,
        uid: 'u1',
        deviceId: 'sf-00AA11BB22CC',
        clock: () => _t0,
        ackTimeout: const Duration(seconds: 5),
      ),
    ),
  );
  await t.pump();
}

Future<void> _emit(WidgetTester t, FakeCloud cloud, CloudDevice d) async {
  cloud.ctrl.add([d]);
  await t.pump(const Duration(milliseconds: 50));
}

void main() {
  testWidgets('turn on: asks how long, sends command, shows result from the box', (t) async {
    final cloud = FakeCloud();
    await _pump(t, cloud);
    expect(cloud.live, 1); // บอกกล่องว่าเปิดแอปอยู่
    await _emit(t, cloud, _dev());
    expect(find.byKey(const Key('remote_status')), findsOneWidget);
    expect(find.text('ออนไลน์'), findsOneWidget);

    await t.tap(find.byKey(const Key('remote_ch_2')));
    await t.pump(const Duration(milliseconds: 100));
    await t.pump(const Duration(seconds: 1)); // รอแผ่นล่างเลื่อนขึ้นจนเสร็จ
    expect(find.text('เปิดช่อง 3 นานเท่าไร?'), findsOneWidget);
    await t.tap(find.byKey(const Key('remote_minutes_10')));
    await t.pump(const Duration(milliseconds: 100));
    await t.pump(const Duration(seconds: 1));

    expect(cloud.sent.single['ch'], 2);
    expect(cloud.sent.single['on'], true);
    expect(cloud.sent.single['secs'], 600);
    expect(find.text('กำลังส่งคำสั่ง...'), findsOneWidget);

    // กล่องตอบรับ + รีเลย์เปิด
    await _emit(t, cloud, _dev(relays: 4, ackId: 'cmd1', ackOk: true, ackReason: 'ok'));
    await t.pump(const Duration(milliseconds: 300));
    expect(find.text('กล่องทำตามคำสั่งแล้ว'), findsOneWidget);
    expect(find.text('กำลังส่งคำสั่ง...'), findsNothing);
    expect(find.text('เปิดอยู่ แตะเพื่อปิด'), findsOneWidget);
  });

  testWidgets('turn off sends immediately, no question', (t) async {
    final cloud = FakeCloud();
    await _pump(t, cloud);
    await _emit(t, cloud, _dev(relays: 1));
    await t.tap(find.byKey(const Key('remote_ch_0')));
    await t.pump(const Duration(milliseconds: 300));
    expect(cloud.sent.single['on'], false);
    expect(cloud.sent.single['ch'], 0);
  });

  testWidgets('offline box: no command is sent, polite explanation', (t) async {
    final cloud = FakeCloud();
    await _pump(t, cloud);
    await _emit(t, cloud, _dev(seen: _t0.subtract(const Duration(minutes: 30))));
    expect(find.text('ออฟไลน์'), findsOneWidget);
    await t.tap(find.byKey(const Key('remote_ch_1')));
    await t.pump(const Duration(milliseconds: 300));
    expect(cloud.sent, isEmpty);
    expect(find.textContaining('ออฟไลน์อยู่'), findsWidgets);
  });

  testWidgets('emergency stop: turning on is refused with a clear message', (t) async {
    final cloud = FakeCloud();
    await _pump(t, cloud);
    await _emit(t, cloud, _dev(emergency: true));
    await t.tap(find.byKey(const Key('remote_ch_4')));
    await t.pump(const Duration(milliseconds: 300));
    expect(cloud.sent, isEmpty);
    expect(find.textContaining('หยุดฉุกเฉิน'), findsWidgets);
  });

  testWidgets('box refuses: shows the reason', (t) async {
    final cloud = FakeCloud();
    await _pump(t, cloud);
    await _emit(t, cloud, _dev(relays: 1));
    await t.tap(find.byKey(const Key('remote_ch_0')));
    await t.pump(const Duration(milliseconds: 300));
    await _emit(t, cloud, _dev(relays: 1, ackId: 'cmd1', ackOk: false, ackReason: 'expired'));
    await t.pump(const Duration(milliseconds: 300));
    expect(find.textContaining('ช้าเกินไป'), findsOneWidget);
  });
}
