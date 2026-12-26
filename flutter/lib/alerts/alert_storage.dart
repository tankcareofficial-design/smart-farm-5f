import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import 'alert_rules.dart';

/// เก็บค่าตั้งและความจำของการเตือน ใช้ร่วมกันทั้งตอนเปิดแอปและงานเบื้องหลัง
/// (SharedPreferencesAsync ไม่มีแคช จึงเห็นค่าล่าสุดข้าม isolate)
class AlertStorage {
  static const _prefsKey = 'alerts.prefs.v1';
  static const _memoryKey = 'alerts.memory.v1';
  static const _askedKey = 'alerts.permissionAsked';
  // คีย์เดียวกับ SettingsRepository
  static const _enabledKey = 'settings.notifications';
  static const _languageKey = 'settings.language';

  SharedPreferencesAsync? _store;
  SharedPreferencesAsync get _p => _store ??= SharedPreferencesAsync();

  Map<String, dynamic> _map(String? raw) {
    if (raw == null) return <String, dynamic>{};
    try {
      final v = jsonDecode(raw);
      return v is Map ? Map<String, dynamic>.from(v) : <String, dynamic>{};
    } catch (_) {
      return <String, dynamic>{};
    }
  }

  Future<AlertPrefs> loadPrefs() async => AlertPrefs.fromJson(
        _map(await _p.getString(_prefsKey)),
        enabled: await _p.getBool(_enabledKey) ?? true,
      );

  Future<void> savePrefs(AlertPrefs prefs) => _p.setString(_prefsKey, jsonEncode(prefs.toJson()));

  Future<bool> thai() async => await _p.getString(_languageKey) != 'en';

  Future<Map<String, int>> loadMemory() async => <String, int>{
        for (final e in _map(await _p.getString(_memoryKey)).entries)
          if (e.value is num) e.key: (e.value as num).toInt(),
      };

  Future<void> saveMemory(Map<String, int> memory) => _p.setString(_memoryKey, jsonEncode(memory));

  /// ถามสิทธิ์อัตโนมัติครั้งเดียว ครั้งต่อไปผู้ใช้กดเองที่หน้าการแจ้งเตือน
  Future<bool> takeFirstAsk() async {
    if (await _p.getBool(_askedKey) ?? false) return false;
    await _p.setBool(_askedKey, true);
    return true;
  }
}
