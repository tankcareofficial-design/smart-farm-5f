import 'dart:ui';

import 'package:firebase_auth/firebase_auth.dart' as fb;
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/widgets.dart';
import 'package:workmanager/workmanager.dart';

import '../services/firebase_cloud_farm_service.dart';
import 'alert_service.dart';
import 'alert_storage.dart';
import 'phone_notifier.dart';

const String _taskName = 'farm-alert-check';

/// Android เรียกฟังก์ชันนี้เป็นระยะแม้ปิดแอปอยู่ (isolate แยก ต้องเตรียมทุกอย่างใหม่)
@pragma('vm:entry-point')
void alertBackgroundMain() {
  Workmanager().executeTask((task, inputData) async {
    try {
      WidgetsFlutterBinding.ensureInitialized();
      DartPluginRegistrant.ensureInitialized();
      final storage = AlertStorage();
      if (!(await storage.loadPrefs()).enabled) return true;
      if (Firebase.apps.isEmpty) await Firebase.initializeApp();
      // การเข้าสู่ระบบถูกจำไว้ในเครื่อง รออ่านกลับมาครั้งแรก
      final user = await fb.FirebaseAuth.instance
          .authStateChanges()
          .first
          .timeout(const Duration(seconds: 10));
      if (user == null) return true;
      final boxes = await FirebaseCloudFarmService().fetchMine(user.uid);
      await runAlertCheck(
        boxes: boxes,
        storage: storage,
        notifier: LocalPhoneNotifier(),
        now: DateTime.now(),
      );
    } catch (_) {
      // เน็ตไม่พร้อม: รอรอบถัดไป (ไม่ลองซ้ำรัว ประหยัดแบต)
    }
    return true;
  });
}

/// ลงทะเบียนงานเบื้องหลัง (เรียกตอนเปิดแอป ซ้ำได้)
Future<void> registerAlertBackground() async {
  try {
    await Workmanager().initialize(alertBackgroundMain);
    await Workmanager().registerPeriodicTask(
      _taskName,
      _taskName,
      frequency: const Duration(minutes: 15),
      constraints: Constraints(networkType: NetworkType.connected),
      existingWorkPolicy: ExistingPeriodicWorkPolicy.keep,
    );
  } catch (_) {
    // เครื่องที่ไม่รองรับ: ยังเตือนได้ตอนเปิดแอปอยู่
  }
}
