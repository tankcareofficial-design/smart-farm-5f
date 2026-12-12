import 'package:flutter_test/flutter_test.dart';
import 'package:smart_farm/graphs/history_math.dart';
import 'package:smart_farm/usage/usage_math.dart';

void main() {
  const day0 = 20434 * 86400; // วันหนึ่งในปี 2025 (epoch ท้องถิ่น)
  const csv = '# smartfarm-log v2\n'
      't,temp_c,hum_pct,soil_pct,vpd_kpa,on1_s,on2_s,on3_s,on4_s,on5_s,on6_s,on7_s,on8_s,emergency,lux,vbus_v,water_pct\n'
      '0,30.0,60.0,,1.2,0,0,0,0,0,0,0,0,0,,,\n'
      '${day0 + 600},30.0,60.0,,1.2,0,120,0,0,0,0,0,0,0,1000,12.1,80\n'
      '${day0 + 1200},32.0,58.0,45.5,1.4,0,60,0,0,0,0,0,0,0,,,\n'
      'broken,row\n';

  test('parses v2 rows and skips header, broken rows and rows without time', () {
    final rows = parseLogCsv(csv);
    expect(rows, hasLength(2));
    expect(rows.first.temp, 30.0);
    expect(rows.first.soil, isNull);
    expect(rows.first.onS[1], 120);
    expect(rows.first.lux, 1000);
    expect(rows.first.water, 80);
    expect(rows.last.soil, 45.5);
  });

  test('bucket averages and stats', () {
    final rows = parseLogCsv(csv);
    final b = bucketAvg(rows, (r) => r.temp, day0, 1800, 2);
    expect(b[0], 31.0);
    expect(b[1], isNull);
    final st = statOf(<double?>[null, 3, 1, 2]);
    expect(st.last, 2);
    expect(st.min, 1);
    expect(st.max, 3);
  });

  test('daily water and power from relay on-seconds', () {
    final rows = parseLogCsv(csv);
    final days = dailyUsageFromLog(rows, <int, ChannelInfo>{2: const ChannelInfo(4, 30)}, day0 + 3600, 2, boxWatts: 0);
    expect(days, hasLength(2));
    expect(days.first.waterL, 0);
    expect(days.last.waterL, closeTo(12, 1e-9)); // 4 ล./นาที × 3 นาที
    expect(days.last.kwh, closeTo(30 * 180 / 3600 / 1000, 1e-12));
    expect(days.last.runMin, closeTo(3, 1e-9));
  });

  test('partial first line is dropped only when reading from the middle', () {
    expect(dropPartialFirstLine('abc\nrow2\n', fromMiddle: true), 'row2\n');
    expect(dropPartialFirstLine('abc\nrow2\n', fromMiddle: false), 'abc\nrow2\n');
  });
}
