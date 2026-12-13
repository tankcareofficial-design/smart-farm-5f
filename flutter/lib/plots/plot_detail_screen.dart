import '../core/ui/app_icons.dart';
import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../ai/ai_explain.dart';
import '../ai/ai_live_page.dart';
import '../ai/ai_store.dart';
import '../controllers/smart_farm_controller.dart';
import '../core/localization/app_localizations.dart';
import '../core/widgets/sf_card.dart';
import '../core/widgets/sf_motion.dart';
import '../stores/device_store.dart';
import '../usage/usage_math.dart';
import '../usage/usage_screen.dart';
import 'plot_view.dart';

/// รายละเอียดแปลงรดน้ำ: วงความชื้นดิน, สิ่งที่ AI จะทำต่อ, รดเลย, วิธีดูแล, น้ำ 7 วัน
class PlotDetailScreen extends StatelessWidget {
  const PlotDetailScreen({super.key, required this.ai, required this.store, required this.controller, required this.index});

  final AiStore ai;
  final DeviceStore store;
  final SmartFarmController controller;
  final int index;

  Map<String, dynamic>? _plot() {
    for (final p in ai.plots) {
      if ((p['i'] as num?)?.toInt() == index) return p;
    }
    return null;
  }

  Future<void> _set(BuildContext context, Map<String, dynamic> change) async {
    final messenger = ScaffoldMessenger.of(context);
    final failText = context.l10n.text('บันทึกไม่สำเร็จ ลองอีกครั้ง', 'Could not save. Try again.');
    try {
      await controller.http.setAiPlot(<String, dynamic>{'i': index, ...change});
      await ai.refresh();
    } catch (_) {
      messenger.showSnackBar(SnackBar(content: Text(failText)));
    }
  }

  Future<void> _waterNow(BuildContext context, int channel, int minutes, bool on) async {
    final messenger = ScaffoldMessenger.of(context);
    final okText = on
        ? context.l10n.text('เริ่มรดน้ำ $minutes นาที แล้วปิดเอง', 'Watering for $minutes min, then off')
        : context.l10n.text('หยุดรดแล้ว', 'Stopped');
    final failText = context.l10n.text('สั่งไม่สำเร็จ ตรวจการเชื่อมต่อกล่อง', 'Command failed. Check the box connection.');
    final ok = await controller.setRelayTimed(channel - 1, on, minutes * 60);
    messenger.showSnackBar(SnackBar(content: Text(ok ? okText : failText)));
    await ai.refresh();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: ai,
      builder: (context, _) {
        final thai = Localizations.localeOf(context).languageCode == 'th';
        final theme = Theme.of(context);
        final p = _plot();
        if (p == null || p['enabled'] != true) {
          return Scaffold(appBar: AppBar(), body: Center(child: Text(context.l10n.text('ไม่พบแปลงนี้', 'Plot not found'))));
        }
        final view = explainPlot(ai.ai ?? const <String, dynamic>{}, p, thai: thai);
        final crop = cropName(p['crop'] as String?, thai: thai);
        final ch = (p['channel'] as num?)?.toInt() ?? 1;
        final soil = ((ai.ai?['env'] as Map?)?['soil'] as num?)?.toDouble();
        final below = waterBelowPct(p);
        final relayOn = p['relayOn'] == true;
        final minutes = math.max(3, ((p['minutes'] as num?)?.toDouble() ?? 5).round());
        final now = (ai.ai?['at'] as num?)?.toInt() ?? 0;
        final events = parseEvents(ai.events);
        final chans = parseChannels(ai.events);
        final last = events.where((e) => e.channel == ch).fold<RelayEvent?>(null, (a, e) => a == null || e.start > a.start ? e : a);
        final days = dailyWater(events, chans, now, 7, channel: ch);
        final mode = p['act'] == true ? 0 : 1;
        return Scaffold(
          appBar: AppBar(
            title: Column(crossAxisAlignment: CrossAxisAlignment.start, children: <Widget>[
              Text(context.l10n.text('แปลง ${index + 1} · $crop', 'Plot ${index + 1} · $crop'),
                  style: const TextStyle(fontWeight: FontWeight.w800)),
              Text(context.l10n.text('ปั๊มช่อง $ch', 'Pump channel $ch'), style: theme.textTheme.bodySmall),
            ]),
            actions: <Widget>[
              PopupMenuButton<String>(
                onSelected: (v) async {
                  if (v != 'delete') return;
                  final ok = await showDialog<bool>(
                    context: context,
                    builder: (c) => AlertDialog(
                      title: Text(context.l10n.text('ลบแปลงนี้?', 'Remove this plot?')),
                      content: Text(context.l10n.text('AI จะหยุดดูแลแปลงนี้ ปั๊มยังต่ออยู่และสั่งเองได้ตามปกติ',
                          'The AI stops caring for this plot. The pump stays and can be switched by hand.')),
                      actions: <Widget>[
                        TextButton(onPressed: () => Navigator.pop(c, false), child: Text(context.l10n.text('ยกเลิก', 'Cancel'))),
                        FilledButton(onPressed: () => Navigator.pop(c, true), child: Text(context.l10n.text('ลบ', 'Remove'))),
                      ],
                    ),
                  );
                  if (ok == true && context.mounted) {
                    await _set(context, <String, dynamic>{'enabled': false});
                    if (context.mounted) Navigator.of(context).pop();
                  }
                },
                itemBuilder: (_) => <PopupMenuEntry<String>>[
                  PopupMenuItem<String>(value: 'delete', child: Text(context.l10n.text('ลบแปลง', 'Remove plot'))),
                ],
              ),
            ],
          ),
          body: ListView(
            padding: const EdgeInsets.fromLTRB(16, 6, 16, 32),
            children: <Widget>[
              FadeSlideIn(
                child: SFCard(
                  child: Row(children: <Widget>[
                    SoilRing(percent: soil, thresholdPercent: below?.toDouble(), label: context.l10n.text('ความชื้นดิน', 'Soil moisture')),
                    const SizedBox(width: 16),
                    Expanded(
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: <Widget>[
                        _kv(context, context.l10n.text('ต้องรดเมื่อต่ำกว่า', 'Water below'), below == null ? '-' : '$below%', const Color(0xFF854F0B)),
                        const SizedBox(height: 8),
                        _kv(context, context.l10n.text('ปั๊ม', 'Pump'),
                            relayOn ? context.l10n.text('กำลังรด', 'Running') : context.l10n.text('ปิดอยู่', 'Off'), null),
                        const SizedBox(height: 8),
                        _kv(context, context.l10n.text('รดล่าสุด', 'Last watered'),
                            last == null
                                ? context.l10n.text('ยังไม่เคย', 'Never')
                                : '${last.start > 0 ? '${hhmmFromLocalEpoch(last.start)} · ' : ''}${(last.durS / 60).ceil()} ${context.l10n.text('นาที', 'min')}', null),
                      ]),
                    ),
                  ]),
                ),
              ),
              const SizedBox(height: 12),
              if (view != null)
                FadeSlideIn(
                  delayMs: 60,
                  child: Material(
                    color: kAiBg,
                    borderRadius: BorderRadius.circular(22),
                    child: InkWell(
                      borderRadius: BorderRadius.circular(22),
                      onTap: () => Navigator.of(context).push<void>(MaterialPageRoute<void>(builder: (_) => AiLivePage(controller: controller))),
                      child: Padding(
                        padding: const EdgeInsets.all(14),
                        child: Row(children: <Widget>[
                          Container(
                            width: 40,
                            height: 40,
                            decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(13)),
                            child: const Icon(AppIcons.sparkles, color: kAiFg),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: <Widget>[
                              Text(view.subline, style: const TextStyle(fontSize: 12, color: Color(0xFF085041))),
                              Text(view.decision,
                                  style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: Color(0xFF04342C))),
                            ]),
                          ),
                          const Icon(AppIcons.chevronRight, color: Color(0xFF085041)),
                        ]),
                      ),
                    ),
                  ),
                ),
              const SizedBox(height: 12),
              FadeSlideIn(
                delayMs: 100,
                child: Row(children: <Widget>[
                  Expanded(
                    child: SizedBox(
                      height: 52,
                      child: FilledButton.icon(
                        onPressed: () => _waterNow(context, ch, minutes, !relayOn),
                        icon: Icon(relayOn ? AppIcons.square : AppIcons.droplet),
                        label: Text(relayOn
                            ? context.l10n.text('หยุดรด', 'Stop')
                            : context.l10n.text('รดเลย $minutes นาที', 'Water $minutes min')),
                      ),
                    ),
                  ),
                ]),
              ),
              const SizedBox(height: 14),
              FadeSlideIn(
                delayMs: 140,
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: <Widget>[
                  Padding(
                    padding: const EdgeInsets.only(left: 4, bottom: 6),
                    child: Text(context.l10n.text('วิธีดูแลแปลงนี้', 'How this plot is run'), style: theme.textTheme.labelLarge),
                  ),
                  SizedBox(
                    width: double.infinity,
                    child: SegmentedButton<int>(
                      segments: <ButtonSegment<int>>[
                        ButtonSegment<int>(value: 0, label: Text(context.l10n.text('AI ดูแล', 'AI runs it'))),
                        ButtonSegment<int>(value: 1, label: Text(context.l10n.text('แนะนำอย่างเดียว', 'Suggest only'))),
                      ],
                      selected: <int>{mode},
                      onSelectionChanged: (s) => _set(context, <String, dynamic>{'act': s.first == 0}),
                    ),
                  ),
                ]),
              ),
              const SizedBox(height: 14),
              FadeSlideIn(
                delayMs: 180,
                child: SFCard(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: <Widget>[
                    Row(children: <Widget>[
                      Expanded(
                        child: Text(context.l10n.text('น้ำที่ใช้ 7 วัน (ลิตร)', 'Water, last 7 days (L)'),
                            style: theme.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w800)),
                      ),
                      TextButton(
                        onPressed: () => Navigator.of(context).push<void>(
                          MaterialPageRoute<void>(builder: (_) => UsageScreen(ai: ai, store: store)),
                        ),
                        child: Text(context.l10n.text('ดูน้ำ-ไฟ', 'Water and power')),
                      ),
                    ]),
                    const SizedBox(height: 8),
                    WaterBars(values: days, unit: context.l10n.text('ลิตร', 'L')),
                  ]),
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _kv(BuildContext context, String k, String v, Color? color) => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Text(k, style: Theme.of(context).textTheme.bodySmall),
          Text(v, style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w800, color: color)),
        ],
      );
}

/// วงความชื้นดิน (แบบ SipBuddy) พร้อมขีดจุดต้องรด
class SoilRing extends StatelessWidget {
  const SoilRing({super.key, required this.percent, required this.thresholdPercent, required this.label});
  final double? percent;
  final double? thresholdPercent;
  final String label;

  @override
  Widget build(BuildContext context) {
    final p = ((percent ?? 0) / 100).clamp(0.0, 1.0);
    return SizedBox(
      width: 124,
      height: 124,
      child: TweenAnimationBuilder<double>(
        tween: Tween<double>(begin: 0, end: p),
        duration: const Duration(milliseconds: 900),
        curve: Curves.easeOutCubic,
        builder: (context, v, _) => CustomPaint(
          painter: _RingPainter(v, thresholdPercent == null ? null : thresholdPercent! / 100),
          child: Center(
            child: Column(mainAxisSize: MainAxisSize.min, children: <Widget>[
              if (percent == null) ...<Widget>[
                Icon(Icons.sensors_off_rounded, color: Theme.of(context).colorScheme.onSurfaceVariant),
                const SizedBox(height: 2),
                Text(context.l10n.text('ยังไม่ต่อ\nเซนเซอร์ดิน', 'No soil\nsensor'),
                    textAlign: TextAlign.center, style: Theme.of(context).textTheme.bodySmall),
              ] else ...<Widget>[
                Text('${(v * 100).round()}%', style: const TextStyle(fontSize: 24, fontWeight: FontWeight.w800)),
                Text(label, style: Theme.of(context).textTheme.bodySmall),
              ],
            ]),
          ),
        ),
      ),
    );
  }
}

class _RingPainter extends CustomPainter {
  _RingPainter(this.value, this.threshold);
  final double value;
  final double? threshold;

  @override
  void paint(Canvas canvas, Size size) {
    final c = size.center(Offset.zero);
    final r = size.width / 2 - 8;
    final rect = Rect.fromCircle(center: c, radius: r);
    canvas.drawCircle(c, r, Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 12
      ..color = const Color(0xFFEEF2EF));
    canvas.drawArc(rect, -math.pi / 2, 2 * math.pi * value, false, Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 12
      ..strokeCap = StrokeCap.round
      ..color = const Color(0xFF639922));
    if (threshold != null) {
      final a = -math.pi / 2 + 2 * math.pi * threshold!;
      final p1 = c + Offset(math.cos(a), math.sin(a)) * (r - 9);
      final p2 = c + Offset(math.cos(a), math.sin(a)) * (r + 9);
      canvas.drawLine(p1, p2, Paint()
        ..strokeWidth = 3
        ..strokeCap = StrokeCap.round
        ..color = const Color(0xFFBA7517));
    }
  }

  @override
  bool shouldRepaint(_RingPainter old) => old.value != value || old.threshold != threshold;
}

/// กราฟแท่งน้ำรายวัน (วันนี้เข้มสุด)
class WaterBars extends StatelessWidget {
  const WaterBars({super.key, required this.values, required this.unit, this.labels});
  final List<double> values;
  final String unit;
  final List<String>? labels;

  @override
  Widget build(BuildContext context) {
    final mx = values.fold<double>(0, math.max);
    final theme = Theme.of(context);
    final names = labels ?? <String>[
      for (var i = values.length - 1; i >= 0; i--) i == 0 ? context.l10n.text('วันนี้', 'Today') : '-$i',
    ];
    return SizedBox(
      height: 130,
      child: Row(crossAxisAlignment: CrossAxisAlignment.end, children: <Widget>[
        for (final (i, v) in values.indexed)
          Expanded(
            child: Column(mainAxisAlignment: MainAxisAlignment.end, children: <Widget>[
              Text(fmtAmount(v), style: theme.textTheme.labelSmall),
              const SizedBox(height: 4),
              TweenAnimationBuilder<double>(
                tween: Tween<double>(begin: 0, end: mx <= 0 ? 0 : v / mx),
                duration: Duration(milliseconds: 500 + i * 60),
                curve: Curves.easeOutCubic,
                builder: (context, f, _) => Container(
                  width: 22,
                  height: math.max(4, 80 * f),
                  decoration: BoxDecoration(
                    color: i == values.length - 1 ? const Color(0xFF2E7D32) : const Color(0xFFA8D5AE),
                    borderRadius: BorderRadius.circular(7),
                  ),
                ),
              ),
              const SizedBox(height: 5),
              Text(names[i], style: theme.textTheme.labelSmall),
            ]),
          ),
      ]),
    );
  }
}

/// ตัวเลขบนแท่งกราฟ: 0, 0.4, 3.5, 12
String fmtAmount(double v) {
  if (v <= 0.05) return '0';
  if (v < 10) return v.toStringAsFixed(1).replaceAll(RegExp(r'\.0$'), '');
  return v.round().toString();
}
