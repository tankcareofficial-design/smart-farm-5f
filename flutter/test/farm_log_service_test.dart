import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:smart_farm/services/esp32_http_service.dart';
import 'package:smart_farm/services/farm_log_service.dart';

const _hdr =
    '# smartfarm-log v1\nt,temp_c,hum_pct,soil_pct,vpd_kpa,on1_s,on2_s,on3_s,on4_s,on5_s,on6_s,on7_s,on8_s,emergency\n';

/// กล่องจำลอง: ส่งไฟล์ทีละ [chunk] ไบต์
MockClient _box({required String cur, String old = '', int chunk = 40}) {
  return MockClient((r) async {
    final p = r.url.path;
    if (p == '/api/v3/log/info') {
      return http.Response(
        jsonEncode({
          'ok': true,
          'bytes': cur.length,
          'oldBytes': old.length,
          'intervalSec': 600,
          'error': '',
        }),
        200,
      );
    }
    if (p == '/api/v3/log/chunk') {
      final file = int.parse(r.url.queryParameters['file']!);
      final offset = int.parse(r.url.queryParameters['offset']!);
      final src = file == 1 ? old : cur;
      if (src.isEmpty) {
        return http.Response('{"error":"no_log","message":"No log file yet."}', 404);
      }
      final end = (offset + chunk).clamp(0, src.length);
      final data = src.substring(offset, end);
      return http.Response(
        jsonEncode({
          'ok': true,
          'data': data,
          'next': end,
          'total': src.length,
          'eof': end >= src.length,
        }),
        200,
      );
    }
    return http.Response('{"error":"nf"}', 404);
  });
}

FarmLogService _svc(MockClient c) =>
    FarmLogService(Esp32HttpService(baseUrl: 'http://box', client: c));

void main() {
  final rows = List.generate(
    20,
    (i) => '${1765400000 + i * 600},30.$i,70.0,,1.27,0,0,0,0,0,0,0,0,0',
  ).join('\n');

  test('downloads the whole file in chunks, in order', () async {
    final cur = '$_hdr$rows\n';
    var last = 0;
    final csv = await _svc(_box(cur: cur)).download(progress: (d, t) => last = d);
    expect(csv, cur);
    expect(last, cur.length);
  });

  test('old + current are joined with a single header', () async {
    final old = '${_hdr}1,1,1,,,0,0,0,0,0,0,0,0,0\n';
    final cur = '$_hdr$rows\n';
    final csv = await _svc(_box(cur: cur, old: old)).download();
    expect(csv, '$old$rows\n');
    expect('t,temp_c'.allMatches(csv).length, 1);
  });

  test('no data yet -> empty string, not an error', () async {
    expect(await _svc(_box(cur: '')).download(), '');
  });

  test('info estimates days', () async {
    final info = await _svc(_box(cur: 'x' * (55 * 144))).info();
    expect(info.available, isTrue);
    expect(info.approxDays, closeTo(1.0, 0.01));
  });

  test('stripHeader keeps data rows only', () {
    expect(FarmLogService.stripHeader('${_hdr}a\nb\n'), 'a\nb\n');
  });
}
