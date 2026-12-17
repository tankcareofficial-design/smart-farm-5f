import 'package:shared_preferences/shared_preferences.dart';

/// เก็บรหัสประจำกล่อง (ได้จากการจับคู่ด้วยปุ่ม BOOT) แยกตาม deviceId
class BoxKeyStore {
  static String _name(String deviceId) => 'sf_box_key_$deviceId';

  static Future<String?> read(String deviceId) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final value = prefs.getString(_name(deviceId));
      return (value == null || value.isEmpty) ? null : value;
    } catch (_) {
      return null;
    }
  }

  static Future<void> write(String deviceId, String key) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_name(deviceId), key);
    } catch (_) {}
  }

  static Future<void> clear(String deviceId) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.remove(_name(deviceId));
    } catch (_) {}
  }
}
