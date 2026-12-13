import '../core/ui/app_icons.dart';
import 'package:flutter/material.dart';

import '../ai/ai_live_page.dart';
import '../core/localization/app_localizations.dart';
import '../core/widgets/sf_card.dart';
import 'plot_view.dart';

/// แปลงแบบย่อบนหน้าหลัก (แตะไปแท็บแปลงปลูก)
class HomePlotsPreview extends StatelessWidget {
  const HomePlotsPreview({super.key, required this.plots, required this.onOpen});
  final List<PlotSummary> plots;
  final VoidCallback onOpen;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    if (plots.isEmpty) {
      return SFCard(
        onTap: onOpen,
        child: Row(children: <Widget>[
          Container(
            width: 44,
            height: 44,
            decoration: BoxDecoration(color: const Color(0xFFEAF3DE), borderRadius: BorderRadius.circular(15)),
            child: const Icon(AppIcons.plus, color: Color(0xFF3B6D11)),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: <Widget>[
              Text(context.l10n.text('เพิ่มแปลงแรก', 'Add your first plot'), style: const TextStyle(fontWeight: FontWeight.w800)),
              Text(context.l10n.text('บอกว่าปลูกอะไร แล้วให้ AI ดูแลน้ำให้', 'Tell it what you grow and let the AI water it'),
                  style: theme.textTheme.bodySmall),
            ]),
          ),
          const Icon(AppIcons.chevronRight),
        ]),
      );
    }
    return SFCard(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Column(children: <Widget>[
        for (final (i, p) in plots.indexed) ...<Widget>[
          if (i > 0) const Divider(height: 1, indent: 14, endIndent: 14),
          InkWell(
            onTap: onOpen,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
              child: Row(children: <Widget>[
                Container(
                  width: 44,
                  height: 44,
                  decoration: BoxDecoration(
                    color: p.kind == PlotKind.mist ? kAiBg : const Color(0xFFEAF3DE),
                    borderRadius: BorderRadius.circular(15),
                  ),
                  child: Icon(p.kind == PlotKind.mist ? AppIcons.cloud : Icons.spa_rounded,
                      color: p.kind == PlotKind.mist ? kAiFg : const Color(0xFF3B6D11)),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: <Widget>[
                    Text(p.name, style: const TextStyle(fontWeight: FontWeight.w800)),
                    Text(
                      p.soilPct == null ? p.status : '${context.l10n.text('ดิน', 'Soil')} ${p.soilPct!.round()}% · ${p.status}',
                      style: theme.textTheme.bodySmall,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ]),
                ),
                Builder(builder: (context) {
                  final (bg, fg) = aiToneColors(p.tone);
                  return Container(
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                    decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(12)),
                    child: Text(p.mode, style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700, color: fg)),
                  );
                }),
              ]),
            ),
          ),
        ],
      ]),
    );
  }
}
