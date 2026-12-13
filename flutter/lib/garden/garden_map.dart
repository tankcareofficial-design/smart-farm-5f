import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'garden_model.dart';
import 'garden_painter.dart';

/// ตั้งค่าเสียงคลิกวาล์ว (เก็บในเครื่อง เปิดไว้เป็นค่าเริ่มต้น)
class GardenPrefs {
  static const String _key = 'garden_click_sound';

  static Future<bool> loadSound() async {
    try {
      final p = await SharedPreferences.getInstance();
      return p.getBool(_key) ?? true;
    } catch (_) {
      return true;
    }
  }

  static Future<void> saveSound(bool value) async {
    try {
      final p = await SharedPreferences.getInstance();
      await p.setBool(_key, value);
    } catch (_) {}
  }
}

/// ผังสวน 2.5 มิติ: วาดสถานะจริง กดที่โซนเพื่อจัดการ
/// แอนิเมชันทำงานเฉพาะตอนมีอุปกรณ์เปิดอยู่ จึงไม่กินแบตตอนทุกอย่างปิด
class GardenMap extends StatefulWidget {
  const GardenMap({
    super.key,
    required this.zones,
    required this.onTapZone,
    this.rainSoon = false,
    this.zoneHeight = 96,
    this.soundOn = false,
  });

  final List<GardenZone> zones;
  final ValueChanged<GardenZone> onTapZone;
  final bool rainSoon;
  final double zoneHeight;
  final bool soundOn;

  @override
  State<GardenMap> createState() => _GardenMapState();
}

class _GardenMapState extends State<GardenMap> with SingleTickerProviderStateMixin {
  static const double _cycleSeconds = 4;

  late final AnimationController _ctrl = AnimationController(
    vsync: this,
    duration: const Duration(seconds: 4),
  );
  final GardenScene _scene = GardenScene();
  final Map<int, bool> _prevOn = <int, bool>{};
  double _lastValue = 0;

  @override
  void initState() {
    super.initState();
    _scene.snap(widget.zones);
    for (final z in widget.zones) {
      _prevOn[z.channel] = z.on;
    }
    _ctrl.addListener(_tick);
    _syncRun();
  }

  @override
  void didUpdateWidget(covariant GardenMap oldWidget) {
    super.didUpdateWidget(oldWidget);
    var changed = false;
    final seen = <int>{};
    for (final z in widget.zones) {
      seen.add(z.channel);
      final prev = _prevOn[z.channel];
      if (prev != null && prev != z.on) changed = true;
      _prevOn[z.channel] = z.on;
      _scene.open.putIfAbsent(z.channel, () => z.on ? 1.0 : 0.0);
      _scene.spin.putIfAbsent(z.channel, () => 0.0);
    }
    _prevOn.removeWhere((ch, _) => !seen.contains(ch));
    if (changed && widget.soundOn) {
      SystemSound.play(SystemSoundType.click);
      HapticFeedback.lightImpact();
    }
    _syncRun();
  }

  void _tick() {
    final v = _ctrl.value;
    var d = v - _lastValue;
    if (d < 0) d += 1;
    _lastValue = v;
    final dt = d * _cycleSeconds;
    final k = (dt * 8).clamp(0.0, 1.0);
    for (final z in widget.zones) {
      final open = _scene.open[z.channel] ?? 0.0;
      final target = z.on ? 1.0 : 0.0;
      var next = open + (target - open) * k;
      if (!z.on && next < .01) next = 0;
      _scene.open[z.channel] = next;
      _scene.spin[z.channel] = (_scene.spin[z.channel] ?? 0) + next * dt * 14;
    }
    if (widget.zones.every((z) => !z.on) && _scene.settled) {
      _ctrl.stop();
    }
  }

  void _syncRun() {
    final need = widget.zones.any((z) => z.on) || !_scene.settled;
    if (need && !_ctrl.isAnimating) {
      _lastValue = _ctrl.value;
      _ctrl.repeat();
    }
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final hour = DateTime.now().hour;
    final night = hour < 6 || hour >= 18;
    return LayoutBuilder(
      builder: (context, cons) {
        final w = cons.maxWidth.isFinite ? cons.maxWidth : 340.0;
        final h = GardenGeometry.heightFor(widget.zones.length, zoneH: widget.zoneHeight);
        return Semantics(
          container: true,
          label: 'ผังสวน ${widget.zones.length} โซน',
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTapUp: (d) {
              final g = GardenGeometry(Size(w, h), widget.zones.length);
              final i = g.hit(d.localPosition);
              if (i >= 0 && i < widget.zones.length) widget.onTapZone(widget.zones[i]);
            },
            child: SizedBox(
              width: w,
              height: h,
              child: RepaintBoundary(
                child: CustomPaint(
                  size: Size(w, h),
                  painter: GardenPainter(
                    zones: widget.zones,
                    scene: _scene,
                    progress: _ctrl,
                    night: night,
                    rainSoon: widget.rainSoon,
                    thai: Localizations.localeOf(context).languageCode == 'th',
                  ),
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}
