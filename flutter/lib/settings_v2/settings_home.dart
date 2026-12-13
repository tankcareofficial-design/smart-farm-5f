import '../core/ui/app_icons.dart';
import 'package:flutter/material.dart';

import '../ai/ai_live_page.dart';
import '../controllers/smart_farm_controller.dart';
import '../core/localization/app_localizations.dart';
import '../core/ui/farm_kit.dart';
import '../pages/farm_log_page.dart';
import '../pages/mist_page.dart';
import '../pages/sensor_lab_page.dart';
import '../screens/devices_screen.dart';
import '../screens/sensor_screen.dart';
import '../stores/device_store.dart';
import '../stores/sensor_store.dart';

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
    String t(String th, String en) => context.l10n.text(th, en);
    return SubPage(
      title: t('สำหรับช่างติดตั้ง', 'For installers'),
      children: <Widget>[
        Text(t('ค่าละเอียดของระบบ ใช้งานปกติไม่ต้องแก้', 'Detailed settings, not needed day to day'),
            style: TextStyle(color: context.mutedColor)),
        SectionTitle(t('อุปกรณ์และเซ็นเซอร์', 'Devices and sensors')),
        MenuGroup(children: <Widget>[
          MenuRow(
            icon: AppIcons.plug,
            color: kLeaf,
            title: t('อุปกรณ์และรีเลย์ 8 ช่อง (แบบเดิม)', 'Devices and 8 relays (classic)'),
            subtitle: t('ตั้งชื่อ ตั้งเวลา เงื่อนไข', 'Names, schedules, conditions'),
            onTap: () => _push(context, DevicesScreen(store: devices, sensorStore: sensors, controller: controller)),
          ),
          MenuRow(
            icon: AppIcons.activity,
            color: kWater,
            title: t('เซ็นเซอร์', 'Sensors'),
            subtitle: t('อุณหภูมิ ความชื้น และค่าที่ใช้ในเงื่อนไข', 'Climate and values used in conditions'),
            onTap: () => _push(context, SensorScreen(store: sensors, controller: controller)),
          ),
          MenuRow(
            icon: Icons.speed_rounded,
            color: kSun,
            title: t('ทดสอบและคาลิเบรตเซ็นเซอร์', 'Test and calibrate sensors'),
            subtitle: t('ดิน ระดับน้ำ แสง แรงดัน พร้อมวิธีต่อสาย', 'Soil, tank, light, voltage, with wiring'),
            last: true,
            onTap: () => _push(context, SensorLabPage(controller: controller)),
          ),
        ]),
        SectionTitle(t('AI และข้อมูล', 'AI and data')),
        MenuGroup(children: <Widget>[
          MenuRow(
            icon: AppIcons.sparkles,
            color: kTeal,
            title: t('AI คิดสด', 'Live AI'),
            subtitle: t('ดูทุกขั้นที่ AI ใช้ตัดสินใจ', 'Every step the AI uses to decide'),
            onTap: () => _push(context, AiLivePage(controller: controller)),
          ),
          MenuRow(
            icon: AppIcons.cloudFog,
            color: kWater,
            title: t('โหมดพ่นหมอก (ค่าละเอียด)', 'Misting (details)'),
            onTap: () => _push(context, MistPage(controller: controller)),
          ),
          MenuRow(
            icon: AppIcons.database,
            color: kSoil,
            title: t('ข้อมูลสำหรับเทรน AI', 'Data for AI training'),
            subtitle: t('จดทุก 10 นาที · ดาวน์โหลด CSV', 'Every 10 min · CSV download'),
            last: true,
            onTap: () => _push(context, FarmLogPage(controller: controller)),
          ),
        ]),
      ],
    );
  }
}
