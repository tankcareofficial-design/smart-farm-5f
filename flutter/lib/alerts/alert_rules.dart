/// ตัดสินใจว่าควรเตือนเรื่องอะไร (ฟังก์ชันล้วน ไม่ผูก Firebase/มือถือ ทดสอบได้)
///
/// หลักการ: เตือนครั้งเดียวต่อเหตุการณ์ ไม่เตือนรัว
///  - เตือนเมื่อเข้าสู่สภาพผิดปกติ และเตือนซ้ำได้อีกครั้งหลัง [AlertPrefs.repeatAfter]
///  - ต้องดีขึ้นพ้นระยะกันแกว่งก่อน จึงถือว่าหาย (ค่าแกว่งแถวเส้นไม่ทำให้เตือนซ้ำ)
library;

import '../services/cloud_farm_service.dart';

enum AlertKind { offline, emergency, water, soil, hot, soilSensor }

class AlertPrefs {
  const AlertPrefs({
    this.enabled = true,
    this.off = const <AlertKind>{},
    this.waterMin = 15,
    this.soilMin = 25,
    this.tempMax = 38,
  });

  final bool enabled;

  /// เรื่องที่ผู้ใช้ปิดไว้
  final Set<AlertKind> off;
  final double waterMin;
  final double soilMin;
  final double tempMax;

  /// ค่าดินต้องหายต่อเนื่องเท่านี้ก่อน กันช่วงกล่องรีสตาร์ต
  static const Duration soilLostAfter = Duration(minutes: 5);

  static const Duration repeatAfter = Duration(hours: 6);

  /// กล่องส่งสัญญาณทุก 1 นาที รอ 10 นาทีก่อนเตือน กันเน็ตสะดุดสั้น ๆ
  static const Duration offlineAfter = Duration(minutes: 10);

  bool wants(AlertKind k) => enabled && !off.contains(k);

  AlertPrefs copyWith({bool? enabled, Set<AlertKind>? off, double? waterMin, double? soilMin, double? tempMax}) =>
      AlertPrefs(
        enabled: enabled ?? this.enabled,
        off: off ?? this.off,
        waterMin: waterMin ?? this.waterMin,
        soilMin: soilMin ?? this.soilMin,
        tempMax: tempMax ?? this.tempMax,
      );

  Map<String, Object?> toJson() => <String, Object?>{
        'off': off.map((k) => k.name).toList(),
        'waterMin': waterMin,
        'soilMin': soilMin,
        'tempMax': tempMax,
      };

  factory AlertPrefs.fromJson(Map<String, dynamic> j, {required bool enabled}) {
    double n(Object? v, double d, double lo, double hi) => v is num ? v.toDouble().clamp(lo, hi) : d;
    final names = (j['off'] as List? ?? const <Object?>[]).map((e) => '$e').toSet();
    return AlertPrefs(
      enabled: enabled,
      off: AlertKind.values.where((k) => names.contains(k.name)).toSet(),
      waterMin: n(j['waterMin'], 15, 5, 60),
      soilMin: n(j['soilMin'], 25, 5, 70),
      tempMax: n(j['tempMax'], 38, 28, 50),
    );
  }
}

/// ข้อความที่จะแสดงบนมือถือ
class FarmAlert {
  const FarmAlert({required this.id, required this.kind, required this.title, required this.body});

  /// รหัสคงที่ต่อกล่อง+เรื่อง: เตือนใหม่ทับอันเก่า ไม่กองเป็นแถว
  final int id;
  final AlertKind kind;
  final String title;
  final String body;
}

class AlertOutcome {
  const AlertOutcome(this.alerts, this.memory);
  final List<FarmAlert> alerts;

  /// "กล่อง|เรื่อง" -> เวลาที่เตือนล่าสุด (มิลลิวินาที) มีอยู่ = ยังผิดปกติ
  final Map<String, int> memory;
}

int alertId(String boxId, AlertKind kind) {
  // แฮชคงที่ข้ามการเปิดแอป (String.hashCode ไม่รับประกัน)
  var h = 17;
  for (final u in '$boxId|${kind.name}'.codeUnits) {
    h = (h * 31 + u) & 0x3FFFFFFF;
  }
  return h;
}

String _soilSeen(String id) => '$id|soilSeen';
String _soilLost(String id) => '$id|soilLost';

/// [thai] ภาษาของข้อความ
AlertOutcome evaluateAlerts({
  required List<CloudDevice> boxes,
  required AlertPrefs prefs,
  required Map<String, int> memory,
  required DateTime now,
  required bool thai,
}) {
  String t(String th, String en) => thai ? th : en;
  final next = <String, int>{};
  final out = <FarmAlert>[];

  void check(CloudDevice b, AlertKind kind, {required bool? bad, required bool? good, required String title, required String body}) {
    final key = '${b.id}|${kind.name}';
    final last = memory[key];
    if (bad == null) {
      // ไม่มีข้อมูล: คงสถานะเดิมไว้ ไม่เตือนและไม่ถือว่าหาย
      if (last != null) next[key] = last;
      return;
    }
    if (bad) {
      final due = last == null || now.millisecondsSinceEpoch - last >= AlertPrefs.repeatAfter.inMilliseconds;
      if (due && prefs.wants(kind)) {
        out.add(FarmAlert(id: alertId(b.id, kind), kind: kind, title: title, body: body));
        next[key] = now.millisecondsSinceEpoch;
      } else if (last != null) {
        next[key] = last;
      }
      return;
    }
    if (last != null && good != true) next[key] = last; // ยังไม่พ้นระยะกันแกว่ง
  }

  for (final b in boxes) {
    final seen = b.lastSeen;
    if (seen == null) continue; // เพิ่งเพิ่มกล่อง ยังไม่เคยส่งข้อมูล
    final gone = now.difference(seen) >= AlertPrefs.offlineAfter;
    final wasOffline = memory.containsKey('${b.id}|${AlertKind.offline.name}');
    check(
      b,
      AlertKind.offline,
      bad: gone,
      good: !gone,
      title: t('กล่อง "${b.name}" ขาดการติดต่อ', '"${b.name}" is offline'),
      body: t('ไม่ได้รับสัญญาณตั้งแต่ ${_hm(seen)} น. ตรวจไฟและ Wi-Fi ที่กล่อง (ตารางเวลาในกล่องยังทำงานเองได้ถ้ามีไฟ)',
          'No signal since ${_hm(seen)}. Check power and Wi-Fi. Schedules keep running if the box has power.'),
    );
    if (!gone && wasOffline && prefs.wants(AlertKind.offline)) {
      out.add(FarmAlert(
        id: alertId(b.id, AlertKind.offline),
        kind: AlertKind.offline,
        title: t('กล่อง "${b.name}" กลับมาแล้ว', '"${b.name}" is back online'),
        body: t('เชื่อมต่อได้ตามปกติ', 'Connected again.'),
      ));
    }
    if (gone) {
      // ค่าที่เหลือเป็นค่าเก่า ไม่เอามาตัดสิน
      for (final k in AlertKind.values) {
        final key = '${b.id}|${k.name}';
        if (k != AlertKind.offline && memory[key] != null) next[key] = memory[key]!;
      }
      for (final k in <String>[_soilSeen(b.id), _soilLost(b.id)]) {
        if (memory[k] != null) next[k] = memory[k]!;
      }
      continue;
    }
    // เคยอ่านค่าดินได้แล้วหายไป = สาย/โพรบหลุด เตือนครั้งเดียวต่อเหตุการณ์
    if (b.soil != null) {
      next[_soilSeen(b.id)] = 1;
    } else if (memory[_soilSeen(b.id)] != null) {
      final since = memory[_soilLost(b.id)] ?? now.millisecondsSinceEpoch;
      if (now.millisecondsSinceEpoch - since < AlertPrefs.soilLostAfter.inMilliseconds) {
        next[_soilSeen(b.id)] = 1;
        next[_soilLost(b.id)] = since;
      } else if (prefs.wants(AlertKind.soilSensor)) {
        out.add(FarmAlert(
          id: alertId(b.id, AlertKind.soilSensor),
          kind: AlertKind.soilSensor,
          title: t('อ่านค่าความชื้นดินไม่ได้', 'Soil sensor stopped reading'),
          body: t('"${b.name}" งดรดน้ำอัตโนมัติไว้ก่อน ตรวจสายและเสียบโพรบลงดิน',
              '"${b.name}" paused automatic watering. Check the wire and push the probe into the soil.'),
        ));
      }
    }
    check(
      b,
      AlertKind.emergency,
      bad: b.emergency,
      good: !b.emergency,
      title: t('หยุดฉุกเฉินที่ "${b.name}"', 'Emergency stop at "${b.name}"'),
      body: t('อุปกรณ์ทุกตัวถูกปิด เปิดแอปเพื่อปลดล็อกเมื่อพร้อม', 'Everything is off. Open the app to release it.'),
    );
    final water = b.water;
    check(
      b,
      AlertKind.water,
      bad: water == null ? null : water < prefs.waterMin,
      good: water == null ? null : water >= prefs.waterMin + 5,
      title: t('น้ำในถังใกล้หมด', 'Water tank is low'),
      body: t('"${b.name}" เหลือน้ำ ${water?.round()}% เติมน้ำก่อนปั๊มเดินแห้ง', '"${b.name}" has ${water?.round()}% left. Refill it before the pump runs dry.'),
    );
    final soil = b.soil;
    check(
      b,
      AlertKind.soil,
      bad: soil == null ? null : soil < prefs.soilMin,
      good: soil == null ? null : soil >= prefs.soilMin + 5,
      title: t('ดินแห้งมาก', 'Soil is very dry'),
      body: t('"${b.name}" ความชื้นดิน ${soil?.round()}% ตรวจว่าปั๊มรดน้ำทำงานหรือไม่', '"${b.name}" soil is at ${soil?.round()}%. Check the watering pump.'),
    );
    final temp = b.temp;
    check(
      b,
      AlertKind.hot,
      bad: temp == null ? null : temp >= prefs.tempMax,
      good: temp == null ? null : temp <= prefs.tempMax - 1,
      title: t('อากาศร้อนจัด', 'Very hot'),
      body: t('"${b.name}" ${temp?.toStringAsFixed(1)}°C ตรวจพัดลมหรือพ่นหมอก', '"${b.name}" is at ${temp?.toStringAsFixed(1)}°C. Check fans or misting.'),
    );
  }
  return AlertOutcome(out, next);
}

String _hm(DateTime d) {
  final l = d.toLocal();
  return '${l.hour.toString().padLeft(2, '0')}:${l.minute.toString().padLeft(2, '0')}';
}
