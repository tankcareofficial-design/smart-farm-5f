import 'package:flutter/material.dart';

import '../ai/ai_explain.dart';
import '../ai/ai_live_page.dart';
import '../ai/ai_store.dart';
import '../controllers/smart_farm_controller.dart';
import '../core/localization/app_localizations.dart';
import '../core/widgets/sf_card.dart';
import '../core/widgets/sf_motion.dart';
import '../pages/mist_page.dart';
import '../stores/device_store.dart';
import '../usage/usage_math.dart';
import '../usage/usage_screen.dart';
import 'add_plot_wizard.dart';
import 'plot_detail_screen.dart';
import 'plot_view.dart';

/// แท็บ "แปลงปลูก": แต่ละแปลง = พืช + ตัวให้น้ำ + สิ่งที่ AI กำลังทำ
class PlotsScreen extends StatelessWidget {
  const PlotsScreen({super.key, required this.ai, required this.store, required this.controller});

  final AiStore ai;
  final DeviceStore store;
  final SmartFarmController controller;

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: Listenable.merge(<Listenable>[ai, store]),
      builder: (context, _) {
        final thai = Localizations.localeOf(context).languageCode == 'th';
        final plots = plotSummaries(ai.ai, thai: thai);
        final aiCount = plots.where((p) => p.mode == context.l10n.text('AI ดูแล', 'AI runs it')).length;
        final now = (ai.ai?['at'] as num?)?.toInt() ?? 0;
        final usage = usageForDay(parseEvents(ai.events), parseChannels(ai.events), dayOf(now), now,
            boxWatts: (ai.events?['boxWatts'] as num?)?.toDouble() ?? 2.5);
        final decisions = ((ai.ai?['history'] as List?) ?? const <Object?>[])
            .whereType<Map>()
            .where((h) => now > 0 && dayOf((h['t'] as num?)?.toInt() ?? 0) == dayOf(now))
            .length;
        final theme = Theme.of(context);
        return Scaffold(
          body: SafeArea(
            child: RefreshIndicator(
              onRefresh: () async {
                await ai.refresh();
                await ai.refreshEvents();
              },
              child: ListView(
                physics: const AlwaysScrollableScrollPhysics(),
                padding: const EdgeInsets.fromLTRB(16, 18, 16, 110),
                children: <Widget>[
                  FadeSlideIn(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: <Widget>[
                      Text(context.l10n.text('แปลงปลูก', 'Plots'),
                          style: theme.textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w800)),
                      Text(
                        context.l10n.text('${plots.length} แปลง · AI ดูแลให้ $aiCount แปลง', '${plots.length} plots · AI runs $aiCount'),
                        style: theme.textTheme.bodyMedium?.copyWith(color: theme.colorScheme.onSurfaceVariant),
                      ),
                    ]),
                  ),
                  const SizedBox(height: 14),
                  FadeSlideIn(
                    delayMs: 40,
                    child: Row(children: <Widget>[
                      Expanded(
                        child: _Stat(
                          label: context.l10n.text('ใช้น้ำวันนี้', 'Water today'),
                          value: context.l10n.text('${usage.waterL.round()} ลิตร', '${usage.waterL.round()} L'),
                          sub: context.l10n.text('ค่าไฟ ${usage.baht.toStringAsFixed(2)} บาท', 'Power ฿${usage.baht.toStringAsFixed(2)}'),
                          onTap: () => Navigator.of(context).push<void>(
                            MaterialPageRoute<void>(builder: (_) => UsageScreen(ai: ai, store: store)),
                          ),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: _Stat(
                          label: context.l10n.text('AI ตัดสินใจวันนี้', 'AI decisions today'),
                          value: context.l10n.text('$decisions ครั้ง', '$decisions'),
                          sub: context.l10n.text('แตะเพื่อดูการคิด', 'Tap to see why'),
                          onTap: () => Navigator.of(context).push<void>(
                            MaterialPageRoute<void>(builder: (_) => AiLivePage(controller: controller)),
                          ),
                        ),
                      ),
                    ]),
                  ),
                  const SizedBox(height: 12),
                  if (!ai.available)
                    SFCard(
                      child: Text(context.l10n.text('อัปเดตเฟิร์มแวร์กล่องเพื่อใช้แปลงปลูกและ AI', 'Update the box firmware to use plots and the AI')),
                    ),
                  for (final (i, p) in plots.indexed) ...<Widget>[
                    FadeSlideIn(delayMs: 80 + i * 50, child: _PlotCard(plot: p, ai: ai, store: store, controller: controller)),
                    const SizedBox(height: 12),
                  ],
                  FadeSlideIn(
                    delayMs: 120 + plots.length * 50,
                    child: _AddPlotButton(
                      onTap: () async {
                        await Navigator.of(context).push<bool>(
                          MaterialPageRoute<bool>(
                            fullscreenDialog: true,
                            builder: (_) => AddPlotWizard(ai: ai, store: store, controller: controller),
                          ),
                        );
                        await ai.refresh();
                      },
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}

class _Stat extends StatelessWidget {
  const _Stat({required this.label, required this.value, required this.sub, required this.onTap});
  final String label, value, sub;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return SFCard(
      onTap: onTap,
      padding: const EdgeInsets.all(14),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: <Widget>[
        Text(label, style: theme.textTheme.bodySmall),
        Text(value, style: theme.textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w800)),
        Text(sub, style: theme.textTheme.bodySmall),
      ]),
    );
  }
}

class _PlotCard extends StatelessWidget {
  const _PlotCard({required this.plot, required this.ai, required this.store, required this.controller});
  final PlotSummary plot;
  final AiStore ai;
  final DeviceStore store;
  final SmartFarmController controller;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final mist = plot.kind == PlotKind.mist;
    final iconBg = mist ? kAiBg : const Color(0xFFEAF3DE);
    final iconFg = mist ? kAiFg : const Color(0xFF3B6D11);
    final (_, toneFg) = aiToneColors(plot.tone);
    final aiRuns = plot.mode == context.l10n.text('AI ดูแล', 'AI runs it');
    return SFCard(
      onTap: () => Navigator.of(context).push<void>(
        MaterialPageRoute<void>(
          builder: (_) => mist
              ? MistPage(controller: controller)
              : PlotDetailScreen(ai: ai, store: store, controller: controller, index: plot.index),
        ),
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: <Widget>[
        Row(children: <Widget>[
          Container(
            width: 50,
            height: 50,
            decoration: BoxDecoration(color: iconBg, borderRadius: BorderRadius.circular(17)),
            child: Icon(mist ? Icons.cloud_rounded : Icons.spa_rounded, color: iconFg, size: 27),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: <Widget>[
              Text(plot.name, style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w800)),
              Text(plot.meta, style: theme.textTheme.bodySmall),
            ]),
          ),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
            decoration: BoxDecoration(
              color: aiRuns ? kAiBg : const Color(0xFFEFEFEF),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Text(plot.mode,
                style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700, color: aiRuns ? kAiFg : const Color(0xFF444444))),
          ),
        ]),
        if (plot.soilPct != null) ...<Widget>[
          const SizedBox(height: 10),
          Row(children: <Widget>[
            SizedBox(width: 78, child: Text(context.l10n.text('ความชื้นดิน', 'Soil'), style: theme.textTheme.bodySmall)),
            Expanded(
              child: ClipRRect(
                borderRadius: BorderRadius.circular(8),
                child: TweenAnimationBuilder<double>(
                  tween: Tween<double>(begin: 0, end: (plot.soilPct! / 100).clamp(0.0, 1.0)),
                  duration: const Duration(milliseconds: 700),
                  curve: Curves.easeOutCubic,
                  builder: (context, v, _) => LinearProgressIndicator(
                    value: v,
                    minHeight: 8,
                    color: const Color(0xFF639922),
                    backgroundColor: const Color(0xFFEEF2EF),
                  ),
                ),
              ),
            ),
            SizedBox(
              width: 42,
              child: Text('${plot.soilPct!.round()}%',
                  textAlign: TextAlign.right, style: theme.textTheme.bodyMedium?.copyWith(fontWeight: FontWeight.w800)),
            ),
          ]),
        ],
        const SizedBox(height: 10),
        const Divider(height: 1),
        const SizedBox(height: 10),
        Row(children: <Widget>[
          const Icon(Icons.auto_awesome_rounded, size: 16, color: kAiFg),
          const SizedBox(width: 7),
          Expanded(child: Text(plot.status, style: theme.textTheme.bodyMedium?.copyWith(color: toneFg, fontWeight: FontWeight.w600))),
          const Icon(Icons.chevron_right_rounded, size: 20),
        ]),
      ]),
    );
  }
}

class _AddPlotButton extends StatelessWidget {
  const _AddPlotButton({required this.onTap});
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return InkWell(
      key: const Key('add-plot'),
      borderRadius: BorderRadius.circular(22),
      onTap: onTap,
      child: Container(
        height: 60,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(22),
          border: Border.all(color: cs.outline.withValues(alpha: .5), width: 1.5),
        ),
        child: Row(mainAxisAlignment: MainAxisAlignment.center, children: <Widget>[
          Icon(Icons.add_rounded, color: cs.primary),
          const SizedBox(width: 8),
          Text(context.l10n.text('เพิ่มแปลงปลูก', 'Add a plot'),
              style: TextStyle(color: cs.primary, fontWeight: FontWeight.w800, fontSize: 15)),
        ]),
      ),
    );
  }
}
