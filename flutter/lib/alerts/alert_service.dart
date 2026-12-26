import 'dart:async';

import 'package:flutter/foundation.dart';

import '../services/auth_service.dart';
import '../services/cloud_farm_service.dart';
import 'alert_rules.dart';
import 'alert_storage.dart';
import 'phone_notifier.dart';

/// เฝ้าดูกล่องทุกตัวของบัญชีระหว่างที่แอปยังทำงาน (ทันที)
/// ตอนปิดแอปใช้งานเบื้องหลังใน alert_background.dart (ประมาณทุก 15 นาที ตามที่ Android อนุญาต)
class AlertService {
  AlertService({
    required this.auth,
    required this.cloud,
    required this.notifier,
    AlertStorage? storage,
    DateTime Function()? clock,
    this.recheck = const Duration(minutes: 1),
  })  : storage = storage ?? AlertStorage(),
        _clock = clock ?? DateTime.now;

  final AuthService auth;
  final CloudFarmService cloud;
  final PhoneNotifier notifier;
  final AlertStorage storage;
  final Duration recheck;
  final DateTime Function() _clock;

  StreamSubscription<List<CloudDevice>>? _sub;
  Timer? _timer;
  String? _uid;
  List<CloudDevice> _last = const <CloudDevice>[];
  bool _busy = false;

  void start() {
    auth.addListener(_onAuth);
    _onAuth();
  }

  void _onAuth() {
    final uid = auth.available ? auth.user?.uid : null;
    if (uid == _uid) return;
    _uid = uid;
    unawaited(_sub?.cancel());
    _sub = null;
    _timer?.cancel();
    _timer = null;
    _last = const <CloudDevice>[];
    if (uid == null) return;
    _sub = cloud.watchMine(uid).listen(
      (boxes) {
        _last = boxes;
        unawaited(check());
      },
      onError: (Object _) {}, // ออฟไลน์/สิทธิ์: รอบหน้าลองใหม่เอง
    );
    // กล่องที่เงียบไปจะไม่มีข้อมูลใหม่เข้ามา ต้องเช็กตามเวลาเอง
    _timer = Timer.periodic(recheck, (_) => unawaited(check()));
    unawaited(_firstAsk());
  }

  Future<void> _firstAsk() async {
    try {
      if ((await storage.loadPrefs()).enabled && await storage.takeFirstAsk()) {
        await notifier.requestPermission();
      }
    } catch (_) {}
  }

  @visibleForTesting
  Future<void> check() async {
    if (_busy || _last.isEmpty) return;
    _busy = true;
    try {
      await runAlertCheck(boxes: _last, storage: storage, notifier: notifier, now: _clock());
    } catch (_) {
      // การเตือนพลาดต้องไม่กระทบการใช้งานแอป
    } finally {
      _busy = false;
    }
  }

  void dispose() {
    auth.removeListener(_onAuth);
    unawaited(_sub?.cancel());
    _timer?.cancel();
  }
}

/// ใช้ร่วมกันทั้งในแอปและงานเบื้องหลัง
Future<void> runAlertCheck({
  required List<CloudDevice> boxes,
  required AlertStorage storage,
  required PhoneNotifier notifier,
  required DateTime now,
}) async {
  final prefs = await storage.loadPrefs();
  if (!prefs.enabled) return;
  final memory = await storage.loadMemory();
  final result = evaluateAlerts(
    boxes: boxes,
    prefs: prefs,
    memory: memory,
    now: now,
    thai: await storage.thai(),
  );
  // จำก่อนแล้วค่อยแสดง: งานสองฝั่งชนกันจะไม่เตือนซ้ำ
  if (!mapEquals(memory, result.memory)) await storage.saveMemory(result.memory);
  for (final a in result.alerts) {
    await notifier.show(a);
  }
}
