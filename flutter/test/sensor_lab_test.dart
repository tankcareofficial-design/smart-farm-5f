import 'package:flutter_test/flutter_test.dart';
import 'package:smart_farm/pages/sensor_lab_page.dart';

void main() {
  test('sensorNum formats numbers and dashes for missing values', () {
    expect(sensorNum(12.345, dec: 1, unit: 'V'), '12.3 V');
    expect(sensorNum(55.4, dec: 0), '55');
    expect(sensorNum(null), '-');
    expect(sensorNum('x'), '-');
  });
}
