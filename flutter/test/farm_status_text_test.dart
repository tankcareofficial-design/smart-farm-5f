import 'package:flutter_test/flutter_test.dart';
import 'package:smart_farm/home/farm_status_text.dart';

void main() {
  test('offline and emergency take priority', () {
    expect(farmStatusText(thai: true, connected: false, emergency: true).tone, 2);
    expect(farmStatusText(thai: true, connected: false, emergency: false).headline, 'ติดต่อกล่องไม่ได้');
    expect(farmStatusText(thai: true, connected: true, emergency: true).headline, 'หยุดฉุกเฉินอยู่');
  });

  test('plain words for heat and dryness, no jargon', () {
    final s = farmStatusText(thai: true, connected: true, emergency: false, temperature: 33.4, humidity: 45);
    expect(s.headline, 'ฟาร์มปกติ · ร้อน 33° อากาศแห้ง');
    expect(s.headline.contains('VPD'), isFalse);
    expect(farmStatusText(thai: true, connected: true, emergency: false, temperature: 36).tone, 1);
  });

  test('soil probe off is said plainly, after emergency', () {
    final s = farmStatusText(thai: true, connected: true, emergency: false, temperature: 30, soilProbeOpen: true);
    expect(s.headline, 'เซ็นเซอร์ดินหลุด');
    expect(s.detail, contains('งดรดน้ำอัตโนมัติ'));
    expect(farmStatusText(thai: true, connected: true, emergency: true, soilProbeOpen: true).tone, 2);
  });

  test('what is running', () {
    expect(farmStatusText(thai: true, connected: true, emergency: false, temperature: 30, runningNames: ['ปั๊มน้ำ']).detail,
        'เปิดอยู่: ปั๊มน้ำ');
    expect(farmStatusText(thai: true, connected: true, emergency: false, temperature: 30, mistSpraying: true).detail,
        'กำลังพ่นหมอกลดร้อน');
    expect(farmStatusText(thai: true, connected: true, emergency: false).detail, contains('ยังไม่มีเซ็นเซอร์อากาศ'));
  });
}
