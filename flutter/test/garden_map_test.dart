import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:smart_farm/devices_v2/channel_rows.dart';
import 'package:smart_farm/garden/garden_map.dart';
import 'package:smart_farm/garden/garden_model.dart';
import 'package:smart_farm/models/output_device.dart';

GardenZone _zone(int ch, {bool on = false, OutputDeviceType type = OutputDeviceType.valve}) {
  final d = OutputDevice(
    id: 'd$ch',
    name: 'โซน $ch',
    type: type,
    channel: ch,
    isOn: on,
    enabled: true,
    mode: OutputControlMode.manual,
  );
  final row = ChannelRow(channel: ch, name: d.name, mode: WorkMode.manual, modeLabel: '', status: '', on: on, device: d);
  return gardenZonesFromRows(<ChannelRow>[row], thai: true).first;
}

Widget _host(List<GardenZone> zones, ValueChanged<GardenZone> onTap) => MaterialApp(
      home: Scaffold(
        body: Center(
          child: SizedBox(width: 360, child: GardenMap(zones: zones, onTapZone: onTap)),
        ),
      ),
    );

void main() {
  testWidgets('กดที่โซนแล้วเรียกกลับด้วยโซนที่ถูกต้อง', (tester) async {
    final zones = <GardenZone>[_zone(1), _zone(2), _zone(3), _zone(4), _zone(5), _zone(6)];
    GardenZone? tapped;
    await tester.pumpWidget(_host(zones, (z) => tapped = z));
    final origin = tester.getTopLeft(find.byType(GardenMap));
    final g = GardenGeometry(tester.getSize(find.byType(GardenMap)), zones.length);
    await tester.tapAt(origin + g.zoneRect(3).center);
    expect(tapped?.channel, 4);
    await tester.tapAt(origin + g.valveRect(0).center);
    expect(tapped?.channel, 1);
  });

  testWidgets('โซนที่เปิดอยู่แอนิเมชันเดินได้โดยไม่พัง และหยุดเมื่อปิด', (tester) async {
    await tester.pumpWidget(_host(<GardenZone>[
      _zone(1, on: true),
      _zone(2, on: true, type: OutputDeviceType.fogger),
      _zone(3, on: true, type: OutputDeviceType.fan),
      _zone(4, on: true, type: OutputDeviceType.light),
    ], (_) {}));
    for (var i = 0; i < 5; i++) {
      await tester.pump(const Duration(milliseconds: 300));
    }
    expect(tester.takeException(), isNull);

    await tester.pumpWidget(_host(<GardenZone>[
      _zone(1),
      _zone(2, type: OutputDeviceType.fogger),
      _zone(3, type: OutputDeviceType.fan),
      _zone(4, type: OutputDeviceType.light),
    ], (_) {}));
    await tester.pump(const Duration(seconds: 3));
    // ปิดหมดแล้ว แอนิเมชันต้องหยุดเอง จึงต้อง settle ได้
    await tester.pumpAndSettle(const Duration(milliseconds: 100), EnginePhase.sendSemanticsUpdate, const Duration(seconds: 5));
    expect(tester.takeException(), isNull);
  });
}
