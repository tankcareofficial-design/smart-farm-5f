/// ประโยคสถานะฟาร์มประโยคเดียว อ่านเข้าใจได้โดยไม่ต้องรู้ศัพท์ช่าง
/// (ฟังก์ชันล้วน ไม่ผูก UI ทดสอบได้)
class FarmStatusText {
  const FarmStatusText({required this.headline, required this.detail, required this.tone});

  final String headline;
  final String detail;

  /// 0 = ปกติ, 1 = ควรดู, 2 = ต้องแก้
  final int tone;
}

FarmStatusText farmStatusText({
  required bool thai,
  required bool connected,
  required bool emergency,
  double? temperature,
  double? humidity,
  List<String> runningNames = const <String>[],
  bool mistSpraying = false,
  bool soilProbeOpen = false,
}) {
  String t(String th, String en) => thai ? th : en;
  if (!connected) {
    return FarmStatusText(
      headline: t('ติดต่อกล่องไม่ได้', 'Cannot reach the box'),
      detail: t('ตรวจว่ากล่องเปิดอยู่และมีอินเทอร์เน็ต แล้วรอสักครู่',
          'Check the box is powered and online, then wait a moment.'),
      tone: 2,
    );
  }
  if (emergency) {
    return FarmStatusText(
      headline: t('หยุดฉุกเฉินอยู่', 'Emergency stop is on'),
      detail: t('อุปกรณ์ทุกตัวปิดอยู่ กดปุ่มปลดล็อกเมื่อพร้อม', 'All devices are off. Release when ready.'),
      tone: 2,
    );
  }
  if (soilProbeOpen) {
    return FarmStatusText(
      headline: t('เซ็นเซอร์ดินหลุด', 'Soil probe is disconnected'),
      detail: t('งดรดน้ำอัตโนมัติไว้ก่อน เสียบโพรบลงดินและตรวจสาย',
          'Automatic watering is paused. Push the probe into the soil and check its wire.'),
      tone: 1,
    );
  }
  final parts = <String>[];
  var tone = 0;
  if (temperature != null) {
    final c = temperature.round();
    if (temperature >= 35) {
      parts.add(t('ร้อนจัด $c°', 'Very hot $c°'));
      tone = 1;
    } else if (temperature >= 32) {
      parts.add(t('ร้อน $c°', 'Hot $c°'));
    } else {
      parts.add('$c°');
    }
  }
  if (humidity != null) {
    if (humidity >= 85) {
      parts.add(t('ชื้นมาก', 'Very humid'));
    } else if (humidity < 50) {
      parts.add(t('อากาศแห้ง', 'Dry air'));
    }
  }
  final headline = temperature == null
      ? t('ฟาร์มพร้อมใช้งาน', 'Farm is ready')
      : t('ฟาร์มปกติ · ${parts.join(' ')}', 'Farm normal · ${parts.join(' ')}');
  final String detail;
  if (mistSpraying) {
    detail = t('กำลังพ่นหมอกลดร้อน', 'Misting to cool down');
  } else if (runningNames.isEmpty) {
    detail = t('อุปกรณ์ปิดอยู่ทั้งหมด', 'All devices are off');
  } else {
    detail = t('เปิดอยู่: ${runningNames.join(', ')}', 'On: ${runningNames.join(', ')}');
  }
  return FarmStatusText(
    headline: temperature == null && humidity == null
        ? t('ฟาร์มพร้อมใช้งาน', 'Farm is ready')
        : headline,
    detail: temperature == null && humidity == null
        ? '$detail${t(' · ยังไม่มีเซ็นเซอร์อากาศ', ' · no air sensor yet')}'
        : detail,
    tone: tone,
  );
}
