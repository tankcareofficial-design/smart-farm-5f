import 'package:flutter_test/flutter_test.dart';
import 'package:smart_farm/home/friendly_text.dart';

void main() {
  test('แปลงข้อความเทคนิคเป็นภาษาง่าย ๆ และคงเวลาไว้', () {
    expect(
      friendlyEventText('19:59:38  STATE DEGRADED ติดต่อกล่องควบคุมไม่สำเร็จ: TimeoutException after 0:00:35', thai: true),
      '19:59:38  ติดต่อกล่องไม่ได้ กล่องไม่ตอบกลับ',
    );
    expect(friendlyEventText('19:55:37  ROUTE CLOUD (internet)', thai: true), '19:55:37  เชื่อมต่อผ่านอินเทอร์เน็ต');
    expect(friendlyEventText('10:00:00  CONNECT ERROR x', thai: false), '10:00:00  Could not reach the box');
    expect(friendlyEventText('ข้อความอื่น', thai: true), 'ข้อความอื่น');
    expect(friendlyStatusText('เชื่อมต่อไม่สำเร็จ: ... TimeoutException after 0:00:35 ...', thai: true), 'เชื่อมต่อไม่สำเร็จ: กล่องไม่ตอบกลับ');
    expect(friendlyStatusText('พร้อมใช้งาน', thai: true), 'พร้อมใช้งาน');
  });
}
