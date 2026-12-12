import 'dart:math' as math;

import 'package:flutter/material.dart';

/// กราฟเส้นเรียบง่าย: ค่าที่ไม่มีข้อมูล (null) จะเว้นเส้นไว้
class LineSeries {
  const LineSeries(this.values, this.color);
  final List<double?> values;
  final Color color;
}

class MiniLineChart extends StatelessWidget {
  const MiniLineChart({
    super.key,
    required this.series,
    required this.xLabels,
    this.height = 150,
    this.unit = '',
    this.minY,
    this.maxY,
  });

  final List<LineSeries> series;

  /// ป้ายใต้กราฟ (ซ้าย → ขวา) วางเท่า ๆ กัน
  final List<String> xLabels;
  final double height;
  final String unit;
  final double? minY, maxY;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    var lo = double.infinity, hi = -double.infinity;
    for (final s in series) {
      for (final v in s.values) {
        if (v == null) continue;
        lo = math.min(lo, v);
        hi = math.max(hi, v);
      }
    }
    if (!lo.isFinite) {
      lo = 0;
      hi = 1;
    }
    lo = minY ?? lo;
    hi = maxY ?? hi;
    if (hi - lo < 1) {
      final mid = (hi + lo) / 2;
      lo = mid - 0.5;
      hi = mid + 0.5;
    }
    final pad = (hi - lo) * 0.1;
    lo -= minY == null ? pad : 0;
    hi += maxY == null ? pad : 0;
    String f(double v) => (hi - lo) < 10 ? v.toStringAsFixed(1) : v.round().toString();
    final labelStyle = theme.textTheme.labelSmall?.copyWith(color: theme.colorScheme.onSurfaceVariant);
    return Column(children: <Widget>[
      SizedBox(
        height: height,
        child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: <Widget>[
          SizedBox(
            width: 34,
            child: Column(mainAxisAlignment: MainAxisAlignment.spaceBetween, crossAxisAlignment: CrossAxisAlignment.start, children: <Widget>[
              Text('${f(hi)}$unit', style: labelStyle),
              Text('${f((hi + lo) / 2)}$unit', style: labelStyle),
              Text('${f(lo)}$unit', style: labelStyle),
            ]),
          ),
          Expanded(
            child: TweenAnimationBuilder<double>(
              tween: Tween<double>(begin: 0, end: 1),
              duration: const Duration(milliseconds: 700),
              curve: Curves.easeOutCubic,
              builder: (context, p, _) => CustomPaint(
                painter: _LinePainter(series, lo, hi, p, theme.colorScheme.outlineVariant),
              ),
            ),
          ),
        ]),
      ),
      const SizedBox(height: 4),
      Padding(
        padding: const EdgeInsets.only(left: 34),
        child: Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: <Widget>[
          for (final l in xLabels) Text(l, style: labelStyle),
        ]),
      ),
    ]);
  }
}

class _LinePainter extends CustomPainter {
  _LinePainter(this.series, this.lo, this.hi, this.progress, this.grid);
  final List<LineSeries> series;
  final double lo, hi, progress;
  final Color grid;

  @override
  void paint(Canvas canvas, Size size) {
    final g = Paint()
      ..color = grid.withValues(alpha: .6)
      ..strokeWidth = 1;
    for (var i = 0; i <= 2; i++) {
      final y = size.height * i / 2;
      canvas.drawLine(Offset(0, y), Offset(size.width, y), g);
    }
    canvas.save();
    canvas.clipRect(Rect.fromLTWH(0, 0, size.width * progress, size.height));
    for (final s in series) {
      final n = s.values.length;
      if (n == 0) continue;
      final dx = n == 1 ? 0.0 : size.width / (n - 1);
      final line = Paint()
        ..color = s.color
        ..strokeWidth = 2.4
        ..style = PaintingStyle.stroke
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round;
      final fill = Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: <Color>[s.color.withValues(alpha: .22), s.color.withValues(alpha: 0)],
        ).createShader(Offset.zero & size);
      Path? path, area;
      double? lastX;
      void close() {
        if (area != null && lastX != null) {
          area!
            ..lineTo(lastX!, size.height)
            ..close();
          canvas.drawPath(area!, fill);
          canvas.drawPath(path!, line);
        }
        path = null;
        area = null;
        lastX = null;
      }

      for (var i = 0; i < n; i++) {
        final v = s.values[i];
        if (v == null) {
          close();
          continue;
        }
        final x = i * dx;
        final y = size.height * (1 - ((v - lo) / (hi - lo)).clamp(0.0, 1.0));
        if (path == null) {
          path = Path()..moveTo(x, y);
          area = Path()
            ..moveTo(x, size.height)
            ..lineTo(x, y);
          if (i == n - 1 || s.values[i + 1] == null) {
            canvas.drawCircle(Offset(x, y), 2.5, Paint()..color = s.color);
          }
        } else {
          path!.lineTo(x, y);
          area!.lineTo(x, y);
        }
        lastX = x;
      }
      close();
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _LinePainter old) =>
      old.series != series || old.progress != progress || old.lo != lo || old.hi != hi;
}

/// กราฟแท่งรายวัน ตัวเลขอยู่บนแท่ง แท่งล่าสุดเข้มกว่า
class MiniBarChart extends StatelessWidget {
  const MiniBarChart({
    super.key,
    required this.values,
    required this.labels,
    required this.color,
    this.format,
    this.height = 140,
    this.showEveryValue = true,
  });

  final List<double> values;
  final List<String> labels;
  final Color color;
  final String Function(double)? format;
  final double height;
  final bool showEveryValue;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final mx = values.fold<double>(0, math.max);
    final fmt = format ?? (double v) => v <= 0.05 ? '0' : (v < 10 ? v.toStringAsFixed(1) : v.round().toString());
    final many = values.length > 10;
    return SizedBox(
      height: height,
      child: Row(crossAxisAlignment: CrossAxisAlignment.end, children: <Widget>[
        for (final (i, v) in values.indexed)
          Expanded(
            child: Column(mainAxisAlignment: MainAxisAlignment.end, children: <Widget>[
              if (showEveryValue && !many)
                FittedBox(child: Text(fmt(v), style: theme.textTheme.labelSmall)),
              const SizedBox(height: 3),
              TweenAnimationBuilder<double>(
                tween: Tween<double>(begin: 0, end: mx <= 0 ? 0 : v / mx),
                duration: Duration(milliseconds: 450 + math.min(i, 12) * 40),
                curve: Curves.easeOutCubic,
                builder: (context, f, _) => Container(
                  margin: EdgeInsets.symmetric(horizontal: many ? 1 : 5),
                  height: math.max(3, (height - 44) * f),
                  decoration: BoxDecoration(
                    color: i == values.length - 1 ? color : color.withValues(alpha: .35),
                    borderRadius: BorderRadius.circular(many ? 3 : 7),
                  ),
                ),
              ),
              const SizedBox(height: 4),
              SizedBox(
                height: 14,
                child: FittedBox(child: Text(i < labels.length ? labels[i] : '', style: theme.textTheme.labelSmall)),
              ),
            ]),
          ),
      ]),
    );
  }
}
