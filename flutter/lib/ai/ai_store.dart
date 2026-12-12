import 'dart:async';

import 'package:flutter/foundation.dart';

import '../controllers/smart_farm_controller.dart';
import '../services/esp32_http_service.dart';

/// ข้อมูลจากสมอง AI ในกล่อง ใช้ร่วมกันทุกแท็บ (หน้าหลัก แปลงปลูก การใช้น้ำ-ไฟ)
/// ถาม /api/v3/ai ทุก 10 วินาที และ /api/v3/events ทุก 60 วินาที เมื่อเชื่อมต่อกล่องอยู่
class AiStore extends ChangeNotifier {
  AiStore(this.controller);

  final SmartFarmController controller;
  Map<String, dynamic>? ai;
  Map<String, dynamic>? events;

  /// false = กล่องยังไม่มีสมอง AI (เฟิร์มแวร์เก่า)
  bool available = true;
  Timer? _aiTimer, _evTimer;
  bool _busy = false;

  void start() {
    _aiTimer ??= Timer.periodic(const Duration(seconds: 10), (_) => refresh());
    _evTimer ??= Timer.periodic(const Duration(seconds: 60), (_) => refreshEvents());
    refresh();
    refreshEvents();
  }

  Future<void> refresh() async {
    if (_busy || !controller.connected) return;
    _busy = true;
    try {
      ai = await controller.http.getAi();
      available = true;
      notifyListeners();
    } on Esp32HttpException catch (e) {
      if (e.statusCode == 404) {
        available = false;
        notifyListeners();
      }
    } catch (_) {
      // เน็ตสะดุด: ใช้ค่าล่าสุด
    } finally {
      _busy = false;
    }
  }

  Future<void> refreshEvents() async {
    if (!controller.connected) return;
    try {
      events = await controller.http.getRelayEvents(count: 200);
      notifyListeners();
    } catch (_) {}
  }

  List<Map<String, dynamic>> get plots => ((ai?['plots'] as List?) ?? const <Object?>[])
      .whereType<Map>()
      .map((p) => p.cast<String, dynamic>())
      .toList();

  Map<String, dynamic>? get mist => ai?['mist'] is Map ? (ai!['mist'] as Map).cast<String, dynamic>() : null;

  /// แปลงว่างตัวแรกสำหรับเพิ่มใหม่ (null = เต็ม 4 แปลง)
  int? get freePlotIndex {
    for (final p in plots) {
      if (p['enabled'] != true) return (p['i'] as num?)?.toInt();
    }
    return plots.isEmpty ? 0 : null;
  }

  @override
  void dispose() {
    _aiTimer?.cancel();
    _evTimer?.cancel();
    super.dispose();
  }
}
