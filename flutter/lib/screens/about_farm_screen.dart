import '../core/ui/app_icons.dart';
import 'package:flutter/material.dart';

import '../core/app_info.dart';
import '../core/localization/app_localizations.dart';
import '../core/ui/farm_kit.dart';

/// เกี่ยวกับแอป: โลโก้ เวอร์ชัน ผู้พัฒนา และแหล่งข้อมูลที่ใช้
class AboutFarmScreen extends StatelessWidget {
  const AboutFarmScreen({super.key});

  @override
  Widget build(BuildContext context) {
    String t(String th, String en) => context.l10n.text(th, en);
    return SubPage(
      title: t('เกี่ยวกับแอป', 'About'),
      children: [
        Panel(
          padding: const EdgeInsets.fromLTRB(20, 28, 20, 24),
          child: Column(children: [
            Container(
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(34),
                boxShadow: [
                  BoxShadow(color: kLeaf.withValues(alpha: .28), blurRadius: 28, offset: const Offset(0, 12)),
                ],
              ),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(34),
                child: Image.asset('assets/icon/app_icon.png', width: 132, height: 132, fit: BoxFit.cover),
              ),
            ),
            const SizedBox(height: 18),
            ShaderMask(
              shaderCallback: (r) => const LinearGradient(colors: [kForest, kLeafBright]).createShader(r),
              child: const Text('Smart Farm+',
                  style: TextStyle(color: Colors.white, fontSize: 34, fontWeight: FontWeight.w900, letterSpacing: -.5)),
            ),
            const SizedBox(height: 10),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
              decoration: BoxDecoration(color: kLeaf.withValues(alpha: .12), borderRadius: BorderRadius.circular(20)),
              child: Text('${t('เวอร์ชัน', 'Version')} v${AppInfo.version} (${AppInfo.buildNumber})',
                  style: const TextStyle(color: kLeaf, fontWeight: FontWeight.w800)),
            ),
            const SizedBox(height: 12),
            Text(t('แอปคู่ใจสำหรับกล่องควบคุมสวนอัจฉริยะ', 'Companion app for the smart farm controller'),
                textAlign: TextAlign.center, style: TextStyle(color: context.mutedColor)),
          ]),
        ),
        const SizedBox(height: 14),
        Panel(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
          child: Column(children: [
            InfoRow(icon: Icons.apartment_rounded, label: t('ผู้ผลิต', 'Maker'), value: 'ElecBI-CEC'),
            InfoRow(icon: AppIcons.user, label: t('ผู้พัฒนา', 'Developer'), value: 'RTPM'),
            InfoRow(icon: AppIcons.leaf, label: t('ผลิตภัณฑ์', 'Product'), value: 'Smart Farm+ · ESP32-S3'),
            InfoRow(icon: Icons.tag_rounded, label: t('เวอร์ชันแอป', 'App version'),
                value: 'v${AppInfo.version} (${AppInfo.buildNumber}) · ${AppInfo.edition}'),
            const InfoRow(icon: Icons.copyright_rounded, label: '©', value: '2026 ElecBI-CEC', last: true),
          ]),
        ),
        const SizedBox(height: 14),
        Panel(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              const Icon(Icons.handshake_rounded, color: kLeaf),
              const SizedBox(width: 10),
              Text(t('ขอบคุณ', 'Credits'),
                  style: TextStyle(color: context.titleColor, fontSize: 16, fontWeight: FontWeight.w800)),
            ]),
            const SizedBox(height: 8),
            Text(
              t('ข้อมูลพยากรณ์อากาศจาก Open-Meteo.com (CC BY 4.0)\nค่าพืชสำหรับรดน้ำตามหลัก FAO-56\nพัฒนาโดยมี AI ช่วย',
                  'Weather data by Open-Meteo.com (CC BY 4.0)\nCrop water values from FAO-56\nAI-assisted development'),
              style: TextStyle(color: context.mutedColor, height: 1.6),
            ),
          ]),
        ),
      ],
    );
  }
}
