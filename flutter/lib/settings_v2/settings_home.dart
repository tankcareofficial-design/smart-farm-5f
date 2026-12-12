import 'package:flutter/material.dart';

import '../ai/ai_live_page.dart';
import '../controllers/smart_farm_controller.dart';
import '../core/app_info.dart';
import '../core/localization/app_localizations.dart';
import '../core/widgets/sf_card.dart';
import '../core/widgets/sf_motion.dart';
import '../pages/farm_log_page.dart';
import '../pages/mist_page.dart';
import '../pages/sensor_lab_page.dart';
import '../screens/account_screen.dart';
import '../screens/devices_screen.dart';
import '../screens/sensor_screen.dart';
import '../screens/settings_screen.dart';
import '../screens/update_screen.dart';
import '../services/box_link.dart';
import '../stores/device_store.dart';
import '../stores/sensor_store.dart';
import '../stores/settings_store.dart';

/// แท็บตั้งค่า: เหลือเท่าที่ใช้บ่อย ส่วนค่าละเอียดอยู่ใน "สำหรับช่างติดตั้ง"
class SettingsHome extends StatelessWidget {
  const SettingsHome({
    super.key,
    required this.settings,
    required this.controller,
    required this.devices,
    required this.sensors,
    this.link,
  });

  final SettingsStore settings;
  final SmartFarmController controller;
  final DeviceStore devices;
  final SensorStore sensors;
  final BoxLink? link;

  void _push(BuildContext context, Widget page) =>
      Navigator.of(context).push<void>(MaterialPageRoute<void>(builder: (_) => page));

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return AnimatedBuilder(
      animation: Listenable.merge(<Listenable>[settings, controller]),
      builder: (context, _) {
        final online = controller.connected;
        final route = controller.viaCloud
            ? context.l10n.text('ผ่านอินเทอร์เน็ต', 'over the internet')
            : context.l10n.text('ผ่าน Wi-Fi บ้าน', 'on home Wi-Fi');
        final boxName = link?.name ?? settings.settings.controllerName;
        return Scaffold(
          body: SafeArea(
            child: ListView(
              padding: const EdgeInsets.fromLTRB(16, 18, 16, 110),
              children: <Widget>[
                Text(context.l10n.text('ตั้งค่า', 'Settings'),
                    style: theme.textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w800)),
                const SizedBox(height: 14),
                FadeSlideIn(
                  child: SFCard(
                    onTap: () => _push(context, const AccountScreen()),
                    child: Row(children: <Widget>[
                      CircleAvatar(
                        radius: 25,
                        backgroundColor: const Color(0xFFDCEFDF),
                        child: Icon(Icons.person_rounded, color: theme.colorScheme.primary),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Text(context.l10n.text('บัญชีของคุณ', 'Your account'),
                            style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w800)),
                      ),
                      const Icon(Icons.chevron_right_rounded),
                    ]),
                  ),
                ),
                _Group(
                  delay: 60,
                  title: context.l10n.text('กล่องควบคุม', 'Control box'),
                  items: <_Item>[
                    _Item(Icons.developer_board_rounded, boxName.isEmpty ? context.l10n.text('กล่องควบคุม', 'Control box') : boxName,
                        online ? context.l10n.text('ออนไลน์ · $route', 'Online · $route') : context.l10n.text('ออฟไลน์', 'Offline'),
                        () => _push(context, SettingsScreen(store: settings, controller: controller, link: link))),
                    _Item(Icons.system_update_rounded, context.l10n.text('อัปเดต', 'Updates'),
                        context.l10n.text('แอปและเฟิร์มแวร์กล่อง', 'App and box firmware'),
                        () => _push(context, UpdateScreen(controllerBaseUrl: settings.settings.controllerBaseUrl))),
                  ],
                ),
                _Group(
                  delay: 110,
                  title: context.l10n.text('แอป', 'App'),
                  items: <_Item>[
                    _Item(Icons.tune_rounded, context.l10n.text('ภาษา ธีม การแจ้งเตือน และอื่นๆ', 'Language, theme, alerts and more'), null,
                        () => _push(context, SettingsScreen(store: settings, controller: controller, link: link))),
                  ],
                ),
                _Group(
                  delay: 160,
                  title: context.l10n.text('ขั้นสูง', 'Advanced'),
                  items: <_Item>[
                    _Item(Icons.build_rounded, context.l10n.text('สำหรับช่างติดตั้ง', 'For installers'),
                        context.l10n.text('ช่องรีเลย์ เซ็นเซอร์ คาลิเบรต ข้อมูล AI', 'Relays, sensors, calibration, AI data'),
                        () => _push(context, InstallerScreen(controller: controller, devices: devices, sensors: sensors))),
                  ],
                ),
                const SizedBox(height: 18),
                Center(child: Text(AppInfo.fullVersion, style: theme.textTheme.bodySmall)),
              ],
            ),
          ),
        );
      },
    );
  }
}

class _Item {
  const _Item(this.icon, this.title, this.sub, this.onTap);
  final IconData icon;
  final String title;
  final String? sub;
  final VoidCallback onTap;
}

class _Group extends StatelessWidget {
  const _Group({required this.title, required this.items, this.delay = 0});
  final String title;
  final List<_Item> items;
  final int delay;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return FadeSlideIn(
      delayMs: delay,
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: <Widget>[
        Padding(
          padding: const EdgeInsets.fromLTRB(6, 18, 0, 6),
          child: Text(title, style: theme.textTheme.labelLarge?.copyWith(color: theme.colorScheme.onSurfaceVariant)),
        ),
        SFCard(
          padding: const EdgeInsets.symmetric(vertical: 4),
          child: Column(children: <Widget>[
            for (final (i, it) in items.indexed) ...<Widget>[
              if (i > 0) const Divider(height: 1, indent: 62),
              ListTile(
                onTap: it.onTap,
                leading: Container(
                  width: 36,
                  height: 36,
                  decoration: BoxDecoration(color: const Color(0xFFEAF3DE), borderRadius: BorderRadius.circular(12)),
                  child: Icon(it.icon, size: 20, color: const Color(0xFF3B6D11)),
                ),
                title: Text(it.title, style: const TextStyle(fontWeight: FontWeight.w700)),
                subtitle: it.sub == null ? null : Text(it.sub!),
                trailing: const Icon(Icons.chevron_right_rounded),
              ),
            ],
          ]),
        ),
      ]),
    );
  }
}

/// สำหรับช่างติดตั้ง: ของละเอียดทั้งหมดรวมไว้ที่เดียว
class InstallerScreen extends StatelessWidget {
  const InstallerScreen({super.key, required this.controller, required this.devices, required this.sensors});
  final SmartFarmController controller;
  final DeviceStore devices;
  final SensorStore sensors;

  void _push(BuildContext context, Widget page) =>
      Navigator.of(context).push<void>(MaterialPageRoute<void>(builder: (_) => page));

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Column(crossAxisAlignment: CrossAxisAlignment.start, children: <Widget>[
          Text(context.l10n.text('สำหรับช่างติดตั้ง', 'For installers'), style: const TextStyle(fontWeight: FontWeight.w800)),
          Text(context.l10n.text('ค่าละเอียด ใช้งานปกติไม่ต้องแก้', 'Detailed settings, not needed day to day'),
              style: Theme.of(context).textTheme.bodySmall),
        ]),
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 6, 16, 32),
        children: <Widget>[
          _Group(
            title: context.l10n.text('อุปกรณ์และเซ็นเซอร์', 'Devices and sensors'),
            items: <_Item>[
              _Item(Icons.electrical_services_rounded, context.l10n.text('อุปกรณ์และรีเลย์ 8 ช่อง', 'Devices and 8 relays'),
                  context.l10n.text('ตั้งชื่อ ตั้งเวลา เงื่อนไข', 'Names, schedules, conditions'),
                  () => _push(context, DevicesScreen(store: devices, sensorStore: sensors, controller: controller))),
              _Item(Icons.sensors_rounded, context.l10n.text('เซ็นเซอร์', 'Sensors'), null,
                  () => _push(context, SensorScreen(store: sensors, controller: controller))),
              _Item(Icons.speed_rounded, context.l10n.text('ทดสอบและคาลิเบรตเซ็นเซอร์', 'Test and calibrate sensors'), null,
                  () => _push(context, SensorLabPage(controller: controller))),
            ],
          ),
          _Group(
            title: context.l10n.text('AI และข้อมูล', 'AI and data'),
            items: <_Item>[
              _Item(Icons.auto_awesome_rounded, context.l10n.text('AI คิดสด และตั้งค่าแปลงละเอียด', 'Live AI and plot details'), null,
                  () => _push(context, AiLivePage(controller: controller))),
              _Item(Icons.cloud_rounded, context.l10n.text('โหมดพ่นหมอก (ค่าละเอียด)', 'Misting (details)'), null,
                  () => _push(context, MistPage(controller: controller))),
              _Item(Icons.insights_rounded, context.l10n.text('ข้อมูลสำหรับเทรน AI', 'Data for AI training'),
                  context.l10n.text('จดทุก 10 นาที · ดาวน์โหลด CSV', 'Every 10 min · CSV download'),
                  () => _push(context, FarmLogPage(controller: controller))),
            ],
          ),
        ],
      ),
    );
  }
}
