/// ประวัติจากไฟล์บันทึกในกล่อง (แถวละ 10 นาที) สำหรับกราฟย้อนหลัง
/// ฟังก์ชันล้วน ทดสอบได้ — เวลาในไฟล์เป็น "epoch เวลาท้องถิ่น" (นับวินาทีแบบ UTC ของเวลาไทย)
library;

import '../usage/usage_math.dart';

class LogRow {
  const LogRow({
    required this.t,
    this.temp,
    this.hum,
    this.soil,
    this.lux,
    this.water,
    this.onS = const <int>[],
  });

  final int t;
  final double? temp, hum, soil, lux, water;

  /// วินาทีที่แต่ละช่อง (1–8 → index 0–7) เปิดในแถวนี้
  final List<int> onS;
}

double? _num(List<String> c, int i) {
  if (i >= c.length) return null;
  final s = c[i].trim();
  if (s.isEmpty) return null;
  final v = double.tryParse(s);
  return (v == null || v.isNaN) ? null : v;
}

/// แปลง CSV (v1 หรือ v2) เป็นแถว ข้ามหัวตาราง คอมเมนต์ แถวไม่ครบ และแถวที่กล่องยังไม่รู้เวลา (t=0)
List<LogRow> parseLogCsv(String csv) {
  final out = <LogRow>[];
  for (final line in csv.split('\n')) {
    final l = line.trim();
    if (l.isEmpty || l.startsWith('#') || l.startsWith('t,')) continue;
    final c = l.split(',');
    if (c.length < 13) continue;
    final t = int.tryParse(c[0]);
    if (t == null || t < 1700000000) continue;
    out.add(LogRow(
      t: t,
      temp: _num(c, 1),
      hum: _num(c, 2),
      soil: _num(c, 3),
      onS: <int>[for (var i = 5; i < 13; i++) int.tryParse(c[i]) ?? 0],
      lux: _num(c, 14),
      water: _num(c, 16),
    ));
  }
  out.sort((a, b) => a.t.compareTo(b.t));
  return out;
}

/// ตัดแถวแรกที่อาจขาดครึ่ง เมื่ออ่านไฟล์จากกลางไฟล์
String dropPartialFirstLine(String chunk, {required bool fromMiddle}) {
  if (!fromMiddle) return chunk;
  final i = chunk.indexOf('\n');
  return i < 0 ? '' : chunk.substring(i + 1);
}

/// ค่าเฉลี่ยในแต่ละช่วงเวลา [start, start+step) จำนวน [n] ช่วง (null = ไม่มีข้อมูล)
List<double?> bucketAvg(List<LogRow> rows, double? Function(LogRow) pick, int start, int step, int n) {
  final sum = List<double>.filled(n, 0);
  final cnt = List<int>.filled(n, 0);
  for (final r in rows) {
    final v = pick(r);
    if (v == null) continue;
    final i = (r.t - start) ~/ step;
    if (r.t < start || i < 0 || i >= n) continue;
    sum[i] += v;
    cnt[i]++;
  }
  return <double?>[for (var i = 0; i < n; i++) cnt[i] == 0 ? null : sum[i] / cnt[i]];
}

class Stat {
  const Stat(this.last, this.min, this.max);
  final double? last, min, max;
}

Stat statOf(List<double?> v) {
  double? last, mn, mx;
  for (final x in v) {
    if (x == null) continue;
    last = x;
    mn = mn == null || x < mn ? x : mn;
    mx = mx == null || x > mx ? x : mx;
  }
  return Stat(last, mn, mx);
}

bool hasAny(List<double?> v) => v.any((x) => x != null);

class DayUsage {
  const DayUsage(this.waterL, this.kwh, this.runMin);
  final double waterL, kwh, runMin;
  double get baht => kwh * kTariffBahtPerKwh;
}

/// น้ำ/ไฟ/เวลาทำงานรายวัน ย้อนหลัง [days] วันจนถึงวันของ [now] (เก่า → ใหม่)
/// ไฟรวมกล่องควบคุม [boxWatts] เฉพาะช่วงที่มีบันทึก (แถวละ 10 นาที)
List<DayUsage> dailyUsageFromLog(
  List<LogRow> rows,
  Map<int, ChannelInfo> chans,
  int now,
  int days, {
  double boxWatts = 2.5,
  int intervalS = 600,
}) {
  final today = dayOf(now);
  final water = List<double>.filled(days, 0);
  final wh = List<double>.filled(days, 0);
  final run = List<double>.filled(days, 0);
  for (final r in rows) {
    final idx = days - 1 - (today - dayOf(r.t));
    if (idx < 0 || idx >= days) continue;
    wh[idx] += boxWatts * intervalS / 3600;
    for (var i = 0; i < r.onS.length && i < 8; i++) {
      final s = r.onS[i];
      if (s <= 0) continue;
      final info = chans[i + 1] ?? const ChannelInfo(0, 0);
      water[idx] += info.flowLpm * s / 60;
      wh[idx] += info.watts * s / 3600;
      run[idx] += s / 60;
    }
  }
  return <DayUsage>[for (var i = 0; i < days; i++) DayUsage(water[i], wh[i] / 1000, run[i])];
}

/// ช่วงที่เลือกดู
enum HistoryRange { day, week, month }

int rangeSeconds(HistoryRange r) => switch (r) {
      HistoryRange.day => 86400,
      HistoryRange.week => 7 * 86400,
      HistoryRange.month => 30 * 86400,
    };

/// จำนวนช่วงบนกราฟเส้น: 24 ชม. = ทุก 30 นาที, 7 วัน = ทุก 3 ชม., 30 วัน = ทุก 12 ชม.
int rangeStep(HistoryRange r) => switch (r) {
      HistoryRange.day => 1800,
      HistoryRange.week => 3 * 3600,
      HistoryRange.month => 12 * 3600,
    };

/// ไบต์ท้ายไฟล์ที่ต้องอ่าน (แถวละ ~70 ไบต์ + เผื่อ)
int bytesNeeded(HistoryRange r) => (rangeSeconds(r) ~/ 600 + 6) * 72;

/// epoch เวลาท้องถิ่นของเครื่องนี้ (ใช้เมื่อกล่องยังไม่รู้เวลา)
int localEpochNow([DateTime? now]) {
  final d = now ?? DateTime.now();
  return d.millisecondsSinceEpoch ~/ 1000 + d.timeZoneOffset.inSeconds;
}
