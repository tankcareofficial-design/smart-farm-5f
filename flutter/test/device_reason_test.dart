import 'package:flutter_test/flutter_test.dart';
import 'package:smart_farm/home/device_reason.dart';

void main() {
  test('box reason codes become plain Thai', () {
    expect(deviceReasonText('soil_moisture=51.0 not < 40.0', thai: true), 'ความชื้นดินตอนนี้ 51 · เริ่มเมื่อต่ำกว่า 40');
    expect(deviceReasonText('temperature=29.5 not > 32.0', thai: false), 'temperature is 29.5 · starts above 32');
    expect(deviceReasonText('sensor_unavailable:soil_moisture', thai: true), contains('ความชื้นดิน'));
    expect(deviceReasonText('paused_by_user', thai: true), contains('30 นาที'));
    expect(deviceReasonText('', thai: true), '');
    expect(deviceReasonText('some_new_code', thai: true), isNot(contains('_')));
    expect(deviceReasonText('กำลังตรวจสอบ', thai: true), 'กำลังตรวจสอบ');
  });

  test('auto-off countdown', () {
    final now = DateTime(2026, 12, 26, 9);
    expect(autoOffText(null, now, thai: true), '');
    expect(autoOffText(now, now, thai: true), '');
    expect(autoOffText(now.add(const Duration(seconds: 40)), now, thai: true), 'ปิดเองใน 40 วินาที');
    expect(autoOffText(now.add(const Duration(minutes: 5)), now, thai: true), 'ปิดเองใน 5 นาที');
    expect(autoOffText(now.add(const Duration(minutes: 90)), now, thai: true), 'ปิดเองใน 1 ชม. 30 นาที');
  });

  test('command errors tell the user what to do', () {
    expect(commandErrorText('สั่งรีเลย์ไม่สำเร็จ: TimeoutException after 0:00:35', thai: true), isNot(contains('Exception')));
    expect(commandErrorText('x (pair_required)', thai: true), contains('BOOT'));
    expect(commandErrorText('Tank is low (water_low). Refill it', thai: true), contains('เติมน้ำ'));
    expect(deviceReasonText('water_low', thai: true), contains('เติมน้ำ'));
  });
}
