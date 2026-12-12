/// สรุปแปลงปลูกจากข้อมูลสมอง AI ในกล่อง (ฟังก์ชันล้วน ทดสอบได้)
/// แปลงรดน้ำ = แปลงของ BrainController (สูงสุด 4) ; โรงเรือน = โหมดพ่นหมอก (ถ้าเปิดอยู่)
library;

import '../ai/ai_explain.dart';

enum PlotKind { water, mist }

class PlotSummary {
  const PlotSummary({
    required this.kind,
    required this.index,
    required this.name,
    required this.meta,
    required this.status,
    required this.mode,
    required this.tone,
    this.soilPct,
    this.channel = 0,
  });

  final PlotKind kind;
  final int index; // แปลง 0–3 (พ่นหมอก = -1)
  final String name;
  final String meta;
  final String status;
  final String mode; // AI ดูแล / แนะนำอย่างเดียว
  final AiTone tone;
  final double? soilPct;
  final int channel; // 1–8
}

List<PlotSummary> plotSummaries(Map<String, dynamic>? ai, {required bool thai}) {
  String t(String th, String en) => thai ? th : en;
  if (ai == null) return const <PlotSummary>[];
  final out = <PlotSummary>[];
  final soil = (ai['env'] is Map) ? ((ai['env'] as Map)['soil'] as num?)?.toDouble() : null;
  for (final raw in ((ai['plots'] as List?) ?? const <Object?>[]).whereType<Map>()) {
    final p = raw.cast<String, dynamic>();
    final v = explainPlot(ai, p, thai: thai);
    if (v == null) continue;
    final i = (p['i'] as num?)?.toInt() ?? 0;
    final ch = (p['channel'] as num?)?.toInt() ?? 1;
    final area = (p['areaM2'] as num?)?.toDouble() ?? 1;
    out.add(PlotSummary(
      kind: PlotKind.water,
      index: i,
      name: t('แปลง ${i + 1} · ${cropName(p['crop'] as String?, thai: true)}', 'Plot ${i + 1} · ${cropName(p['crop'] as String?, thai: false)}'),
      meta: '${area < 0.5 ? t('กระถาง', 'Pot') : t('แปลงดิน', 'Bed')} · ${t('ปั๊มช่อง', 'pump ch')} $ch',
      status: v.decision,
      mode: p['act'] == true ? t('AI ดูแล', 'AI runs it') : t('แนะนำอย่างเดียว', 'Suggest only'),
      tone: v.tone,
      soilPct: soil,
      channel: ch,
    ));
  }
  final mist = ai['mist'] is Map ? (ai['mist'] as Map).cast<String, dynamic>() : null;
  if (mist != null && mist['enabled'] == true) {
    final spraying = mist['spraying'] == true;
    out.add(PlotSummary(
      kind: PlotKind.mist,
      index: -1,
      name: t('โรงเรือน · พ่นหมอก', 'Greenhouse · misting'),
      meta: t('พ่นหมอก · ช่อง ${mist['channel']}', 'Mister · ch ${mist['channel']}'),
      status: spraying ? t('กำลังพ่นหมอก', 'Misting now') : t('รออากาศร้อนและแห้ง', 'Waiting for hot, dry air'),
      mode: t('AI ดูแล', 'AI runs it'),
      tone: spraying ? AiTone.active : AiTone.good,
      channel: (mist['channel'] as num?)?.toInt() ?? 8,
    ));
  }
  return out;
}

/// "ต้องรดเมื่อดินต่ำกว่า X%" จากจุดต้องรดของพืช (depletion p) — ดิน % = 1 - depletion
int? waterBelowPct(Map<String, dynamic> plot) {
  final p = (plot['pAdj'] as num?)?.toDouble();
  return p == null ? null : ((1 - p) * 100).round();
}
