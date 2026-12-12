/// คำนวณน้ำและไฟจากเหตุการณ์เปิด-ปิดรีเลย์ในกล่อง (ฟังก์ชันล้วน ทดสอบได้)
/// น้ำ = อัตราไหล (ลิตร/นาที) × เวลาเปิด, ไฟ = กำลังไฟ (W) × เวลาเปิด
/// เวลาในกล่องเป็น "epoch ท้องถิ่น" (วินาทีตามนาฬิกาไทย) จึงหารวันด้วย 86400 ได้ตรง
library;

const double kTariffBahtPerKwh = 3.86; // ค่าไฟรายย่อย งวด ม.ค.–เม.ย. 2570 (กกพ.)

class RelayEvent {
  const RelayEvent({required this.start, required this.durS, required this.channel, required this.source});
  final int start;
  final int durS;
  final int channel; // 1–8
  final String source; // ai | mist | schedule | manual
  int get end => start + durS;
}

class ChannelInfo {
  const ChannelInfo(this.flowLpm, this.watts);
  final double flowLpm;
  final double watts;
}

class UsageTotals {
  const UsageTotals({required this.waterL, required this.wh, required this.boxWh, required this.byChannelWh,
      required this.byChannelL, required this.events});
  final double waterL;
  final double wh; // รวมกล่อง
  final double boxWh;
  final Map<int, double> byChannelWh;
  final Map<int, double> byChannelL;
  final List<RelayEvent> events;
  double get kwh => wh / 1000;
  double get baht => kwh * kTariffBahtPerKwh;
}

List<RelayEvent> parseEvents(Map<String, dynamic>? json) {
  final list = (json?['events'] as List?) ?? const <Object?>[];
  return <RelayEvent>[
    for (final e in list.whereType<Map>())
      RelayEvent(
        start: (e['t'] as num?)?.toInt() ?? 0,
        durS: (e['dur'] as num?)?.toInt() ?? 0,
        channel: (e['ch'] as num?)?.toInt() ?? 0,
        source: '${e['src'] ?? 'manual'}',
      ),
  ];
}

Map<int, ChannelInfo> parseChannels(Map<String, dynamic>? json) {
  final list = (json?['channels'] as List?) ?? const <Object?>[];
  return <int, ChannelInfo>{
    for (final c in list.whereType<Map>())
      (c['ch'] as num?)?.toInt() ?? 0: ChannelInfo(
        (c['flowLpm'] as num?)?.toDouble() ?? 0,
        (c['watts'] as num?)?.toDouble() ?? 0,
      ),
  };
}

int dayOf(int localEpoch) => localEpoch ~/ 86400;

/// ใช้น้ำ-ไฟของวัน day (นับจาก epoch ท้องถิ่น) ถึงเวลา nowLocal
UsageTotals usageForDay(List<RelayEvent> events, Map<int, ChannelInfo> ch, int day, int nowLocal,
    {double boxWatts = 2.5}) {
  final todays = events.where((e) => e.start > 0 && dayOf(e.start) == day).toList()
    ..sort((a, b) => a.start.compareTo(b.start));
  final wh = <int, double>{}, l = <int, double>{};
  for (final e in todays) {
    final info = ch[e.channel] ?? const ChannelInfo(0, 0);
    wh[e.channel] = (wh[e.channel] ?? 0) + info.watts * e.durS / 3600;
    l[e.channel] = (l[e.channel] ?? 0) + info.flowLpm * e.durS / 60;
  }
  final dayStart = day * 86400;
  final secs = dayOf(nowLocal) == day ? (nowLocal - dayStart).clamp(0, 86400) : 86400;
  final boxWh = boxWatts * secs / 3600;
  final relayWh = wh.values.fold<double>(0, (a, b) => a + b);
  return UsageTotals(
    waterL: l.values.fold<double>(0, (a, b) => a + b),
    wh: relayWh + boxWh,
    boxWh: boxWh,
    byChannelWh: wh,
    byChannelL: l,
    events: todays,
  );
}

/// น้ำต่อวันย้อนหลัง n วัน (เก่าสุดก่อน) เฉพาะช่องที่ระบุ (null = ทุกช่อง)
List<double> dailyWater(List<RelayEvent> events, Map<int, ChannelInfo> ch, int nowLocal, int n, {int? channel}) {
  final today = dayOf(nowLocal);
  final out = List<double>.filled(n, 0);
  for (final e in events) {
    if (channel != null && e.channel != channel) continue;
    final idx = n - 1 - (today - dayOf(e.start));
    if (idx < 0 || idx >= n) continue;
    out[idx] += (ch[e.channel]?.flowLpm ?? 0) * e.durS / 60;
  }
  return out;
}
