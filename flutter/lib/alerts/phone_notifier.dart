import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';

import 'alert_rules.dart';

/// แสดงการแจ้งเตือนบนมือถือ (แยกเป็น interface ให้เทสต์ได้โดยไม่ต้องมีปลั๊กอิน)
abstract class PhoneNotifier {
  Future<void> show(FarmAlert alert);

  /// true = ได้รับอนุญาตแล้ว
  Future<bool> requestPermission();
  Future<bool> allowed();
}

class LocalPhoneNotifier implements PhoneNotifier {
  final FlutterLocalNotificationsPlugin _plugin = FlutterLocalNotificationsPlugin();
  Future<void>? _ready;

  Future<void> _init() => _ready ??= _plugin.initialize(
        settings: const InitializationSettings(
          android: AndroidInitializationSettings('ic_stat_leaf'),
        ),
      );

  AndroidFlutterLocalNotificationsPlugin? get _android => _plugin
      .resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>();

  @override
  Future<void> show(FarmAlert alert) async {
    try {
      await _init();
      final urgent = alert.kind != AlertKind.hot && alert.kind != AlertKind.soil;
      await _plugin.show(
        id: alert.id,
        title: alert.title,
        body: alert.body,
        notificationDetails: NotificationDetails(
          android: AndroidNotificationDetails(
            urgent ? 'farm_urgent' : 'farm_notice',
            urgent ? 'เรื่องด่วนของฟาร์ม' : 'แจ้งเตือนทั่วไปของฟาร์ม',
            channelDescription: urgent
                ? 'กล่องขาดการติดต่อ หยุดฉุกเฉิน น้ำใกล้หมด'
                : 'ดินแห้ง อากาศร้อน',
            importance: urgent ? Importance.high : Importance.defaultImportance,
            priority: urgent ? Priority.high : Priority.defaultPriority,
            styleInformation: BigTextStyleInformation(alert.body),
          ),
        ),
      );
    } catch (e) {
      if (kDebugMode) debugPrint('notify failed: $e');
    }
  }

  @override
  Future<bool> requestPermission() async {
    try {
      await _init();
      return await _android?.requestNotificationsPermission() ?? false;
    } catch (_) {
      return false;
    }
  }

  @override
  Future<bool> allowed() async {
    try {
      await _init();
      return await _android?.areNotificationsEnabled() ?? false;
    } catch (_) {
      return false;
    }
  }
}
