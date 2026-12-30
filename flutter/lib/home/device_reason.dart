/// แปลงเหตุผลที่กล่องส่งมา (รหัสภาษาอังกฤษ) เป็นประโยคที่คนทั่วไปอ่านเข้าใจ
/// ฟังก์ชันล้วน ทดสอบได้
library;

String _metricName(String m, bool thai) => switch (m) {
  'soil_moisture' => thai ? 'ความชื้นดิน' : 'soil moisture',
  'temperature' => thai ? 'อุณหภูมิ' : 'temperature',
  'humidity' => thai ? 'ความชื้นอากาศ' : 'humidity',
  'water_level' => thai ? 'ระดับน้ำ' : 'water level',
  'light' => thai ? 'แสง' : 'light',
  'voltage' => thai ? 'แรงดันไฟ' : 'voltage',
  _ => thai ? 'ค่าเซ็นเซอร์' : 'sensor value',
};

final RegExp _compare = RegExp(r'^([a-z_]+)=(-?[\d.]+) not (<=?|>=?|between|outside) (-?[\d.]+)$');

String _num(String raw) {
  final v = double.tryParse(raw);
  if (v == null) return raw;
  return v == v.roundToDouble() ? v.toStringAsFixed(0) : v.toStringAsFixed(1);
}

/// คืน '' ถ้าไม่มีอะไรต้องบอกผู้ใช้
String deviceReasonText(String code, {required bool thai}) {
  String t(String th, String en) => thai ? th : en;
  final c = code.trim();
  if (c.isEmpty) return '';
  final m = _compare.firstMatch(c);
  if (m != null) {
    final name = _metricName(m.group(1)!, thai);
    final now = _num(m.group(2)!);
    final want = _num(m.group(4)!);
    return m.group(3)!.startsWith('<')
        ? t('$nameตอนนี้ $now · เริ่มเมื่อต่ำกว่า $want', '$name is $now · starts below $want')
        : t('$nameตอนนี้ $now · เริ่มเมื่อเกิน $want', '$name is $now · starts above $want');
  }
  if (c.startsWith('sensor_unavailable:')) {
    final name = _metricName(c.substring(19), thai);
    return t('อ่าน$nameไม่ได้ ตรวจสายเซ็นเซอร์', 'Cannot read $name; check the sensor wire');
  }
  if (c.startsWith('unsupported_condition:')) {
    return t('กล่องยังไม่รองรับเงื่อนไขนี้ ให้อัปเดตกล่อง', 'Update the box to use this condition');
  }
  return switch (c) {
    'paused_by_user' => t('คุณกดปิดไว้ · กลับมาทำงานเองใน 30 นาที', 'You switched it off · resumes within 30 min'),
    'manual_off_active' => t('คุณกดปิดไว้ · กลับมาทำงานเองใน 5 นาที', 'You switched it off · resumes within 5 min'),
    'water_low' => t('น้ำในถังไม่พอ ตัดปั๊มไว้ก่อน · เติมน้ำแล้วใช้ได้เอง', 'Tank is low; pump is off · refill to use it again'),
    'soil_not_rising' => t('รดแล้วดินไม่ชื้นขึ้น พักไว้ก่อน · ตรวจปั๊ม น้ำ และเซ็นเซอร์ดิน',
        'Soil is not getting wetter; paused · check pump, water and sensor'),
    'outside_time_condition' => t('ยังไม่ถึงเวลาที่ตั้งไว้', 'Outside the set time'),
    'clock_invalid' => t('นาฬิกาของกล่องยังไม่ตรง ต้องต่อเน็ตหรือตั้งเวลา', 'Box clock is not set yet'),
    'cooldown_active' => t('พักเครื่องสั้น ๆ ก่อนทำงานต่อ', 'Short rest before the next run'),
    'emergency_latched' => t('หยุดฉุกเฉินอยู่', 'Emergency stop is on'),
    'rule_disabled' => t('ปิดการใช้งานอุปกรณ์นี้ไว้', 'This device is disabled'),
    'conditions_not_met' => t('รอให้ถึงเงื่อนไขที่ตั้งไว้', 'Waiting for the condition'),
    'relay_busy_higher_priority' => t('ช่องนี้ถูกใช้งานอื่นอยู่', 'Channel is busy'),
    'manual_override' || 'manual_request_conditions_met' || 'automation_conditions_met' => '',
    // ข้อความที่แอปเขียนเองเป็นภาษาไทยอยู่แล้ว
    _ => RegExp(r'[\u0E00-\u0E7F]').hasMatch(c) ? c : t('กำลังรอเงื่อนไข', 'Waiting'),
  };
}

/// "ปิดเองใน 4 นาที" ('' ถ้าไม่มีเวลาปิด)
String autoOffText(DateTime? at, DateTime now, {required bool thai}) {
  if (at == null) return '';
  final s = at.difference(now).inSeconds;
  if (s <= 0) return '';
  if (s < 60) return thai ? 'ปิดเองใน $s วินาที' : 'off in $s s';
  final min = (s / 60).ceil();
  if (min < 60) return thai ? 'ปิดเองใน $min นาที' : 'off in $min min';
  final h = min ~/ 60, m = min % 60;
  if (thai) return m == 0 ? 'ปิดเองใน $h ชม.' : 'ปิดเองใน $h ชม. $m นาที';
  return m == 0 ? 'off in $h h' : 'off in $h h $m min';
}

/// ข้อผิดพลาดตอนสั่งงาน: ตัดส่วนเทคนิคออก เหลือสิ่งที่ผู้ใช้ทำได้
String commandErrorText(String raw, {required bool thai}) {
  String t(String th, String en) => thai ? th : en;
  if (raw.contains('BOOT') || raw.contains('pair_required')) {
    return t('มือถือเครื่องนี้ยังไม่ได้จับคู่กับกล่อง: กดปุ่ม BOOT ที่กล่องหนึ่งครั้ง แล้วลองใหม่ภายใน 2 นาที',
        'Not paired yet: press BOOT on the box once, then retry within 2 minutes');
  }
  if (raw.contains('emergency_latched') || raw.contains('Emergency stop is active')) {
    return t('หยุดฉุกเฉินอยู่ ต้องปลดล็อกก่อนจึงเปิดอุปกรณ์ได้', 'Emergency stop is on. Release it first.');
  }
  if (raw.contains('water_low')) {
    return t('น้ำในถังไม่พอ เติมน้ำก่อนเปิดปั๊ม', 'Tank is low. Refill it before running the pump.');
  }
  if (raw.contains('TimeoutException') || raw.contains('expired')) {
    return t('กล่องไม่ตอบกลับ ตรวจไฟและอินเทอร์เน็ตของกล่อง แล้วลองอีกครั้ง',
        'The box is not answering. Check its power and internet, then retry.');
  }
  if (raw.contains('SocketException') || raw.contains('ClientException') || raw.contains('network')) {
    return t('มือถือต่อกล่องไม่ได้ ตรวจ Wi-Fi หรืออินเทอร์เน็ต', 'No connection to the box. Check Wi-Fi or internet.');
  }
  return raw.isEmpty ? t('สั่งงานไม่สำเร็จ ลองอีกครั้ง', 'Command failed. Try again.') : raw;
}

/// ข้อความผิดพลาดที่คนทั่วไปอ่านรู้เรื่อง ถ้ากล่องไม่ได้บอกเหตุผลใช้ [fallback]
String commandErrorOr(String? raw, String fallback, {required bool thai}) =>
    raw == null || raw.isEmpty ? fallback : commandErrorText(raw, thai: thai);
