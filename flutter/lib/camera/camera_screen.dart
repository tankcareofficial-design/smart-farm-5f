import '../core/ui/app_icons.dart';
import 'package:flutter/material.dart';

import '../core/localization/app_localizations.dart';
import '../core/ui/farm_kit.dart';
import '../core/widgets/sf_card.dart';
import '../core/widgets/sf_motion.dart';

/// แท็บกล้อง (จองที่ไว้ ระบบกล้องจะเพิ่มภายหลัง)
class CameraScreen extends StatelessWidget {
  const CameraScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Scaffold(
          backgroundColor: Colors.transparent,
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 18, 16, 110),
          children: <Widget>[
            PageHeader(
              icon: AppIcons.video,
              title: context.l10n.text('กล้อง', 'Cameras'),
              subtitle: context.l10n.text('ดูแปลงจากที่ไหนก็ได้', 'Watch your plots from anywhere'),
            ),
            const SizedBox(height: 16),
            FadeSlideIn(
              child: SFCard(
                child: Column(children: <Widget>[
                  const SizedBox(height: 8),
                  Container(
                    width: 72,
                    height: 72,
                    decoration: BoxDecoration(color: Theme.of(context).brightness == Brightness.dark ? const Color(0xFF22342B) : const Color(0xFFE8EEEA), borderRadius: BorderRadius.circular(24)),
                    child: Icon(AppIcons.video, size: 36, color: theme.colorScheme.primary),
                  ),
                  const SizedBox(height: 12),
                  Text(context.l10n.text('ยังไม่ได้เพิ่มกล้อง', 'No cameras yet'),
                      style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w800)),
                  const SizedBox(height: 4),
                  Text(
                    context.l10n.text('ระบบกล้องกำลังพัฒนา จะดูแปลงสดได้ และให้ AI ช่วยดูใบพืชที่ผิดปกติ',
                        'Coming soon: live view of your plots and AI leaf checks.'),
                    textAlign: TextAlign.center,
                  ),
                  const SizedBox(height: 8),
                ]),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
