import '../core/ui/app_icons.dart';
import 'package:flutter/material.dart';

import '../core/localization/app_localizations.dart';
import '../core/widgets/sf_card.dart';
import 'ai_explain.dart';
import 'ai_live_page.dart';

/// การ์ด AI บนหน้าหลัก: ประโยคเดียวว่า AI กำลังคิด/ทำอะไร แตะเพื่อดูการคิดทั้งหมด
class AiHomeCard extends StatefulWidget {
  const AiHomeCard({super.key, required this.ai, required this.available, required this.onOpen});

  final Map<String, dynamic>? ai;

  /// false = กล่องยังไม่มีสมอง AI (เฟิร์มแวร์เก่า) หรือยังติดต่อไม่ได้
  final bool available;
  final VoidCallback onOpen;

  @override
  State<AiHomeCard> createState() => _AiHomeCardState();
}

class _AiHomeCardState extends State<AiHomeCard> with SingleTickerProviderStateMixin {
  late final AnimationController _pulse =
      AnimationController(vsync: this, duration: const Duration(milliseconds: 1600))..repeat(reverse: true);

  @override
  void dispose() {
    _pulse.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final thai = Localizations.localeOf(context).languageCode == 'th';
    final theme = Theme.of(context);
    final at = (widget.ai?['at'] as num?)?.toInt() ?? 0;
    final text = widget.available
        ? aiHeadline(widget.ai, thai: thai)
        : context.l10n.text('อัปเดตเฟิร์มแวร์กล่องเพื่อเปิดใช้ AI', 'Update the box firmware to enable the AI');
    return SFCard(
      onTap: widget.onOpen,
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: <Widget>[
        Row(children: <Widget>[
          Container(
            width: 40,
            height: 40,
            decoration: BoxDecoration(color: kAiBg, borderRadius: BorderRadius.circular(13)),
            child: const Icon(AppIcons.sparkles, color: kAiFg),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: <Widget>[
              Text(context.l10n.text('AI ผู้ช่วยฟาร์ม', 'Farm AI'),
                  style: theme.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w800)),
              Row(children: <Widget>[
                FadeTransition(
                  opacity: Tween<double>(begin: .3, end: 1).animate(_pulse),
                  child: Container(
                    width: 6,
                    height: 6,
                    decoration: const BoxDecoration(color: Color(0xFF1D9E75), shape: BoxShape.circle),
                  ),
                ),
                const SizedBox(width: 5),
                Text(
                  context.l10n.text('คิดอยู่ในกล่อง · ${hhmmFromLocalEpoch(at)}', 'Thinking in the box · ${hhmmFromLocalEpoch(at)}'),
                  style: theme.textTheme.bodySmall?.copyWith(color: kAiFg),
                ),
              ]),
            ]),
          ),
          Text(context.l10n.text('ดูการคิด', 'See why'),
              style: theme.textTheme.labelLarge?.copyWith(color: kAiFg, fontWeight: FontWeight.w700)),
          const Icon(AppIcons.chevronRight, color: kAiFg, size: 18),
        ]),
        const SizedBox(height: 10),
        AnimatedSwitcher(
          duration: const Duration(milliseconds: 300),
          child: Text(text,
              key: ValueKey<String>(text),
              style: theme.textTheme.bodyLarge?.copyWith(fontWeight: FontWeight.w600, height: 1.45)),
        ),
      ]),
    );
  }
}
