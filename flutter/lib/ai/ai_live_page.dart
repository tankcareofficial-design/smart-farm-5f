import '../core/ui/app_icons.dart';
import 'dart:async';

import 'package:flutter/material.dart';

import '../controllers/smart_farm_controller.dart';
import '../core/localization/app_localizations.dart';
import '../core/widgets/sf_card.dart';
import '../core/widgets/sf_motion.dart';
import '../pages/mist_page.dart';
import '../services/esp32_http_service.dart';
import 'ai_explain.dart';

const Color kAiBg = Color(0xFFE1F5EE);
const Color kAiFg = Color(0xFF0F6E56);

(Color, Color) aiToneColors(AiTone t) => switch (t) {
  AiTone.good => (const Color(0xFFEAF3DE), const Color(0xFF3B6D11)),
  AiTone.wait => (const Color(0xFFFAEEDA), const Color(0xFF854F0B)),
  AiTone.problem => (const Color(0xFFFCEBEB), const Color(0xFFA32D2D)),
  AiTone.neutral => (const Color(0xFFEFEFEF), const Color(0xFF444444)),
  AiTone.active => (const Color(0xFFE6F1FB), const Color(0xFF185FA5)),
};

String hhmmFromLocalEpoch(int t) {
  if (t <= 0) return '--:--';
  final d = DateTime.fromMillisecondsSinceEpoch(t * 1000, isUtc: true);
  return '${d.hour.toString().padLeft(2, '0')}:${d.minute.toString().padLeft(2, '0')}';
}

/// "AI คิดสด": สิ่งที่สมองในกล่องกำลังคิด อัปเดตทุก 5 วินาที
class AiLivePage extends StatefulWidget {
  const AiLivePage({super.key, required this.controller});

  final SmartFarmController controller;

  @override
  State<AiLivePage> createState() => _AiLivePageState();
}

class _AiLivePageState extends State<AiLivePage> {
  Map<String, dynamic>? _ai;
  String? _error;
  Timer? _timer;

  String _t(String th, String en) => context.l10n.text(th, en);
  bool get _thai => Localizations.localeOf(context).languageCode == 'th';

  @override
  void initState() {
    super.initState();
    _load();
    _timer = Timer.periodic(const Duration(seconds: 5), (_) => _load());
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final ai = await widget.controller.http.getAi();
      if (!mounted) return;
      setState(() {
        _ai = ai;
        _error = null;
      });
    } on Esp32HttpException catch (e) {
      if (!mounted) return;
      setState(
        () => _error = e.statusCode == 404
            ? _t('กล่องยังไม่มีสมอง AI อัปเดตเฟิร์มแวร์เป็นรุ่นล่าสุดก่อน', 'The box has no AI yet. Update its firmware first.')
            : _t('ติดต่อกล่องไม่ได้ ตรวจว่ากล่องเปิดอยู่และมีสัญญาณ', 'Cannot reach the box. Check it is on and connected.'),
      );
    }
  }

  Future<void> _openSetup() async {
    final changed = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (_) => AiPlotSetupSheet(controller: widget.controller, ai: _ai),
    );
    if (changed == true) _load();
  }

  @override
  Widget build(BuildContext context) {
    final ai = _ai;
    final views = ai == null ? const <AiPlotView>[] : explainAll(ai, thai: _thai);
    final theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(
        title: Column(crossAxisAlignment: CrossAxisAlignment.start, children: <Widget>[
          Text(_t('AI คิดสด', 'Live AI'), style: const TextStyle(fontWeight: FontWeight.w800)),
          Text(_t('คำนวณในกล่อง ESP32-S3 · คิดใหม่ทุก 5 วินาที', 'Computed in the ESP32-S3 box · every 5 s'),
              style: theme.textTheme.bodySmall),
        ]),
        actions: <Widget>[
          IconButton(
            tooltip: _t('ตั้งค่าแปลง', 'Set up plots'),
            onPressed: _openSetup,
            icon: const Icon(AppIcons.slidersHorizontal),
          ),
        ],
      ),
      body: ai == null && _error == null
          ? const Center(child: CircularProgressIndicator())
          : ListView(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
              children: <Widget>[
                if (_error != null) SFCard(child: Text(_error!)),
                if (ai != null && views.isEmpty)
                  FadeSlideIn(
                    child: SFCard(
                      child: Column(children: <Widget>[
                        const Icon(AppIcons.sparkles, size: 40, color: kAiFg),
                        const SizedBox(height: 8),
                        Text(_t('ยังไม่มีแปลงที่ให้ AI ดูแล', 'No plots for the AI yet'),
                            style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w800)),
                        const SizedBox(height: 4),
                        Text(
                          _t('บอก AI ว่าปลูกอะไร และปั๊มต่อช่องไหน แล้ว AI จะเริ่มคิดทันที',
                              'Tell the AI what you grow and which channel the pump uses.'),
                          textAlign: TextAlign.center,
                        ),
                        const SizedBox(height: 12),
                        FilledButton.icon(
                          onPressed: _openSetup,
                          icon: const Icon(AppIcons.plus),
                          label: Text(_t('ตั้งค่าแปลงให้ AI', 'Set up a plot')),
                        ),
                      ]),
                    ),
                  ),
                for (final (i, v) in views.indexed) ...<Widget>[
                  FadeSlideIn(delayMs: i * 60, child: _DecisionCard(view: v, at: (ai?['at'] as num?)?.toInt() ?? 0)),
                  const SizedBox(height: 10),
                ],
                if (views.isNotEmpty) ...<Widget>[
                  FadeSlideIn(delayMs: 80, child: _InputsCard(view: views.first)),
                  const SizedBox(height: 10),
                  FadeSlideIn(delayMs: 140, child: _StepsCard(view: views.first)),
                  const SizedBox(height: 10),
                ],
                if (ai?['mist'] is Map && (ai!['mist'] as Map)['enabled'] == true)
                  FadeSlideIn(delayMs: 180, child: _MistRow(mist: (ai['mist'] as Map).cast<String, dynamic>())),
                if (ai?['history'] is List && (ai!['history'] as List).isNotEmpty) ...<Widget>[
                  const SizedBox(height: 10),
                  FadeSlideIn(delayMs: 220, child: _HistoryCard(ai: ai)),
                ],
                const SizedBox(height: 12),
                Text(
                  _t('พยากรณ์อากาศจาก Open-Meteo.com (CC BY 4.0)', 'Weather data by Open-Meteo.com (CC BY 4.0)'),
                  style: theme.textTheme.bodySmall,
                  textAlign: TextAlign.center,
                ),
              ],
            ),
    );
  }
}

class _DecisionCard extends StatelessWidget {
  const _DecisionCard({required this.view, required this.at});
  final AiPlotView view;
  final int at;

  @override
  Widget build(BuildContext context) {
    final (bg, fg) = aiToneColors(view.tone);
    final theme = Theme.of(context);
    final reason = view.steps.isNotEmpty ? view.steps.last : null;
    return SFCard(
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: <Widget>[
        Row(children: <Widget>[
          Container(width: 9, height: 9, decoration: BoxDecoration(color: fg, shape: BoxShape.circle)),
          const SizedBox(width: 8),
          Expanded(child: Text(view.title, style: theme.textTheme.bodySmall)),
          Text(hhmmFromLocalEpoch(at), style: theme.textTheme.bodySmall),
        ]),
        const SizedBox(height: 6),
        AnimatedSwitcher(
          duration: const Duration(milliseconds: 300),
          child: Text(view.decision,
              key: ValueKey<String>(view.decision),
              style: TextStyle(fontSize: 22, fontWeight: FontWeight.w800, color: fg, letterSpacing: -.3)),
        ),
        Text(view.subline, style: theme.textTheme.bodySmall),
        if (reason != null) ...<Widget>[
          const SizedBox(height: 10),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(14)),
            child: Text('${reason.title} · ${reason.detail}',
                style: TextStyle(color: fg, fontWeight: FontWeight.w600, fontSize: 13)),
          ),
        ],
      ]),
    );
  }
}

class _InputsCard extends StatelessWidget {
  const _InputsCard({required this.view});
  final AiPlotView view;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return SFCard(
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: <Widget>[
        Text(context.l10n.text('สิ่งที่ AI ดูอยู่', 'What the AI is looking at'),
            style: theme.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w800)),
        const SizedBox(height: 10),
        for (final inp in view.inputs) ...<Widget>[
          Row(children: <Widget>[
            Expanded(child: Text(inp.label, style: theme.textTheme.bodyMedium)),
            Text(inp.value, style: theme.textTheme.bodyMedium?.copyWith(fontWeight: FontWeight.w800)),
          ]),
          const SizedBox(height: 5),
          if (inp.fraction != null)
            ClipRRect(
              borderRadius: BorderRadius.circular(8),
              child: TweenAnimationBuilder<double>(
                tween: Tween<double>(begin: 0, end: inp.fraction!.clamp(0.0, 1.0)),
                duration: const Duration(milliseconds: 600),
                curve: Curves.easeOutCubic,
                builder: (context, v, _) => LinearProgressIndicator(
                  value: v,
                  minHeight: 7,
                  color: kAiFg,
                  backgroundColor: const Color(0xFFEEF2EF),
                ),
              ),
            ),
          if (inp.note.isNotEmpty) Text(inp.note, style: theme.textTheme.bodySmall),
          const SizedBox(height: 10),
        ],
      ]),
    );
  }
}

class _StepsCard extends StatelessWidget {
  const _StepsCard({required this.view});
  final AiPlotView view;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return SFCard(
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: <Widget>[
        Text(context.l10n.text('ขั้นตอนการคิด', 'How it decided'),
            style: theme.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w800)),
        const SizedBox(height: 10),
        for (final (i, s) in view.steps.indexed) ...<Widget>[
          Row(crossAxisAlignment: CrossAxisAlignment.start, children: <Widget>[
            Builder(builder: (context) {
              final (bg, fg) = aiToneColors(s.tone);
              return CircleAvatar(
                radius: 13,
                backgroundColor: bg,
                child: Text('${i + 1}', style: TextStyle(color: fg, fontWeight: FontWeight.w800, fontSize: 12.5)),
              );
            }),
            const SizedBox(width: 10),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: <Widget>[
                Text(s.title, style: theme.textTheme.bodyMedium?.copyWith(fontWeight: FontWeight.w700)),
                Text(s.detail, style: theme.textTheme.bodySmall),
              ]),
            ),
          ]),
          const SizedBox(height: 9),
        ],
      ]),
    );
  }
}

class _MistRow extends StatelessWidget {
  const _MistRow({required this.mist});
  final Map<String, dynamic> mist;

  @override
  Widget build(BuildContext context) {
    final thai = Localizations.localeOf(context).languageCode == 'th';
    return SFCard(
      child: Row(children: <Widget>[
        Container(
          width: 38,
          height: 38,
          decoration: BoxDecoration(color: kAiBg, borderRadius: BorderRadius.circular(12)),
          child: const Icon(AppIcons.cloud, color: kAiFg),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: <Widget>[
            Text(context.l10n.text('พ่นหมอก · ช่อง ${mist['channel']}', 'Mister · channel ${mist['channel']}'),
                style: const TextStyle(fontWeight: FontWeight.w800)),
            Text(mistReasonText('${mist['reason']}', thai: thai), style: Theme.of(context).textTheme.bodySmall),
          ]),
        ),
      ]),
    );
  }
}

class _HistoryCard extends StatelessWidget {
  const _HistoryCard({required this.ai});
  final Map<String, dynamic> ai;

  @override
  Widget build(BuildContext context) {
    final thai = Localizations.localeOf(context).languageCode == 'th';
    final theme = Theme.of(context);
    final hist = (ai['history'] as List).whereType<Map>().take(8).toList();
    return SFCard(
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: <Widget>[
        Text(context.l10n.text('AI ตัดสินใจล่าสุด', 'Recent decisions'),
            style: theme.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w800)),
        const SizedBox(height: 8),
        for (final h in hist)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 4),
            child: Row(children: <Widget>[
              SizedBox(width: 48, child: Text(hhmmFromLocalEpoch((h['t'] as num?)?.toInt() ?? 0), style: theme.textTheme.bodySmall)),
              Expanded(
                child: Text(
                  '${context.l10n.text('แปลง', 'Plot')} ${((h['plot'] as num?)?.toInt() ?? 0) + 1} · '
                  '${explainPlot(<String, dynamic>{}, <String, dynamic>{'enabled': true, 'action': h['action']}, thai: thai)?.decision ?? ''}',
                  style: theme.textTheme.bodyMedium,
                ),
              ),
              if (h['dep'] is num) Text('${h['dep']}%', style: theme.textTheme.bodySmall),
            ]),
          ),
      ]),
    );
  }
}

/// ตั้งค่าแปลงให้ AI (ชั่วคราว จนกว่าแท็บแปลงปลูกจะเสร็จ)
class AiPlotSetupSheet extends StatefulWidget {
  const AiPlotSetupSheet({super.key, required this.controller, this.ai});
  final SmartFarmController controller;
  final Map<String, dynamic>? ai;

  @override
  State<AiPlotSetupSheet> createState() => _AiPlotSetupSheetState();
}

class _AiPlotSetupSheetState extends State<AiPlotSetupSheet> {
  int _i = 0;
  bool _enabled = true;
  String _crop = 'water_spinach';
  int _channel = 1;
  bool _act = false;
  double _flow = 4;
  bool _saving = false;
  String? _error;

  String _t(String th, String en) => context.l10n.text(th, en);

  @override
  void initState() {
    super.initState();
    _loadPlot(0);
  }

  void _loadPlot(int i) {
    final plots = (widget.ai?['plots'] as List?) ?? const <Object?>[];
    final p = i < plots.length && plots[i] is Map ? (plots[i] as Map).cast<String, dynamic>() : <String, dynamic>{};
    _i = i;
    _enabled = p['enabled'] == true || p.isEmpty;
    _crop = kCropNames.containsKey(p['crop']) ? p['crop'] as String : 'water_spinach';
    _channel = (p['channel'] as num?)?.toInt() ?? (i + 1);
    _act = p['act'] == true;
    _flow = (p['flowLpm'] as num?)?.toDouble() ?? 4;
  }

  Future<void> _save() async {
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await widget.controller.http.setAiPlot(<String, dynamic>{
        'i': _i,
        'enabled': _enabled,
        'crop': _crop,
        'channel': _channel,
        'act': _act,
        'flowLpm': _flow,
      });
      if (mounted) Navigator.of(context).pop(true);
    } on Esp32HttpException catch (e) {
      setState(() {
        _saving = false;
        _error = '${e.errorCode} ${e.message}'.contains('channel_in_use')
            ? _t('ช่องนี้แปลงอื่นใช้อยู่ เลือกช่องอื่น', 'Another plot uses this channel.')
            : _t('บันทึกไม่สำเร็จ ลองอีกครั้ง', 'Could not save. Try again.');
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final thai = Localizations.localeOf(context).languageCode == 'th';
    final theme = Theme.of(context);
    return Padding(
      padding: EdgeInsets.fromLTRB(20, 8, 20, 20 + MediaQuery.of(context).viewInsets.bottom),
      child: SingleChildScrollView(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: <Widget>[
          Text(_t('ตั้งค่าแปลงให้ AI', 'Set up a plot for the AI'),
              style: theme.textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w800)),
          const SizedBox(height: 12),
          SegmentedButton<int>(
            segments: <ButtonSegment<int>>[
              for (var i = 0; i < 4; i++) ButtonSegment<int>(value: i, label: Text('${_t('แปลง', 'Plot')} ${i + 1}')),
            ],
            selected: <int>{_i},
            onSelectionChanged: (s) => setState(() => _loadPlot(s.first)),
          ),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: Text(_t('ใช้แปลงนี้', 'Use this plot')),
            value: _enabled,
            onChanged: (v) => setState(() => _enabled = v),
          ),
          Text(_t('ปลูกอะไร', 'Crop'), style: theme.textTheme.labelLarge),
          const SizedBox(height: 6),
          Wrap(spacing: 8, runSpacing: 8, children: <Widget>[
            for (final k in kCropNames.keys)
              ChoiceChip(label: Text(cropName(k, thai: thai)), selected: _crop == k, onSelected: (_) => setState(() => _crop = k)),
          ]),
          const SizedBox(height: 12),
          Text(_t('ปั๊มต่อช่องไหน', 'Pump channel'), style: theme.textTheme.labelLarge),
          const SizedBox(height: 6),
          Wrap(spacing: 8, runSpacing: 8, children: <Widget>[
            for (var c = 1; c <= 8; c++)
              ChoiceChip(label: Text('$c'), selected: _channel == c, onSelected: (_) => setState(() => _channel = c)),
          ]),
          const SizedBox(height: 12),
          Text(_t('อัตราไหลของปั๊ม: ${_flow.toStringAsFixed(1)} ลิตร/นาที', 'Pump flow: ${_flow.toStringAsFixed(1)} L/min'),
              style: theme.textTheme.labelLarge),
          Slider(value: _flow.clamp(0.5, 20), min: 0.5, max: 20, divisions: 39, onChanged: (v) => setState(() => _flow = v)),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: Text(_t('ให้ AI สั่งปั๊มเอง', 'Let the AI run the pump')),
            subtitle: Text(_t('ปิด = แนะนำอย่างเดียว (แนะนำให้ลองแบบนี้ก่อน)', 'Off = suggest only (try this first)')),
            value: _act,
            onChanged: (v) => setState(() => _act = v),
          ),
          if (_error != null) Text(_error!, style: TextStyle(color: theme.colorScheme.error)),
          const SizedBox(height: 8),
          SizedBox(
            width: double.infinity,
            height: 50,
            child: FilledButton(
              onPressed: _saving ? null : _save,
              child: Text(_saving ? _t('กำลังบันทึก…', 'Saving…') : _t('บันทึกลงกล่อง', 'Save to box')),
            ),
          ),
        ]),
      ),
    );
  }
}
