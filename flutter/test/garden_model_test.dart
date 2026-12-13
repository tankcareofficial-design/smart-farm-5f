import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:smart_farm/devices_v2/channel_rows.dart';
import 'package:smart_farm/garden/garden_model.dart';
import 'package:smart_farm/models/output_device.dart';

OutputDevice _dev(int ch, OutputDeviceType type, {int remaining = 0, bool on = false}) => OutputDevice(
      id: 'd$ch',
      name: 'อุปกรณ์ $ch',
      type: type,
      channel: ch,
      isOn: on,
      enabled: true,
      mode: OutputControlMode.manual,
      remainingSeconds: remaining,
    );

ChannelRow _row(OutputDevice d, {bool on = false, WorkMode mode = WorkMode.manual}) => ChannelRow(
      channel: d.channel,
      name: d.name,
      mode: mode,
      modeLabel: '',
      status: '',
      on: on,
      device: d,
    );

void main() {
  test('แม่แบบ: 1–4 โซนใช้ 1 คอลัมน์, 5–8 โซนใช้ 2 คอลัมน์', () {
    expect(<int>[for (var n = 1; n <= 8; n++) gardenCols(n)], <int>[1, 1, 1, 1, 2, 2, 2, 2]);
    expect(<int>[for (var n = 1; n <= 8; n++) gardenRows(n)], <int>[1, 2, 3, 4, 3, 3, 4, 4]);
    expect(gardenRows(0), 1);
  });

  test('ทุกโซนอยู่ในผ้าใบ ไม่ซ้อนกัน และกดโดนโซนที่ถูกต้อง', () {
    for (var n = 1; n <= 8; n++) {
      final size = Size(360, GardenGeometry.heightFor(n));
      final g = GardenGeometry(size, n);
      final canvas = Offset.zero & size;
      for (var i = 0; i < n; i++) {
        final z = g.zoneRect(i);
        final v = g.valveRect(i);
        expect(canvas.contains(z.topLeft) && canvas.contains(z.bottomRight), isTrue, reason: 'n=$n zone $i');
        expect(canvas.contains(v.topLeft) && canvas.contains(v.bottomRight), isTrue, reason: 'n=$n valve $i');
        expect(z.width, greaterThan(100), reason: 'n=$n zone $i กว้างพอวางป้ายชื่อ');
        expect(z.overlaps(v), isFalse, reason: 'n=$n zone/valve $i');
        expect(g.hit(z.center), i, reason: 'n=$n zone $i');
        expect(g.hit(v.center), i, reason: 'n=$n valve $i');
        for (var j = i + 1; j < n; j++) {
          expect(z.overlaps(g.zoneRect(j)), isFalse, reason: 'n=$n zone $i/$j');
          expect(v.overlaps(g.valveRect(j)), isFalse, reason: 'n=$n valve $i/$j');
        }
        expect(g.branchPoints(i).first.dx, g.spineX);
      }
      expect(g.hit(const Offset(1, 1)), -1);
    }
  });

  test('ชนิดโซนตามประเภทอุปกรณ์และโหมด AI', () {
    expect(gardenKindOf(_row(_dev(1, OutputDeviceType.valve))), GardenKind.water);
    expect(gardenKindOf(_row(_dev(1, OutputDeviceType.pump))), GardenKind.water);
    expect(gardenKindOf(_row(_dev(1, OutputDeviceType.fogger))), GardenKind.mist);
    expect(gardenKindOf(_row(_dev(1, OutputDeviceType.fan))), GardenKind.fan);
    expect(gardenKindOf(_row(_dev(1, OutputDeviceType.light))), GardenKind.light);
    expect(gardenKindOf(_row(_dev(1, OutputDeviceType.valve), mode: WorkMode.aiMist)), GardenKind.mist);
  });

  test('ข้อความสถานะและนาฬิกานับถอยหลัง', () {
    expect(gardenClock(270), '04:30');
    expect(gardenClock(-5), '00:00');
    expect(gardenStatus(GardenKind.water, false, 100, thai: true), 'ปิดอยู่');
    expect(gardenStatus(GardenKind.water, true, 0, thai: true), 'กำลังรดน้ำ');
    expect(gardenStatus(GardenKind.water, true, 65, thai: true), 'กำลังรดน้ำ · 01:05');
    expect(gardenStatus(GardenKind.mist, true, 0, thai: false), 'Misting');
  });

  test('แปลงแถวเป็นโซนเรียงตามช่อง เวลาที่เหลือแสดงเฉพาะตอนเปิด', () {
    final rows = <ChannelRow>[
      _row(_dev(3, OutputDeviceType.valve, remaining: 90), on: true),
      _row(_dev(1, OutputDeviceType.fan, remaining: 50), on: false),
      _row(_dev(2, OutputDeviceType.light), mode: WorkMode.schedule),
    ];
    final zones = gardenZonesFromRows(rows, thai: true);
    expect(zones.map((z) => z.channel), <int>[1, 2, 3]);
    expect(zones[0].remainingSeconds, 0);
    expect(zones[2].remainingSeconds, 90);
    expect(zones[2].status, 'กำลังรดน้ำ · 01:30');
    expect(zones[1].tag, 'ตามเวลา');
  });
}
