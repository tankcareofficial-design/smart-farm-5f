import 'package:flutter_test/flutter_test.dart';
import 'package:smart_farm/usage/usage_math.dart';

void main() {
  const day = 20434; // วันหนึ่ง
  final t0 = day * 86400;
  final json = <String, dynamic>{
    'channels': [
      {'ch': 1, 'flowLpm': 4.0, 'watts': 30.0},
      {'ch': 8, 'flowLpm': 0.5, 'watts': 48.0},
    ],
    'events': [
      {'t': t0 + 7 * 3600, 'dur': 360, 'ch': 1, 'src': 'ai'},
      {'t': t0 + 11 * 3600, 'dur': 45, 'ch': 8, 'src': 'mist'},
      {'t': t0 - 3600, 'dur': 600, 'ch': 1, 'src': 'manual'}, // เมื่อวาน
    ],
  };

  test('water and energy for today', () {
    final ev = parseEvents(json);
    final ch = parseChannels(json);
    final u = usageForDay(ev, ch, day, t0 + 12 * 3600);
    expect(u.events, hasLength(2));
    expect(u.waterL, closeTo(24 + 0.375, 1e-6)); // 6 นาที × 4 + 0.75 นาที × 0.5
    expect(u.byChannelWh[1], closeTo(3.0, 1e-6)); // 30 W × 0.1 ชม.
    expect(u.byChannelWh[8], closeTo(0.6, 1e-6)); // 48 W × 45 วิ
    expect(u.boxWh, closeTo(30.0, 1e-6)); // 2.5 W × 12 ชม.
    expect(u.baht, closeTo((33.6 / 1000) * kTariffBahtPerKwh, 1e-9));
  });

  test('daily water history per channel', () {
    final ev = parseEvents(json);
    final ch = parseChannels(json);
    final d = dailyWater(ev, ch, t0 + 100, 7, channel: 1);
    expect(d.last, closeTo(24, 1e-6));
    expect(d[5], closeTo(40, 1e-6)); // เมื่อวาน 10 นาที × 4
  });
}
