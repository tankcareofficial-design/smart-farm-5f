/// วาดผังสวน 2.5 มิติ: ถังน้ำ ท่อ โซลินอยด์วาล์ว แปลงผัก หัวน้ำหยด หมอก พัดลม ไฟ
/// อ่านสถานะจริงของรีเลย์ ไม่มีข้อมูลจำลอง
library;

import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../core/ui/farm_kit.dart';
import 'garden_model.dart';

/// ค่าที่ขยับต่อเนื่องระหว่างเฟรม (วาล์วค่อย ๆ เปิด/ปิด ใบพัดหมุนต่อเนื่อง)
class GardenScene {
  final Map<int, double> open = <int, double>{};
  final Map<int, double> spin = <int, double>{};

  void snap(List<GardenZone> zones) {
    for (final z in zones) {
      open[z.channel] = z.on ? 1 : 0;
      spin.putIfAbsent(z.channel, () => 0);
    }
  }

  bool get settled => open.values.every((v) => v < 0.01);
}

const Color _pipeBase = Color(0xFFAFC0CC);
const Color _pipeWater = Color(0xFF8CC4F2);
const Color _dropDark = Color(0xFF1E78D2);

class GardenPainter extends CustomPainter {
  GardenPainter({
    required this.zones,
    required this.scene,
    required this.progress,
    required this.night,
    required this.rainSoon,
    this.thai = true,
  }) : super(repaint: progress);

  final List<GardenZone> zones;
  final GardenScene scene;
  final Animation<double> progress;
  final bool night;
  final bool rainSoon;
  final bool thai;

  final Map<String, TextPainter> _text = <String, TextPainter>{};

  double _open(GardenZone z) => (scene.open[z.channel] ?? (z.on ? 1.0 : 0.0)).clamp(0.0, 1.0);

  @override
  void paint(Canvas canvas, Size size) {
    final g = GardenGeometry(size, zones.length);
    final t = progress.value;
    final whole = RRect.fromRectAndRadius(Offset.zero & size, const Radius.circular(20));
    canvas.save();
    canvas.clipRRect(whole);
    _background(canvas, size, t);
    final hasWater = zones.any((z) => z.kind == GardenKind.water || z.kind == GardenKind.mist);
    if (hasWater) {
      _pipes(canvas, g, t);
      _tank(canvas, g, t);
    }
    for (var i = 0; i < zones.length; i++) {
      _zone(canvas, g, i, zones[i], t);
    }
    for (var i = 0; i < zones.length; i++) {
      _control(canvas, g, i, zones[i], t);
    }
    canvas.restore();
  }

  // ───────────────────────── พื้นหลัง ─────────────────────────

  void _background(Canvas canvas, Size size, double t) {
    final grass = Paint()
      ..shader = LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: night
            ? const <Color>[Color(0xFFD3E2DA), Color(0xFFBFD3C8)]
            : const <Color>[Color(0xFFE6F4E1), Color(0xFFCFE8C7)],
      ).createShader(Offset.zero & size);
    canvas.drawRect(Offset.zero & size, grass);
    // แถบหญ้าตัดสลับเฉด ให้พื้นดูมีมิติ ไม่เป็นสีเรียบ
    final stripe = Paint()..color = Colors.white.withValues(alpha: .10);
    for (var y = GardenGeometry.topH; y < size.height; y += 28) {
      canvas.drawRect(Rect.fromLTWH(0, y, size.width, 14), stripe);
    }

    final sky = Rect.fromLTWH(0, 0, size.width, GardenGeometry.topH - 6);
    final skyPaint = Paint()
      ..shader = LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: night
            ? const <Color>[Color(0xFF223457), Color(0xFF3A5278)]
            : const <Color>[Color(0xFFBFE3FA), Color(0xFFE4F4EC)],
      ).createShader(sky);
    canvas.drawRect(sky, skyPaint);

    // ดวงอาทิตย์ / ดวงจันทร์
    final c = Offset(size.width - 30, 28);
    if (night) {
      canvas.drawCircle(c, 11, Paint()..color = const Color(0xFFF4F1D8));
      canvas.drawCircle(c.translate(5, -3), 10, Paint()..color = const Color(0xFF2C4167));
      final star = Paint()..color = Colors.white.withValues(alpha: .75);
      for (final s in const <Offset>[Offset(.55, .22), Offset(.68, .55), Offset(.8, .18), Offset(.9, .6)]) {
        canvas.drawCircle(Offset(size.width * s.dx, (GardenGeometry.topH - 6) * s.dy), 1.2, star);
      }
    } else {
      canvas.drawCircle(c, 17, Paint()..color = kSun.withValues(alpha: .20));
      canvas.drawCircle(c, 11, Paint()..color = kSun);
      final ray = Paint()
        ..color = kSun
        ..strokeWidth = 2
        ..strokeCap = StrokeCap.round;
      for (var i = 0; i < 8; i++) {
        final a = i * math.pi / 4 + t * 2 * math.pi / 4;
        canvas.drawLine(c + Offset(math.cos(a), math.sin(a)) * 15, c + Offset(math.cos(a), math.sin(a)) * 19, ray);
      }
    }

    // เมฆ (เมฆฝนเมื่อพยากรณ์ว่าฝนมีโอกาสสูง)
    final drift = math.sin(t * 2 * math.pi) * 3;
    final cloud = Paint()..color = (rainSoon ? const Color(0xFF9DB0BF) : Colors.white).withValues(alpha: night ? .35 : .9);
    final cx = size.width * .62 + drift;
    canvas.drawOval(Rect.fromCenter(center: Offset(cx, 22), width: 34, height: 14), cloud);
    canvas.drawOval(Rect.fromCenter(center: Offset(cx - 9, 26), width: 24, height: 12), cloud);
    canvas.drawOval(Rect.fromCenter(center: Offset(cx + 10, 27), width: 24, height: 11), cloud);
    if (rainSoon) {
      final drop = Paint()
        ..color = _dropDark.withValues(alpha: .7)
        ..strokeWidth = 1.4
        ..strokeCap = StrokeCap.round;
      for (var j = 0; j < 6; j++) {
        final ph = (t * 3 + j / 6) % 1;
        final x = cx - 14 + j * 5.6;
        final y = 32 + ph * 22;
        canvas.drawLine(Offset(x, y), Offset(x - 1.5, y + 5), drop);
      }
    }
  }

  // ───────────────────────── ถังน้ำและท่อ ─────────────────────────

  void _tank(Canvas canvas, GardenGeometry g, double t) {
    final r = g.tankRect;
    canvas.drawOval(
      Rect.fromCenter(center: Offset(r.center.dx, r.bottom + 2), width: r.width + 6, height: 8),
      Paint()..color = Colors.black.withValues(alpha: .12),
    );
    final body = RRect.fromRectAndRadius(r, const Radius.circular(10));
    canvas.drawRRect(
      body,
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.centerLeft,
          end: Alignment.centerRight,
          colors: <Color>[Color(0xFF5BA9F0), Color(0xFF2E8BE6), Color(0xFF2574C4)],
        ).createShader(r),
    );
    final rib = Paint()
      ..color = Colors.white.withValues(alpha: .25)
      ..strokeWidth = 1.2;
    canvas.drawLine(Offset(r.left + 4, r.center.dy - 5), Offset(r.right - 4, r.center.dy - 5), rib);
    canvas.drawLine(Offset(r.left + 4, r.center.dy + 7), Offset(r.right - 4, r.center.dy + 7), rib);
    // ไอคอนหยดน้ำ
    final d = r.center.translate(0, 1);
    final drop = Path()
      ..moveTo(d.dx, d.dy - 8)
      ..quadraticBezierTo(d.dx + 7, d.dy + 1, d.dx, d.dy + 7)
      ..quadraticBezierTo(d.dx - 7, d.dy + 1, d.dx, d.dy - 8)
      ..close();
    canvas.drawPath(drop, Paint()..color = Colors.white.withValues(alpha: .9));
    canvas.drawRRect(
      RRect.fromRectAndRadius(Rect.fromLTWH(r.left - 2, r.top - 3, r.width + 4, 6), const Radius.circular(3)),
      Paint()..color = const Color(0xFF1F5FA8),
    );
  }

  List<Offset> _fullPath(GardenGeometry g, int i) => <Offset>[Offset(g.spineX, g.tankRect.bottom), ...g.branchPoints(i)];

  void _line(Canvas canvas, List<Offset> pts, double width, Color color) {
    final p = Paint()
      ..color = color
      ..strokeWidth = width
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..style = PaintingStyle.stroke;
    final path = Path()..moveTo(pts.first.dx, pts.first.dy);
    for (final o in pts.skip(1)) {
      path.lineTo(o.dx, o.dy);
    }
    canvas.drawPath(path, p);
  }

  bool _isWater(GardenZone z) => z.kind == GardenKind.water || z.kind == GardenKind.mist;

  void _pipes(Canvas canvas, GardenGeometry g, double t) {
    double? lastY;
    double? activeY;
    for (var i = 0; i < zones.length; i++) {
      if (!_isWater(zones[i])) continue;
      final y = g.branchPoints(i).first.dy;
      lastY = math.max(lastY ?? y, y);
      if (_open(zones[i]) > .05) activeY = math.max(activeY ?? y, y);
    }
    if (lastY == null) return;
    final top = g.tankRect.bottom;
    final spine = <Offset>[Offset(g.spineX, top), Offset(g.spineX, lastY)];
    _line(canvas, spine, 8, _pipeBase);
    _line(canvas, spine, 2, Colors.white.withValues(alpha: .45));
    if (activeY != null) {
      _line(canvas, <Offset>[Offset(g.spineX, top), Offset(g.spineX, activeY)], 6, _pipeWater);
    }
    for (var i = 0; i < zones.length; i++) {
      final z = zones[i];
      if (!_isWater(z)) continue;
      final pts = g.branchPoints(i);
      final open = _open(z);
      _line(canvas, pts, 8, _pipeBase);
      _line(canvas, pts, 2, Colors.white.withValues(alpha: .45));
      if (open > .05) {
        _line(canvas, pts, 6, Color.lerp(_pipeBase, _pipeWater, open)!);
        _flow(canvas, _fullPath(g, i), t, open);
      }
    }
  }

  /// จุดน้ำเคลื่อนตามท่อ (วนครบรอบพอดี ไม่กระตุกตอนวนซ้ำ)
  void _flow(Canvas canvas, List<Offset> pts, double t, double open) {
    final lens = <double>[];
    var total = 0.0;
    for (var k = 1; k < pts.length; k++) {
      final l = (pts[k] - pts[k - 1]).distance;
      lens.add(l);
      total += l;
    }
    if (total < 1) return;
    const spacing = 16.0;
    final dot = Paint()..color = _dropDark.withValues(alpha: .85 * open);
    final shift = t * 240;
    for (var d = shift % spacing; d < total; d += spacing) {
      var rest = d;
      for (var k = 0; k < lens.length; k++) {
        if (rest <= lens[k]) {
          final f = lens[k] == 0 ? 0.0 : rest / lens[k];
          canvas.drawCircle(Offset.lerp(pts[k], pts[k + 1], f)!, 2.2, dot);
          break;
        }
        rest -= lens[k];
      }
    }
  }

  // ───────────────────────── แปลง ─────────────────────────

  TextPainter _tp(String text, double size, Color color, FontWeight weight, double maxW) {
    final key = '$text|$size|${color.toARGB32()}|${weight.value}|${maxW.round()}';
    final hit = _text[key];
    if (hit != null) return hit;
    final tp = TextPainter(
      text: TextSpan(text: text, style: TextStyle(fontSize: size, color: color, fontWeight: weight, height: 1.15)),
      textDirection: TextDirection.ltr,
      maxLines: 1,
      ellipsis: '…',
    )..layout(maxWidth: maxW);
    _text[key] = tp;
    return tp;
  }

  void _zone(Canvas canvas, GardenGeometry g, int i, GardenZone z, double t) {
    final r = g.zoneRect(i);
    final open = _open(z);
    const depth = 11.0;
    final soil = z.kind == GardenKind.water || z.kind == GardenKind.mist;

    final Color top;
    final Color frame;
    if (soil) {
      final known = z.soilPct != null ? (z.soilPct! / 100).clamp(0.0, 1.0) : .3;
      final wet = math.min(1.0, known + open * .3);
      top = Color.lerp(const Color(0xFFD7AE80), const Color(0xFF7A5232), wet)!;
      frame = const Color(0xFF8B5E34);
    } else {
      top = z.kind == GardenKind.light ? const Color(0xFFF1E9CF) : const Color(0xFFE5ECE6);
      frame = const Color(0xFF9AA5A0);
    }

    canvas.drawRRect(
      RRect.fromRectAndRadius(r.translate(0, 5).inflate(1), const Radius.circular(14)),
      Paint()..color = Colors.black.withValues(alpha: .10),
    );
    final front = Rect.fromLTRB(r.left, r.top + 10, r.right, r.bottom + depth);
    canvas.drawRRect(
      RRect.fromRectAndRadius(front, const Radius.circular(12)),
      Paint()..color = Color.lerp(frame, Colors.black, .22)!,
    );
    final face = RRect.fromRectAndRadius(r, const Radius.circular(12));
    canvas.drawRRect(face, Paint()..color = top);
    canvas.drawRRect(
      face,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 3
        ..color = frame,
    );

    final lineY = r.top + 42;
    final areaTop = r.top + 46;
    final areaBottom = r.bottom - 8;
    final areaH = areaBottom - areaTop;

    switch (z.kind) {
      case GardenKind.water:
        _plants(canvas, r, areaTop, areaH, t, open, z.channel);
        _drip(canvas, r, lineY, areaH, t, open);
      case GardenKind.mist:
        _plants(canvas, r, areaTop, areaH, t, open, z.channel);
        _mist(canvas, r, areaBottom, lineY, t, open);
      case GardenKind.fan:
        _fan(canvas, r, areaTop, areaBottom, z, open);
      case GardenKind.light:
        _lamp(canvas, r, areaTop, areaBottom, open);
    }
    _label(canvas, r, z);
  }

  void _plants(Canvas canvas, Rect r, double areaTop, double areaH, double t, double open, int seed) {
    if (areaH < 14) return;
    final rowsN = areaH >= 34 ? 2 : 1;
    final perRow = ((r.width - 20) / 26).floor().clamp(2, 7);
    // ร่องดิน
    final furrow = Paint()
      ..color = Colors.black.withValues(alpha: .10)
      ..strokeWidth = 2
      ..strokeCap = StrokeCap.round;
    for (var rr = 0; rr < rowsN; rr++) {
      final y = areaTop + areaH * (rr + .5) / rowsN + 6;
      canvas.drawLine(Offset(r.left + 8, y), Offset(r.right - 8, y), furrow);
    }
    for (var rr = 0; rr < rowsN; rr++) {
      final y = areaTop + areaH * (rr + .5) / rowsN - 2;
      for (var k = 0; k < perRow; k++) {
        final x = r.left + 10 + (r.width - 20) * (k + .5) / perRow;
        final sway = math.sin(t * 2 * math.pi + k * .9 + rr) * 1.4 * (.4 + open * .6);
        final h = (seed * 7 + k * 5 + rr * 3) % 4; // 0–3 ขนาด/ชนิดต่างกัน
        _plant(canvas, x, y, (.85 + h * .1) * (1 + open * .12), sway, (seed + k + rr) % 3);
      }
    }
  }

  /// แบบ 0 = ใบกอ, 1 = ต้นสูง, 2 = หัวกลม (กะหล่ำ/ผักสลัด)
  void _plant(Canvas canvas, double x, double y, double s, double sway, int style) {
    canvas.drawOval(
      Rect.fromCenter(center: Offset(x, y + 6), width: 14 * s, height: 5),
      Paint()..color = Colors.black.withValues(alpha: .16),
    );
    switch (style) {
      case 1:
        final stem = Paint()
          ..color = kLeaf
          ..strokeWidth = 2.2 * s
          ..strokeCap = StrokeCap.round;
        canvas.drawLine(Offset(x, y + 5), Offset(x + sway * .6, y - 8 * s), stem);
        for (final a in const <double>[-0.9, 0.9]) {
          canvas.save();
          canvas.translate(x + sway * .3, y - 2 * s);
          canvas.rotate(a);
          canvas.drawOval(Rect.fromCenter(center: Offset(0, -5 * s), width: 5 * s, height: 10 * s), Paint()..color = kLeafBright);
          canvas.restore();
        }
        canvas.drawCircle(Offset(x + sway * .6, y - 9 * s), 3 * s, Paint()..color = kLeafLight);
      case 2:
        canvas.drawCircle(Offset(x + sway * .2, y), 6.5 * s, Paint()..color = kLeaf);
        canvas.drawCircle(Offset(x + sway * .2 - 1, y - 1), 4.2 * s, Paint()..color = kLeafBright);
        canvas.drawCircle(Offset(x + sway * .2 - 2, y - 2), 1.8 * s, Paint()..color = kLeafLight);
      default:
        for (final a in const <double>[-0.7, 0.0, 0.7]) {
          canvas.save();
          canvas.translate(x, y + 4);
          canvas.rotate(a + sway * .03);
          canvas.drawOval(
            Rect.fromCenter(center: Offset(0, -6 * s), width: 6 * s, height: 12 * s),
            Paint()..color = a == 0 ? kLeafBright : kLeaf,
          );
          canvas.restore();
        }
    }
  }

  /// ท่อน้ำหยดเหนือแปลงและหยดน้ำตก
  void _drip(Canvas canvas, Rect r, double lineY, double areaH, double t, double open) {
    final pipe = Paint()
      ..color = const Color(0xFF5E6E7A)
      ..strokeWidth = 3
      ..strokeCap = StrokeCap.round;
    canvas.drawLine(Offset(r.left + 6, lineY), Offset(r.right - 6, lineY), pipe);
    final m = ((r.width - 20) / 30).floor().clamp(2, 8);
    final drop = Paint()..color = _dropDark.withValues(alpha: .9 * open);
    for (var e = 0; e < m; e++) {
      final x = r.left + 10 + (r.width - 20) * (e + .5) / m;
      canvas.drawCircle(Offset(x, lineY + 2), 1.8, Paint()..color = const Color(0xFF3E4B55));
      if (open < .05) continue;
      for (var j = 0; j < 3; j++) {
        final ph = (t * 3 + j / 3 + e * .17) % 1;
        final y = lineY + 3 + ph * (areaH + 4);
        final a = (1 - ph * .8) * open;
        drop.color = _dropDark.withValues(alpha: .9 * a);
        canvas.drawCircle(Offset(x + math.sin(ph * 6 + e) * .8, y), 1.7, drop);
      }
    }
  }

  void _mist(Canvas canvas, Rect r, double bottom, double lineY, double t, double open) {
    if (open < .05) return;
    final m = ((r.width - 20) / 36).floor().clamp(2, 6);
    for (var e = 0; e < m; e++) {
      final x = r.left + 12 + (r.width - 24) * (e + .5) / m;
      for (var j = 0; j < 3; j++) {
        final ph = (t * 2 + j / 3 + e * .23) % 1;
        final y = bottom - 2 - ph * (bottom - lineY + 6);
        final rad = 3 + ph * 7;
        final a = open * .55 * (1 - ph);
        canvas.drawCircle(
          Offset(x + math.sin(ph * 5 + e * 2) * 4, y),
          rad,
          Paint()..color = const Color(0xFFE6F2FF).withValues(alpha: a),
        );
      }
    }
  }

  void _fan(Canvas canvas, Rect r, double areaTop, double areaBottom, GardenZone z, double open) {
    final c = Offset(r.right - 44, r.center.dy + 4);
    final rad = 22.0;
    canvas.drawCircle(c, rad + 2, Paint()..color = const Color(0xFFC9D2CD));
    canvas.drawCircle(c, rad + 2, Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2
      ..color = const Color(0xFF7F8B86));
    final spin = scene.spin[z.channel] ?? 0;
    for (var b = 0; b < 3; b++) {
      canvas.save();
      canvas.translate(c.dx, c.dy);
      canvas.rotate(spin + b * 2 * math.pi / 3);
      canvas.drawOval(
        Rect.fromCenter(center: Offset(0, -rad * .5), width: rad * .55, height: rad * .95),
        Paint()..color = Color.lerp(const Color(0xFF9AA5A0), kTeal, open)!,
      );
      canvas.restore();
    }
    canvas.drawCircle(c, 3, Paint()..color = const Color(0xFF3C4650));
  }

  void _lamp(Canvas canvas, Rect r, double areaTop, double areaBottom, double open) {
    final c = Offset(r.right - 44, r.center.dy + 2);
    if (open > .02) {
      canvas.drawCircle(
        c,
        56,
        Paint()
          ..shader = RadialGradient(
            colors: <Color>[const Color(0xFFFFE08A).withValues(alpha: .75 * open), const Color(0x00FFE08A)],
          ).createShader(Rect.fromCircle(center: c, radius: 56)),
      );
    }
    canvas.drawCircle(c, 14, Paint()..color = Color.lerp(const Color(0xFFBDBDBD), const Color(0xFFFFD54F), open)!);
    canvas.drawRect(
      Rect.fromCenter(center: c.translate(0, 17), width: 12, height: 5),
      Paint()..color = const Color(0xFF7F8B86),
    );
  }

  /// ป้ายชื่อ + สถานะ + เลขช่อง
  void _label(Canvas canvas, Rect r, GardenZone z) {
    final maxW = r.width - 52;
    if (maxW < 30) return;
    final name = _tp(z.name, 13, kForest, FontWeight.w800, maxW);
    final stColor = z.on ? const Color(0xFF1B5E20) : const Color(0xFF4A5D52);
    final status = _tp(z.status, 11.5, stColor, FontWeight.w700, maxW);
    final w = math.max(name.width, status.width) + 14;
    final h = name.height + status.height + 8;
    final chip = RRect.fromRectAndRadius(Rect.fromLTWH(r.left + 6, r.top + 6, w, h), const Radius.circular(9));
    canvas.drawRRect(chip, Paint()..color = Colors.white);
    name.paint(canvas, Offset(r.left + 13, r.top + 9));
    status.paint(canvas, Offset(r.left + 13, r.top + 9 + name.height + 1));

    final badge = Offset(r.right - 13, r.top + 14);
    canvas.drawCircle(badge, 9, Paint()..color = kForest);
    final n = _tp('${z.channel}', 10.5, Colors.white, FontWeight.w800, 20);
    n.paint(canvas, badge - Offset(n.width / 2, n.height / 2));

    if (r.width > 200) {
      final tag = _tp(z.tag, 10.5, z.tag == 'AI' ? const Color(0xFF1B5E20) : const Color(0xFF3B4F43), FontWeight.w800, 80);
      final tw = tag.width + 14;
      final pill = RRect.fromRectAndRadius(
        Rect.fromLTWH(r.right - 13 - 9 - 6 - tw, r.top + 14 - 9, tw, 18),
        const Radius.circular(9),
      );
      canvas.drawRRect(pill, Paint()..color = Colors.white);
      tag.paint(canvas, Offset(pill.left + 7, pill.top + (18 - tag.height) / 2));
    }
  }

  // ───────────────────────── โซลินอยด์วาล์ว / กล่องรีเลย์ ─────────────────────────

  void _control(Canvas canvas, GardenGeometry g, int i, GardenZone z, double t) {
    final v = g.valveRect(i);
    final open = _open(z);
    final pulse = .5 + .5 * math.sin(t * 2 * math.pi * 2);
    if (_isWater(z)) {
      _solenoid(canvas, v, open, t, pulse);
    } else {
      _relayBox(canvas, v, open, pulse);
    }
    _stateTag(canvas, v, open);
  }

  /// ป้าย "เปิด/ปิด" ใต้วาล์ว เห็นสถานะชัดไม่ต้องเดาจากสี LED
  void _stateTag(Canvas canvas, Rect v, double open) {
    final on = open > .5;
    final tp = _tp(on ? (thai ? 'เปิด' : 'ON') : (thai ? 'ปิด' : 'OFF'), 11, Colors.white, FontWeight.w800, 40);
    final w = math.max(34.0, tp.width + 12);
    final pill = RRect.fromRectAndRadius(
      Rect.fromCenter(center: Offset(v.center.dx, v.bottom + 9), width: w, height: 17),
      const Radius.circular(9),
    );
    canvas.drawRRect(pill, Paint()..color = on ? const Color(0xFF1B8A3A) : const Color(0xFF5B6B63));
    tp.paint(canvas, Offset(pill.center.dx - tp.width / 2, pill.center.dy - tp.height / 2));
  }

  void _led(Canvas canvas, Offset c, double open, double pulse) {
    if (open > .05) {
      canvas.drawCircle(c, 6 + pulse * 2, Paint()..color = const Color(0xFF3DDC84).withValues(alpha: .35 * open));
    }
    canvas.drawCircle(c, 3, Paint()..color = Color.lerp(const Color(0xFF8B5A5A), const Color(0xFF3DDC84), open)!);
  }

  void _solenoid(Canvas canvas, Rect v, double open, double t, double pulse) {
    canvas.drawOval(
      Rect.fromCenter(center: Offset(v.center.dx, v.bottom - 2), width: v.width + 4, height: 7),
      Paint()..color = Colors.black.withValues(alpha: .15),
    );
    // ลูกสูบ (ยกขึ้นตอนวาล์วเปิด)
    final lift = open * 5;
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromLTWH(v.center.dx - 3, v.top + 1 - lift, 6, 11),
        const Radius.circular(2),
      ),
      Paint()..color = Color.lerp(const Color(0xFF9AA3AB), const Color(0xFFD7DDE2), open)!,
    );
    // ตัวทองเหลืองและช่องต่อท่อ
    final bodyRect = Rect.fromLTWH(v.left + 2, v.top + 24, v.width - 4, 15);
    canvas.drawRect(Rect.fromLTWH(v.left - 2, v.top + 28, v.width + 4, 7), Paint()..color = const Color(0xFF8E6B1A));
    canvas.drawRRect(
      RRect.fromRectAndRadius(bodyRect, const Radius.circular(4)),
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: <Color>[Color(0xFFE3BA4B), Color(0xFFA97F1F)],
        ).createShader(bodyRect),
    );
    // คอยล์ (สั่นเบา ๆ ตอนมีไฟ)
    final buzz = math.sin(t * 2 * math.pi * 30) * .45 * open;
    final coil = Rect.fromLTWH(v.left + 5 + buzz, v.top + 6, v.width - 10, 20);
    canvas.drawRRect(RRect.fromRectAndRadius(coil, const Radius.circular(4)), Paint()..color = const Color(0xFF2D3640));
    if (open > .05) {
      canvas.drawRRect(
        RRect.fromRectAndRadius(coil.inflate(1.5), const Radius.circular(5)),
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2
          ..color = const Color(0xFF3DDC84).withValues(alpha: .55 * open + .25 * open * pulse),
      );
    }
    final hl = Paint()
      ..color = Colors.white.withValues(alpha: .14)
      ..strokeWidth = 1.2;
    for (final dy in const <double>[6, 10, 14]) {
      canvas.drawLine(Offset(coil.left + 3, coil.top + dy), Offset(coil.right - 3, coil.top + dy), hl);
    }
    _led(canvas, Offset(v.right - 5, v.top + 31), open, pulse);
  }

  void _relayBox(Canvas canvas, Rect v, double open, double pulse) {
    final box = Rect.fromLTWH(v.left + 2, v.top + 10, v.width - 4, 26);
    canvas.drawRRect(RRect.fromRectAndRadius(box, const Radius.circular(6)), Paint()..color = const Color(0xFF3C4650));
    canvas.drawRRect(
      RRect.fromRectAndRadius(box.deflate(4), const Radius.circular(3)),
      Paint()..color = const Color(0xFF55616C),
    );
    _led(canvas, Offset(box.center.dx, box.center.dy), open, pulse);
  }

  @override
  bool shouldRepaint(GardenPainter oldDelegate) => true;
}
