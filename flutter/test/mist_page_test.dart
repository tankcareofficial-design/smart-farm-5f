import 'package:flutter_test/flutter_test.dart';
import 'package:smart_farm/pages/mist_page.dart';

void main() {
  test('mistReasonText maps every firmware reason code in both languages', () {
    const codes = [
      'off', 'idle', 'spray_hot_dry', 'spray_done', 'rest', 'hour_cap',
      'lock_sensor', 'lock_rh', 'lock_rain', 'lock_emergency', 'lock_manual',
      'lock_busy', 'out_of_hours', 'lock_water',
    ];
    for (final c in codes) {
      expect(mistReasonText(c, thai: true), isNot(c), reason: c);
      expect(mistReasonText(c, thai: false), isNot(c), reason: c);
    }
    expect(mistReasonText('unknown_code', thai: true), 'unknown_code');
  });
}
