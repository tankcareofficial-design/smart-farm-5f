import '../core/ui/app_icons.dart';
import 'package:flutter/material.dart';

import '../ai/ai_live_page.dart';
import '../ai/ai_store.dart';
import '../core/localization/app_localizations.dart';
import '../core/widgets/sf_card.dart';
import '../core/widgets/sf_motion.dart';
import '../plots/plot_detail_screen.dart';
import '../stores/device_store.dart';
import 'usage_math.dart';

/// การใช้น้ำและไฟ: วันนี้ เปิด-ปิดอะไรตอนไหน ไฟไปไหน และน้ำ 7 วัน
/// คำนวณจากเหตุการณ์ที่กล่องจด × อัตราไหล/กำลังไฟของแต่ละช่อง
class UsageScreen extends StatelessWidget {
  const UsageScreen({super.key, required this.ai, required this.store});
  final AiStore ai;
  final DeviceStore store;

  String _name(BuildContext context, int ch) {
    for (final d in store.outputs) {
      if (d.channel == ch) return d.name;
    }
    return context.l10n.text('ช่อง $ch', 'Channel $ch');
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: ai,
      builder: (context, _) {
        final theme = Theme.of(context);
        final now = (ai.ai?['at'] as num?)?.toInt() ?? 0;
        final events = parseEvents(ai.events);
        final chans = parseChannels(ai.events);
        final boxW = (ai.events?['boxWatts'] as num?)?.toDouble() ?? 2.5;
        final u = usageForDay(events, chans, dayOf(now), now, boxWatts: boxW);
        final week = dailyWater(events, chans, now, 7);
        String src(String s) => switch (s) {
              'ai' => context.l10n.text('AI สั่ง', 'AI'),
              'mist' => context.l10n.text('AI พ่นหมอก', 'AI mister'),
              'schedule' => context.l10n.text('ตารางเวลา', 'Schedule'),
              _ => context.l10n.text('กดเอง', 'By hand'),
            };
        final energy = <(String, double)>[
          (context.l10n.text('กล่องควบคุม', 'Control box'), u.boxWh),
          for (final e in u.byChannelWh.entries) (_name(context, e.key), e.value),
        ]..sort((a, b) => b.$2.compareTo(a.$2));
        final maxE = energy.isEmpty ? 1.0 : energy.first.$2.clamp(0.001, double.infinity);
        return Scaffold(
          appBar: AppBar(
            title: Column(crossAxisAlignment: CrossAxisAlignment.start, children: <Widget>[
              Text(context.l10n.text('การใช้น้ำและไฟ', 'Water and power'), style: const TextStyle(fontWeight: FontWeight.w800)),
              Text(context.l10n.text('วันนี้ ถึง ${hhmmFromLocalEpoch(now)}', 'Today until ${hhmmFromLocalEpoch(now)}'),
                  style: theme.textTheme.bodySmall),
            ]),
          ),
          body: RefreshIndicator(
            onRefresh: ai.refreshEvents,
            child: ListView(
              padding: const EdgeInsets.fromLTRB(16, 6, 16, 32),
              children: <Widget>[
                FadeSlideIn(
                  child: Row(children: <Widget>[
                    Expanded(child: _Stat(AppIcons.droplet, const Color(0xFFE6F1FB), const Color(0xFF185FA5),
                        context.l10n.text('น้ำ', 'Water'), u.waterL.toStringAsFixed(u.waterL < 10 ? 1 : 0), context.l10n.text('ลิตร', 'L'))),
                    const SizedBox(width: 8),
                    Expanded(child: _Stat(AppIcons.zap, const Color(0xFFFAEEDA), const Color(0xFF854F0B),
                        context.l10n.text('ไฟ', 'Power'), u.kwh.toStringAsFixed(3), context.l10n.text('หน่วย', 'kWh'))),
                    const SizedBox(width: 8),
                    Expanded(child: _Stat(Icons.payments_rounded, const Color(0xFFEAF3DE), const Color(0xFF3B6D11),
                        context.l10n.text('ค่าไฟ', 'Cost'), u.baht.toStringAsFixed(2), context.l10n.text('บาท', '฿'))),
                  ]),
                ),
                const SizedBox(height: 12),
                FadeSlideIn(
                  delayMs: 60,
                  child: SFCard(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: <Widget>[
                      Text(context.l10n.text('เปิด-ปิดอะไร ตอนไหน', 'What ran, and when'),
                          style: theme.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w800)),
                      const SizedBox(height: 6),
                      if (u.events.isEmpty)
                        Padding(
                          padding: const EdgeInsets.symmetric(vertical: 10),
                          child: Text(context.l10n.text('วันนี้ยังไม่มีอุปกรณ์เปิด', 'Nothing has run today'), style: theme.textTheme.bodyMedium),
                        ),
                      for (final e in u.events.reversed.take(30))
                        Padding(
                          padding: const EdgeInsets.symmetric(vertical: 7),
                          child: Row(children: <Widget>[
                            SizedBox(
                              width: 48,
                              child: Column(crossAxisAlignment: CrossAxisAlignment.end, children: <Widget>[
                                Text(hhmmFromLocalEpoch(e.start), style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 12.5)),
                                Text(hhmmFromLocalEpoch(e.end), style: theme.textTheme.labelSmall),
                              ]),
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: <Widget>[
                                Text(_name(context, e.channel), style: const TextStyle(fontWeight: FontWeight.w800)),
                                Text('${src(e.source)} · ${e.durS < 60 ? '${e.durS} ${context.l10n.text('วิ', 's')}' : '${(e.durS / 60).toStringAsFixed(1)} ${context.l10n.text('นาที', 'min')}'}',
                                    style: theme.textTheme.bodySmall),
                              ]),
                            ),
                            Column(crossAxisAlignment: CrossAxisAlignment.end, children: <Widget>[
                              Text('${((chans[e.channel]?.flowLpm ?? 0) * e.durS / 60).toStringAsFixed(1)} ${context.l10n.text('ล.', 'L')}',
                                  style: const TextStyle(fontWeight: FontWeight.w800, color: Color(0xFF185FA5), fontSize: 12.5)),
                              Text('${((chans[e.channel]?.watts ?? 0) * e.durS / 3600).toStringAsFixed(1)} Wh',
                                  style: const TextStyle(color: Color(0xFF854F0B), fontSize: 11)),
                            ]),
                          ]),
                        ),
                    ]),
                  ),
                ),
                const SizedBox(height: 12),
                FadeSlideIn(
                  delayMs: 100,
                  child: SFCard(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: <Widget>[
                      Text(context.l10n.text('ไฟไปไหน', 'Where the power went'),
                          style: theme.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w800)),
                      const SizedBox(height: 8),
                      for (final (n, wh) in energy)
                        Padding(
                          padding: const EdgeInsets.symmetric(vertical: 4),
                          child: Row(children: <Widget>[
                            SizedBox(width: 100, child: Text(n, overflow: TextOverflow.ellipsis, style: theme.textTheme.bodySmall)),
                            Expanded(
                              child: ClipRRect(
                                borderRadius: BorderRadius.circular(8),
                                child: LinearProgressIndicator(value: wh / maxE, minHeight: 9, color: const Color(0xFFBA7517),
                                    backgroundColor: const Color(0xFFEEF2EF)),
                              ),
                            ),
                            SizedBox(
                              width: 60,
                              child: Text('${wh.toStringAsFixed(1)} Wh', textAlign: TextAlign.right,
                                  style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 12)),
                            ),
                          ]),
                        ),
                    ]),
                  ),
                ),
                const SizedBox(height: 12),
                FadeSlideIn(
                  delayMs: 140,
                  child: SFCard(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: <Widget>[
                      Text(context.l10n.text('น้ำที่ใช้ 7 วัน (ลิตร)', 'Water, last 7 days (L)'),
                          style: theme.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w800)),
                      const SizedBox(height: 8),
                      WaterBars(values: week, unit: context.l10n.text('ลิตร', 'L')),
                    ]),
                  ),
                ),
                const SizedBox(height: 12),
                Text(
                  context.l10n.text(
                    'คำนวณจาก: น้ำ = อัตราไหลของปั๊ม × เวลาเปิด · ไฟ = กำลังไฟอุปกรณ์ × เวลาเปิด (กล่องควบคุมคิด ${boxW.toStringAsFixed(1)} W ตลอดเวลา) · ค่าไฟ ${kTariffBahtPerKwh.toStringAsFixed(2)} บาท/หน่วย · เป็นค่าประมาณ',
                    'Water = pump flow × run time · Power = device watts × run time (box ${boxW.toStringAsFixed(1)} W always) · ${kTariffBahtPerKwh.toStringAsFixed(2)} ฿/kWh · estimates',
                  ),
                  style: theme.textTheme.bodySmall,
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

class _Stat extends StatelessWidget {
  const _Stat(this.icon, this.bg, this.fg, this.label, this.value, this.unit);
  final IconData icon;
  final Color bg, fg;
  final String label, value, unit;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return SFCard(
      padding: const EdgeInsets.all(12),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: <Widget>[
        Container(
          width: 32,
          height: 32,
          decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(11)),
          child: Icon(icon, size: 18, color: fg),
        ),
        const SizedBox(height: 4),
        Text(label, style: theme.textTheme.bodySmall),
        FittedBox(
          fit: BoxFit.scaleDown,
          alignment: Alignment.centerLeft,
          child: Text.rich(TextSpan(children: <InlineSpan>[
            TextSpan(text: value, style: const TextStyle(fontSize: 19, fontWeight: FontWeight.w800)),
            TextSpan(text: ' $unit', style: theme.textTheme.bodySmall),
          ])),
        ),
      ]),
    );
  }
}
