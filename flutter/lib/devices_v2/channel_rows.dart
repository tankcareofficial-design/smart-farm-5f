/// รวมทุกอย่างที่ต่อกับรีเลย์เป็นรายการเดียว: อุปกรณ์ 1 ตัว = รีเลย์ 1 ช่อง (1–8)
/// แต่ละตัวทำงานได้แบบเดียว: เปิด-ปิดเอง / ตามเวลา / ตามเงื่อนไข / ให้ AI ช่วย (ไม่บังคับ)
/// ฟังก์ชันล้วน ทดสอบได้
library;

import '../ai/ai_explain.dart';
import '../home/device_reason.dart';
import '../models/output_device.dart';
import '../plots/plot_view.dart';

enum WorkMode { manual, schedule, condition, aiWater, aiMist }

class ChannelRow {
  const ChannelRow({
    required this.channel,
    required this.name,
    required this.mode,
    required this.modeLabel,
    required this.status,
    required this.on,
    this.device,
    this.plot,
    this.tone = AiTone.neutral,
  });

  final int channel; // 1–8 ตรงกับเลขบนบอร์ดรีเลย์
  final String name;
  final WorkMode mode;
  final String modeLabel;
  final String status;
  final bool on;
  final OutputDevice? device; // null = AI ใช้ช่องนี้แต่ยังไม่ได้ตั้งชื่ออุปกรณ์
  final PlotSummary? plot; // มีค่าเมื่อ AI ดูแลช่องนี้
  final AiTone tone;

  bool get isAi => mode == WorkMode.aiWater || mode == WorkMode.aiMist;
}

String _days(OutputDevice d, bool thai) => d.scheduleDaysLabel(english: !thai);

String _metric(String m, bool thai) => switch (m) {
      'temperature' => thai ? 'อุณหภูมิ' : 'Temperature',
      'humidity' => thai ? 'ความชื้นอากาศ' : 'Humidity',
      'soil_moisture' || 'soilMoisture' || 'soil' => thai ? 'ความชื้นดิน' : 'Soil moisture',
      'light' || 'lux' => thai ? 'แสง' : 'Light',
      'water_level' => thai ? 'ระดับน้ำ' : 'Water level',
      'battery' => thai ? 'แบตเตอรี่' : 'Battery',
      'solar' => thai ? 'โซลาร์' : 'Solar',
      'voltage' => thai ? 'แรงดันไฟ' : 'Voltage',
      _ => thai ? 'เซนเซอร์' : 'Sensor',
    };

/// ข้อความสั้นบอกว่าอุปกรณ์ทำงานแบบไหน
String modeText(OutputDevice d, {required bool thai}) {
  switch (d.mode) {
    case OutputControlMode.manual:
      return thai ? 'เปิด-ปิดเอง' : 'By hand';
    case OutputControlMode.schedule:
      return thai
          ? 'ตามเวลา ${d.schedule.startLabel}–${d.schedule.endLabel} · ${_days(d, true)}'
          : 'Timer ${d.schedule.startLabel}–${d.schedule.endLabel} · ${_days(d, false)}';
    case OutputControlMode.automatic:
      final c = d.condition;
      final op = c.operator == '>' ? (thai ? 'เกิน' : 'above') : (thai ? 'ต่ำกว่า' : 'below');
      final v = c.value == c.value.roundToDouble() ? c.value.toStringAsFixed(0) : c.value.toStringAsFixed(1);
      return thai ? 'ตามเงื่อนไข · ${_metric(c.metric, true)}$op $v' : 'Condition · ${_metric(c.metric, false)} $op $v';
  }
}

/// [relayOn] สถานะจริงของรีเลย์ index 0–7 (จากกล่อง)
List<ChannelRow> buildChannelRows({
  required List<OutputDevice> devices,
  required List<PlotSummary> plots,
  required bool Function(int channel) relayOn,
  required bool thai,
  String Function(int channel)? autoOff,
}) {
  String t(String th, String en) => thai ? th : en;
  String statusOf(OutputDevice d, bool on) {
    if (on) {
      final left = autoOff?.call(d.channel) ?? '';
      return left.isEmpty ? t('เปิดอยู่', 'On') : '${t('เปิดอยู่', 'On')} · $left';
    }
    if (d.mode == OutputControlMode.manual) return t('ปิดอยู่', 'Off');
    final why = deviceReasonText(d.waitingReason, thai: thai);
    return why.isEmpty ? t('ปิดอยู่', 'Off') : why;
  }

  final byCh = <int, PlotSummary>{for (final p in plots) if (p.channel >= 1 && p.channel <= 8) p.channel: p};
  final rows = <ChannelRow>[];
  final seen = <int>{};
  for (final d in devices) {
    final ch = d.channel;
    final on = ch >= 1 && ch <= 8 && relayOn(ch);
    final plot = byCh[ch];
    seen.add(ch);
    if (plot != null) {
      final mist = plot.kind == PlotKind.mist;
      rows.add(ChannelRow(
        channel: ch,
        name: d.name,
        mode: mist ? WorkMode.aiMist : WorkMode.aiWater,
        modeLabel: mist ? t('AI พ่นหมอก', 'AI mister') : '${plot.mode} · ${_cropOf(plot.name)}',
        status: plot.status,
        on: on,
        device: d,
        plot: plot,
        tone: plot.tone,
      ));
      continue;
    }
    rows.add(ChannelRow(
      channel: ch,
      name: d.name,
      mode: switch (d.mode) {
        OutputControlMode.manual => WorkMode.manual,
        OutputControlMode.schedule => WorkMode.schedule,
        OutputControlMode.automatic => WorkMode.condition,
      },
      modeLabel: modeText(d, thai: thai),
      status: statusOf(d, on),
      on: on,
      device: d,
      tone: on ? AiTone.active : AiTone.neutral,
    ));
  }
  // AI ใช้ช่องที่ยังไม่มีชื่ออุปกรณ์: แสดงด้วย จะได้ไม่มีอะไรซ่อน
  for (final p in plots) {
    if (seen.contains(p.channel) || p.channel < 1 || p.channel > 8) continue;
    seen.add(p.channel);
    final mist = p.kind == PlotKind.mist;
    rows.add(ChannelRow(
      channel: p.channel,
      name: mist ? t('พ่นหมอก', 'Mister') : p.name,
      mode: mist ? WorkMode.aiMist : WorkMode.aiWater,
      modeLabel: mist ? t('AI พ่นหมอก', 'AI mister') : p.mode,
      status: p.status,
      on: relayOn(p.channel),
      plot: p,
      tone: p.tone,
    ));
  }
  rows.sort((a, b) => a.channel.compareTo(b.channel));
  return rows;
}

String _cropOf(String plotName) {
  final i = plotName.indexOf('·');
  return i < 0 ? plotName : plotName.substring(i + 1).trim();
}

/// ช่องที่ยังว่าง 1–8
List<int> freeChannels(List<ChannelRow> rows) {
  final used = rows.map((r) => r.channel).toSet();
  return <int>[for (var c = 1; c <= 8; c++) if (!used.contains(c)) c];
}
