import 'package:flutter/material.dart';

import '../core/localization/app_localizations.dart';
import '../core/ui/farm_kit.dart';
import '../stores/settings_store.dart';

/// การแจ้งเตือน: สวิตช์หลัก และรายการเรื่องที่ระบบจะเตือน
class NotificationSettingsPage extends StatelessWidget {
  const NotificationSettingsPage({super.key, required this.store});

  final SettingsStore store;

  @override
  Widget build(BuildContext context) {
    String t(String th, String en) => context.l10n.text(th, en);
    return ListenableBuilder(
      listenable: store,
      builder: (context, _) {
        final on = store.settings.notificationsEnabled;
        return SubPage(
          title: t('การแจ้งเตือน', 'Notifications'),
          children: [
            Panel(
              child: Row(children: [
                Container(
                  width: 48,
                  height: 48,
                  decoration: BoxDecoration(
                    color: kWater.withValues(alpha: .13),
                    borderRadius: BorderRadius.circular(15),
                  ),
                  child: const Icon(Icons.notifications_active_rounded, color: kWater),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(t('เตือนในมือถือ', 'Phone alerts'),
                        style: TextStyle(color: context.titleColor, fontSize: 16, fontWeight: FontWeight.w800)),
                    Text(on ? t('เปิดอยู่', 'On') : t('ปิดอยู่', 'Off'),
                        style: TextStyle(color: on ? kLeaf : context.mutedColor, fontWeight: FontWeight.w700)),
                  ]),
                ),
                Switch.adaptive(
                  key: const Key('notify_master'),
                  value: on,
                  onChanged: store.setNotificationsEnabled,
                ),
              ]),
            ),
            SectionTitle(t('เรื่องที่จะเตือน', 'What you will be told')),
            MenuGroup(children: [
              MenuRow(
                icon: Icons.cloud_off_rounded,
                color: kRose,
                title: t('กล่องควบคุมขาดการติดต่อ', 'Control box went offline'),
                subtitle: t('ไฟดับ หรือ Wi-Fi บ้านหลุด', 'Power cut or home Wi-Fi lost'),
                trailing: const SizedBox.shrink(),
              ),
              MenuRow(
                icon: Icons.power_settings_new_rounded,
                color: kRose,
                title: t('หยุดฉุกเฉิน', 'Emergency stop'),
                subtitle: t('มีคนกดหยุดทุกอย่าง', 'Someone stopped everything'),
                trailing: const SizedBox.shrink(),
              ),
              MenuRow(
                icon: Icons.water_rounded,
                color: kWater,
                title: t('น้ำในถังใกล้หมด', 'Water tank almost empty'),
                subtitle: t('ต่ำกว่าที่ตั้งไว้ในโหมดพ่นหมอก', 'Below the mister minimum'),
                trailing: const SizedBox.shrink(),
              ),
              MenuRow(
                icon: Icons.grass_rounded,
                color: kSoil,
                title: t('ดินแห้งแต่ AI ยังไม่ได้รด', 'Soil dry but not watered'),
                subtitle: t('เช่น แปลงที่ตั้งเป็น "แนะนำอย่างเดียว"', 'e.g. plots set to "suggest only"'),
                trailing: const SizedBox.shrink(),
                last: true,
              ),
            ]),
            const SizedBox(height: 12),
            Text(
              t('ตอนนี้แอปจำค่าเปิด/ปิดไว้แล้ว ส่วนการส่งแจ้งเตือนเข้ามือถือจริงจะเปิดใช้ในการอัปเดตรอบถัดไป',
                  'The on/off choice is saved. Real phone alerts arrive in the next update.'),
              style: TextStyle(color: context.mutedColor, fontSize: 12.5, height: 1.5),
            ),
          ],
        );
      },
    );
  }
}
