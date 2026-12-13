/// ผังสวน: แปลงข้อมูลช่อง 1–8 เป็นโซนที่วาดบนผัง (ฟังก์ชันล้วน ทดสอบได้)
library;

import 'dart:ui' show Offset, Rect, Size;

import '../devices_v2/channel_rows.dart';
import '../models/output_device.dart';

enum GardenKind { water, mist, fan, light }

class GardenZone {
  const GardenZone({
    required this.channel,
    required this.name,
    required this.kind,
    required this.on,
    required this.tag,
    required this.status,
    required this.row,
    this.soilPct,
    this.remainingSeconds = 0,
  });

  final int channel; // 1–8
  final String name;
  final GardenKind kind;
  final bool on;
  final String tag; // เปิดเอง / ตามเวลา / ตามเงื่อนไข / AI
  final String status; // บรรทัดสถานะสั้น ๆ บนป้าย
  final ChannelRow row;
  final double? soilPct;
  final int remainingSeconds;
}

GardenKind gardenKindOf(ChannelRow r) {
  if (r.mode == WorkMode.aiMist) return GardenKind.mist;
  return switch (r.device?.type) {
    OutputDeviceType.fogger => GardenKind.mist,
    OutputDeviceType.fan => GardenKind.fan,
    OutputDeviceType.light => GardenKind.light,
    _ => GardenKind.water,
  };
}

String gardenModeTag(WorkMode m, {required bool thai}) => switch (m) {
      WorkMode.manual => thai ? 'เปิดเอง' : 'Manual',
      WorkMode.schedule => thai ? 'ตามเวลา' : 'Timer',
      WorkMode.condition => thai ? 'ตามเงื่อนไข' : 'Auto',
      WorkMode.aiWater || WorkMode.aiMist => 'AI',
    };

/// "04:30" จากจำนวนวินาที
String gardenClock(int seconds) {
  final s = seconds < 0 ? 0 : seconds;
  final m = s ~/ 60;
  final r = s % 60;
  return '${m.toString().padLeft(2, '0')}:${r.toString().padLeft(2, '0')}';
}

String gardenStatus(GardenKind kind, bool on, int remaining, {required bool thai}) {
  if (!on) return thai ? 'ปิดอยู่' : 'Off';
  final base = switch (kind) {
    GardenKind.water => thai ? 'กำลังรดน้ำ' : 'Watering',
    GardenKind.mist => thai ? 'กำลังพ่นหมอก' : 'Misting',
    GardenKind.fan => thai ? 'พัดลมเปิด' : 'Fan on',
    GardenKind.light => thai ? 'ไฟเปิด' : 'Light on',
  };
  return remaining > 0 ? '$base · ${gardenClock(remaining)}' : base;
}

List<GardenZone> gardenZonesFromRows(List<ChannelRow> rows, {required bool thai}) {
  final list = <GardenZone>[];
  for (final r in rows) {
    final kind = gardenKindOf(r);
    final remaining = r.on ? (r.device?.remainingSeconds ?? 0) : 0;
    list.add(GardenZone(
      channel: r.channel,
      name: r.name,
      kind: kind,
      on: r.on,
      tag: gardenModeTag(r.mode, thai: thai),
      status: gardenStatus(kind, r.on, remaining, thai: thai),
      row: r,
      soilPct: kind == GardenKind.water ? r.plot?.soilPct : null,
      remainingSeconds: remaining,
    ));
  }
  list.sort((a, b) => a.channel.compareTo(b.channel));
  return list;
}

/// แม่แบบจัดผังอัตโนมัติ: 1–4 โซน = 1 คอลัมน์, 5–8 โซน = 2 คอลัมน์
int gardenCols(int count) => count <= 4 ? 1 : 2;

int gardenRows(int count) {
  if (count <= 0) return 1;
  final c = gardenCols(count);
  return (count + c - 1) ~/ c;
}

/// ตำแหน่งทุกอย่างบนผัง คำนวณจากขนาดผ้าใบ ใช้ร่วมกันทั้งตอนวาดและตอนกด
class GardenGeometry {
  GardenGeometry(this.size, this.count)
      : cols = gardenCols(count),
        rows = gardenRows(count);

  final Size size;
  final int count;
  final int cols;
  final int rows;

  static const double topH = 58; // แถบถังน้ำด้านบน
  static const double bottomPad = 10;
  static const double valveW = 36;
  static const double valveH = 44;
  static const double valveTagH = 20; // ป้ายเปิด/ปิดใต้วาล์ว

  static double heightFor(int count, {double zoneH = 96}) => topH + gardenRows(count) * zoneH + bottomPad;

  double get zoneH => (size.height - topH - bottomPad) / rows;

  double get spineX => cols == 1 ? 30 : size.width / 2;

  Offset get tankCenter => Offset(spineX, 30);

  Rect get tankRect => Rect.fromCenter(center: tankCenter, width: 54, height: 40);

  int _col(int i) => cols == 1 ? 0 : i % 2;
  int _row(int i) => cols == 1 ? i : i ~/ 2;

  double _bandTop(int i) => topH + _row(i) * zoneH;

  /// ด้านบนของแปลง (ไม่รวมแผ่นด้านหน้า)
  Rect zoneRect(int i) {
    final top = _bandTop(i) + 4;
    final bottom = _bandTop(i) + zoneH - 16;
    final w = size.width;
    if (cols == 1) {
      return Rect.fromLTRB(96, top, w - 12, bottom);
    }
    const gap = 8.0;
    final c = _col(i);
    if (c == 0) {
      return Rect.fromLTRB(10, top, spineX - gap - valveW - 8, bottom);
    }
    return Rect.fromLTRB(spineX + gap + valveW + 8, top, w - 10, bottom);
  }

  Rect valveRect(int i) {
    final z = zoneRect(i);
    final cy = (z.top + z.bottom) / 2;
    final double left;
    if (cols == 1) {
      left = 48;
    } else if (_col(i) == 0) {
      left = spineX - 8 - valveW;
    } else {
      left = spineX + 8;
    }
    return Rect.fromLTWH(left, cy - valveH / 2, valveW, valveH);
  }

  /// เส้นท่อจากแกนหลักไปถึงปลายท่อที่แปลง (ใช้วาดท่อและจุดน้ำไหล)
  List<Offset> branchPoints(int i) {
    final v = valveRect(i);
    final z = zoneRect(i);
    final y = v.center.dy;
    if (cols == 1 || _col(i) == 1) {
      return <Offset>[Offset(spineX, y), Offset(v.left, y), Offset(v.right, y), Offset(z.left, y)];
    }
    return <Offset>[Offset(spineX, y), Offset(v.right, y), Offset(v.left, y), Offset(z.right, y)];
  }

  /// คืนดัชนีโซนที่ถูกกด หรือ -1
  int hit(Offset p) {
    for (var i = 0; i < count; i++) {
      final z = zoneRect(i);
      final area = Rect.fromLTRB(
        _col(i) == 1 || cols == 1 ? valveRect(i).left - 4 : z.left - 2,
        z.top - 2,
        _col(i) == 0 && cols == 2 ? valveRect(i).right + 4 : z.right + 2,
        z.bottom + 12,
      );
      if (area.contains(p)) return i;
    }
    return -1;
  }
}
