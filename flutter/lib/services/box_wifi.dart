import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// ผลการให้แอปต่อ Wi-Fi ของกล่องเอง
enum BoxWifiResult {
  /// ต่อสำเร็จแล้ว
  joined,

  /// ผู้ใช้กดยกเลิก หรือไม่พบกล่องใน 60 วินาที
  cancelled,

  /// เครื่องนี้ต่อเองไม่ได้ (Android ต่ำกว่า 10 หรือไม่ใช่ Android) ให้ใช้วิธีมือ
  unsupported,

  failed,
}

abstract class BoxWifi {
  Future<BoxWifiResult> join();

  /// คืนโทรศัพท์ให้กลับไปใช้ Wi-Fi/เน็ตตามปกติ
  Future<void> leave();
}

/// Android: WifiNetworkSpecifier ผ่าน MethodChannel
class PlatformBoxWifi implements BoxWifi {
  static const _ch = MethodChannel('smartfarm/boxwifi');
  static const prefix = 'SmartFarm-';
  static const password = 'smartfarm123';

  bool get _android =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

  @override
  Future<BoxWifiResult> join() async {
    if (!_android) return BoxWifiResult.unsupported;
    try {
      final r = await _ch.invokeMethod<String>('join', {
        'prefix': prefix,
        'password': password,
      });
      return switch (r) {
        'joined' => BoxWifiResult.joined,
        'cancelled' => BoxWifiResult.cancelled,
        'unsupported' => BoxWifiResult.unsupported,
        _ => BoxWifiResult.failed,
      };
    } on MissingPluginException {
      return BoxWifiResult.unsupported;
    } catch (_) {
      return BoxWifiResult.failed;
    }
  }

  @override
  Future<void> leave() async {
    if (!_android) return;
    try {
      await _ch.invokeMethod<bool>('leave');
    } catch (_) {
      // ไม่มีอะไรต้องคืน
    }
  }
}
