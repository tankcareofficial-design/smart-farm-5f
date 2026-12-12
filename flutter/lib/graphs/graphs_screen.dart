import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../ai/ai_store.dart';
import '../controllers/smart_farm_controller.dart';
import '../core/localization/app_localizations.dart';
import '../core/widgets/sf_card.dart';
import '../core/widgets/sf_motion.dart';
import '../stores/device_store.dart';
import '../usage/usage_math.dart';
import '../usage/usage_screen.dart';
import 'history_math.dart';
import 'mini_charts.dart';

/// แท็บ "กราฟ": สภาพแวดล้อมย้อนหลัง และน้ำ-ไฟที่ใช้ จากบันทึกในกล่อง (ทุก 10 นาที)
class GraphsScreen extends StatefulWidget {
  const GraphsScreen({super.key, required this.controller, required this.ai, required this.store});

  final SmartFarmController controller;
  final AiStore ai;
  final DeviceStore store;

  @override
  State<GraphsScreen> createState() => GraphsScreenState();
}

class GraphsScreenState extends State<GraphsScreen> {
  int _view = 0; // 0 = สภาพแวดล้อม, 1 = น้ำ-ไฟ
  HistoryRange _range = HistoryRange.day;
  List<LogRow> _rows = const <LogRow>[];
  HistoryRange? _loaded;
  bool _loading = false;
  double? _progress;
  String? _error;
  int _rawRows = 0;

  String _t(String th, String en) => context.l10n.text(th, en);

  /// เรียกเมื่อผู้ใช้เปิดแท็บนี้ (โหลดครั้งแรก)
  void onShown() {
    if (_loaded == null && !_loading) unawaited(_load());
  }

  Future<String> _readTail(int file, int size, int need, void Function(int) tick) async {
    final http = widget.controller.http;
    final start = math.max(0, size - need);
    final out = StringBuffer();
    var offset = start;
    while (offset < size) {
      final j = await http.getLogChunk(file: file, offset: offset);
      final data = (j['data'] as String?) ?? '';
      out.write(data);
      tick(data.length);
      final next = (j['next'] as num?)?.toInt() ?? offset + data.length;
      if (j['eof'] == true || data.isEmpty || next <= offset) break;
      offset = next;
    }
    return dropPartialFirstLine(out.toString(), fromMiddle: start > 0);
  }

  Future<void> _load({bool force = false}) async {
    if (_loading) return;
    final want = _range;
    if (!force && _loaded != null && _loaded!.index >= want.index) return;
    if (!widget.controller.connected) {
      setState(() => _error = _t('ติดต่อกล่องไม่ได้ ดึงกราฟไม่ได้ตอนนี้', 'Cannot reach the box right now'));
      return;
    }
    setState(() {
      _loading = true;
      _error = null;
      _progress = 0;
    });
    try {
      final info = await widget.controller.http.getLogInfo();
      final cur = (info['bytes'] as num?)?.toInt() ?? 0;
      final old = (info['oldBytes'] as num?)?.toInt() ?? 0;
      final need = bytesNeeded(want);
      final total = math.max(1, math.min(need, cur + old));
      var done = 0;
      void tick(int n) {
        done += n;
        if (mounted) setState(() => _progress = (done / total).clamp(0.0, 1.0));
      }

      var text = '';
      if (cur < need && old > 0) text = await _readTail(1, old, need - cur, tick);
      if (cur > 0) text += await _readTail(0, cur, need, tick);
      final rows = parseLogCsv(text);
      if (!mounted) return;
      setState(() {
        _rows = rows;
        _rawRows = '\n'.allMatches(text).length;
        _loaded = want;
      });
    } catch (_) {
      if (mounted) {
        setState(() => _error = _t('โหลดข้อมูลจากกล่องไม่สำเร็จ ลองดึงลงเพื่อโหลดใหม่',
            'Could not load data from the box. Pull down to retry.'));
      }
    } finally {
      if (mounted) {
        setState(() {
          _loading = false;
          _progress = null;
        });
      }
    }
  }

  int get _now {
    final at = (widget.ai.ai?['at'] as num?)?.toInt() ?? 0;
    if (at > 0) return at;
    if (_rows.isNotEmpty) return math.max(_rows.last.t, localEpochNow());
    return localEpochNow();
  }

  String _hm(int t) {
    final d = DateTime.fromMillisecondsSinceEpoch(t * 1000, isUtc: true);
    return '${d.hour.toString().padLeft(2, '0')}:${d.minute.toString().padLeft(2, '0')}';
  }

  String _dm(int t) {
    final d = DateTime.fromMillisecondsSinceEpoch(t * 1000, isUtc: true);
    return '${d.day}/${d.month}';
  }

  List<String> _xLabels(int start, int end) {
    final mid = (start + end) ~/ 2;
    if (_range == HistoryRange.day) return <String>[_hm(start), _hm(mid), _t('ตอนนี้', 'Now')];
    return <String>[_dm(start), _dm(mid), _t('วันนี้', 'Today')];
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: widget.ai,
      builder: (context, _) {
        final theme = Theme.of(context);
        return Scaffold(
          body: SafeArea(
            child: RefreshIndicator(
              onRefresh: () async {
                await widget.ai.refreshEvents();
                await _load(force: true);
              },
              child: ListView(
                physics: const AlwaysScrollableScrollPhysics(),
                padding: const EdgeInsets.fromLTRB(16, 18, 16, 110),
                children: <Widget>[
                  FadeSlideIn(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: <Widget>[
                      Text(_t('กราฟ', 'Charts'), style: theme.textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w800)),
                      Text(_t('ดูย้อนหลังว่าสวนเป็นอย่างไร ใช้น้ำ-ไฟไปเท่าไร', 'How the garden did, and what it used'),
                          style: theme.textTheme.bodyMedium?.copyWith(color: theme.colorScheme.onSurfaceVariant)),
                    ]),
                  ),
                  const SizedBox(height: 14),
                  SegmentedButton<int>(
                    showSelectedIcon: false,
                    segments: <ButtonSegment<int>>[
                      ButtonSegment<int>(value: 0, icon: const Icon(Icons.thermostat_rounded), label: Text(_t('สภาพแวดล้อม', 'Environment'))),
                      ButtonSegment<int>(value: 1, icon: const Icon(Icons.water_drop_rounded), label: Text(_t('น้ำ-ไฟ', 'Water & power'))),
                    ],
                    selected: <int>{_view},
                    onSelectionChanged: (s) => setState(() => _view = s.first),
                  ),
                  const SizedBox(height: 10),
                  Wrap(spacing: 8, children: <Widget>[
                    for (final r in HistoryRange.values)
                      ChoiceChip(
                        label: Text(switch (r) {
                          HistoryRange.day => _t('24 ชม.', '24 h'),
                          HistoryRange.week => _t('7 วัน', '7 days'),
                          HistoryRange.month => _t('30 วัน', '30 days'),
                        }),
                        selected: _range == r,
                        onSelected: (_) {
                          setState(() => _range = r);
                          unawaited(_load());
                        },
                      ),
                  ]),
                  const SizedBox(height: 10),
                  if (_loading)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 10),
                      child: Column(children: <Widget>[
                        LinearProgressIndicator(value: _progress, borderRadius: BorderRadius.circular(4)),
                        const SizedBox(height: 4),
                        Text(_t('กำลังดึงข้อมูลจากกล่อง…', 'Loading from the box…'), style: theme.textTheme.bodySmall),
                      ]),
                    ),
                  if (_error != null) _note(context, Icons.error_outline_rounded, _error!),
                  if (_view == 0) ..._envCards(context) else ..._usageCards(context),
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _note(BuildContext context, IconData icon, String text) => Padding(
        padding: const EdgeInsets.only(bottom: 10),
        child: SFCard(
          child: Row(children: <Widget>[
            Icon(icon, color: Theme.of(context).colorScheme.onSurfaceVariant),
            const SizedBox(width: 10),
            Expanded(child: Text(text)),
          ]),
        ),
      );

  List<Widget> _envCards(BuildContext context) {
    final now = _now;
    final span = rangeSeconds(_range);
    final step = rangeStep(_range);
    final n = span ~/ step;
    final start = now - span;
    final labels = _xLabels(start, now);
    List<double?> b(double? Function(LogRow) f) => bucketAvg(_rows, f, start, step, n);
    final temp = b((r) => r.temp), hum = b((r) => r.hum), soil = b((r) => r.soil);
    final lux = b((r) => r.lux), water = b((r) => r.water);
    if (_loaded != null && !hasAny(temp) && !hasAny(hum) && !hasAny(soil)) {
      return <Widget>[
        _note(
          context,
          Icons.hourglass_empty_rounded,
          _rawRows > 2 && _rows.isEmpty
              ? _t('กล่องบันทึกไว้แล้ว แต่ตอนนั้นกล่องยังไม่รู้เวลา จึงวาดกราฟไม่ได้ อัปเดตเฟิร์มแวร์ล่าสุด (ตั้งเวลาจากอินเทอร์เน็ตเอง) แล้วรอ 10–20 นาที',
                  'The box logged data but did not know the time yet. Update the firmware (it sets its clock from the internet) and wait 10–20 min.')
              : _t('ยังไม่มีข้อมูลในช่วงนี้ กล่องบันทึกทุก 10 นาที รอสักครู่แล้วดึงลงเพื่อโหลดใหม่',
                  'No data in this range yet. The box logs every 10 minutes.'),
        ),
      ];
    }
    final cards = <Widget>[
      _chartCard(context, Icons.thermostat_rounded, const Color(0xFFD85A30), _t('อุณหภูมิ', 'Temperature'), '°',
          <LineSeries>[LineSeries(temp, const Color(0xFFD85A30))], labels, statOf(temp)),
      _chartCard(context, Icons.water_drop_outlined, const Color(0xFF185FA5), _t('ความชื้นอากาศ', 'Air humidity'), '%',
          <LineSeries>[LineSeries(hum, const Color(0xFF378ADD))], labels, statOf(hum)),
      if (hasAny(soil))
        _chartCard(context, Icons.grass_rounded, const Color(0xFF3B6D11), _t('ความชื้นดิน', 'Soil moisture'), '%',
            <LineSeries>[LineSeries(soil, const Color(0xFF639922))], labels, statOf(soil), minY: 0, maxY: 100)
      else
        _note(context, Icons.sensors_off_rounded, _t('ความชื้นดิน: ยังไม่ได้ต่อเซนเซอร์ดิน', 'Soil moisture: no sensor yet')),
      if (hasAny(lux))
        _chartCard(context, Icons.wb_sunny_rounded, const Color(0xFF854F0B), _t('แสง', 'Light'), '',
            <LineSeries>[LineSeries(lux, const Color(0xFFEF9F27))], labels, statOf(lux), suffix: ' lx'),
      if (hasAny(water))
        _chartCard(context, Icons.water_rounded, const Color(0xFF185FA5), _t('น้ำในถัง', 'Water tank'), '%',
            <LineSeries>[LineSeries(water, const Color(0xFF185FA5))], labels, statOf(water), minY: 0, maxY: 100),
    ];
    return <Widget>[
      for (final (i, c) in cards.indexed)
        Padding(padding: const EdgeInsets.only(bottom: 10), child: FadeSlideIn(delayMs: 40 * i, child: c)),
    ];
  }

  Widget _chartCard(BuildContext context, IconData icon, Color color, String title, String unit, List<LineSeries> series,
      List<String> labels, Stat st,
      {double? minY, double? maxY, String suffix = ''}) {
    final theme = Theme.of(context);
    String f(double? v) => v == null ? '-' : '${v < 100 ? v.toStringAsFixed(1) : v.round()}$unit$suffix';
    return SFCard(
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: <Widget>[
        Row(children: <Widget>[
          Container(
            width: 34,
            height: 34,
            decoration: BoxDecoration(color: color.withValues(alpha: .12), borderRadius: BorderRadius.circular(11)),
            child: Icon(icon, size: 19, color: color),
          ),
          const SizedBox(width: 10),
          Expanded(child: Text(title, style: theme.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w800))),
          Text(f(st.last), style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800, color: color)),
        ]),
        const SizedBox(height: 2),
        Text('${_t('ต่ำสุด', 'Min')} ${f(st.min)} · ${_t('สูงสุด', 'Max')} ${f(st.max)}', style: theme.textTheme.bodySmall),
        const SizedBox(height: 10),
        MiniLineChart(series: series, xLabels: labels, unit: unit, minY: minY, maxY: maxY),
      ]),
    );
  }

  List<Widget> _usageCards(BuildContext context) {
    final theme = Theme.of(context);
    final ai = widget.ai;
    final now = _now;
    final chans = parseChannels(ai.events);
    final boxW = (ai.events?['boxWatts'] as num?)?.toDouble() ?? 2.5;
    final today = usageForDay(parseEvents(ai.events), chans, dayOf(now), now, boxWatts: boxW);
    final days = _range == HistoryRange.month ? 30 : 7;
    final daily = dailyUsageFromLog(_rows, chans, now, days, boxWatts: boxW);
    final labels = <String>[
      for (var i = days - 1; i >= 0; i--)
        i == 0 ? _t('วันนี้', 'Today') : (days > 10 ? (i % 5 == 0 ? _dm(now - i * 86400) : '') : _dm(now - i * 86400)),
    ];
    final sumL = daily.fold<double>(0, (a, d) => a + d.waterL);
    final sumKwh = daily.fold<double>(0, (a, d) => a + d.kwh);
    String n1(double v) => v < 10 ? v.toStringAsFixed(1) : v.round().toString();
    return <Widget>[
      FadeSlideIn(
        child: Row(children: <Widget>[
          Expanded(child: _stat(context, Icons.water_drop_rounded, const Color(0xFF185FA5), _t('น้ำวันนี้', 'Water today'), '${n1(today.waterL)} ${_t('ลิตร', 'L')}')),
          const SizedBox(width: 8),
          Expanded(child: _stat(context, Icons.bolt_rounded, const Color(0xFF854F0B), _t('ไฟวันนี้', 'Power today'), '${today.kwh.toStringAsFixed(2)} ${_t('หน่วย', 'kWh')}')),
          const SizedBox(width: 8),
          Expanded(child: _stat(context, Icons.payments_rounded, const Color(0xFF3B6D11), _t('ค่าไฟวันนี้', 'Cost today'), '${today.baht.toStringAsFixed(2)} ${_t('บาท', '฿')}')),
        ]),
      ),
      const SizedBox(height: 10),
      FadeSlideIn(
        delayMs: 40,
        child: SFCard(
          onTap: () => Navigator.of(context).push<void>(
            MaterialPageRoute<void>(builder: (_) => UsageScreen(ai: ai, store: widget.store)),
          ),
          child: Row(children: <Widget>[
            const Icon(Icons.view_timeline_rounded, color: Color(0xFF185FA5)),
            const SizedBox(width: 10),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: <Widget>[
                Text(_t('วันนี้เปิด-ปิดอะไร ตอนไหน', 'What ran today, and when'), style: const TextStyle(fontWeight: FontWeight.w800)),
                Text(_t('${today.events.length} ครั้ง · ใครสั่ง · ไฟไปไหน', '${today.events.length} runs · who · where power went'),
                    style: theme.textTheme.bodySmall),
              ]),
            ),
            const Icon(Icons.chevron_right_rounded),
          ]),
        ),
      ),
      const SizedBox(height: 10),
      FadeSlideIn(
        delayMs: 80,
        child: SFCard(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: <Widget>[
            Row(children: <Widget>[
              Expanded(child: Text(_t('น้ำที่ใช้ต่อวัน (ลิตร)', 'Water per day (L)'), style: theme.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w800))),
              Text(_t('รวม ${n1(sumL)} ลิตร', 'Total ${n1(sumL)} L'), style: const TextStyle(fontWeight: FontWeight.w800, color: Color(0xFF185FA5))),
            ]),
            const SizedBox(height: 10),
            MiniBarChart(values: daily.map((d) => d.waterL).toList(), labels: labels, color: const Color(0xFF378ADD)),
          ]),
        ),
      ),
      const SizedBox(height: 10),
      FadeSlideIn(
        delayMs: 120,
        child: SFCard(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: <Widget>[
            Row(children: <Widget>[
              Expanded(child: Text(_t('ไฟที่ใช้ต่อวัน (หน่วย)', 'Power per day (kWh)'), style: theme.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w800))),
              Text(_t('≈ ${(sumKwh * kTariffBahtPerKwh).toStringAsFixed(2)} บาท', '≈ ${(sumKwh * kTariffBahtPerKwh).toStringAsFixed(2)} ฿'),
                  style: const TextStyle(fontWeight: FontWeight.w800, color: Color(0xFF854F0B))),
            ]),
            const SizedBox(height: 10),
            MiniBarChart(
              values: daily.map((d) => d.kwh).toList(),
              labels: labels,
              color: const Color(0xFFEF9F27),
              format: (v) => v <= 0.0005 ? '0' : v.toStringAsFixed(2),
            ),
          ]),
        ),
      ),
      const SizedBox(height: 10),
      Text(
        _t('ประมาณจาก: น้ำ = อัตราไหล × เวลาเปิด · ไฟ = กำลังไฟ × เวลาเปิด + กล่องควบคุม · ${kTariffBahtPerKwh.toStringAsFixed(2)} บาท/หน่วย · ตั้งอัตราไหลและกำลังไฟได้ตอนเพิ่มอุปกรณ์แบบ AI',
            'Estimated: water = flow × time · power = watts × time + control box · ${kTariffBahtPerKwh.toStringAsFixed(2)} ฿/kWh'),
        style: theme.textTheme.bodySmall,
      ),
    ];
  }

  Widget _stat(BuildContext context, IconData icon, Color color, String label, String value) {
    final theme = Theme.of(context);
    return SFCard(
      padding: const EdgeInsets.all(12),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: <Widget>[
        Container(
          width: 32,
          height: 32,
          decoration: BoxDecoration(color: color.withValues(alpha: .12), borderRadius: BorderRadius.circular(11)),
          child: Icon(icon, size: 18, color: color),
        ),
        const SizedBox(height: 4),
        Text(label, style: theme.textTheme.bodySmall),
        FittedBox(
          fit: BoxFit.scaleDown,
          alignment: Alignment.centerLeft,
          child: Text(value, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800)),
        ),
      ]),
    );
  }
}
