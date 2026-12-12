import 'package:flutter/material.dart';

import '../ai/ai_explain.dart';
import '../ai/ai_live_page.dart';
import '../ai/ai_store.dart';
import '../controllers/smart_farm_controller.dart';
import '../core/localization/app_localizations.dart';
import '../core/widgets/sf_card.dart';
import '../models/output_device.dart';
import '../stores/device_store.dart';

enum _Bed { bed, pot }

enum _Water { pump, mist }

/// เพิ่มแปลงปลูก 4 ขั้น: ปลูกอะไร → ปลูกแบบไหน → ใช้อะไรให้น้ำ (+ช่อง) → ระบบตั้งให้ แล้วเลือกให้ AI ดูแลหรือแนะนำ
class AddPlotWizard extends StatefulWidget {
  const AddPlotWizard({
    super.key,
    required this.ai,
    required this.store,
    required this.controller,
    this.initialChannel,
    this.initialMist = false,
  });
  final AiStore ai;

  /// มาจากหน้าอุปกรณ์: เลือกช่องและชนิด (พ่นหมอก) ไว้ให้ก่อน
  final int? initialChannel;
  final bool initialMist;
  final DeviceStore store;
  final SmartFarmController controller;

  @override
  State<AddPlotWizard> createState() => _AddPlotWizardState();
}

class _AddPlotWizardState extends State<AddPlotWizard> {
  int _step = 0;
  String _crop = 'water_spinach';
  _Bed _bed = _Bed.bed;
  _Water _water = _Water.pump;
  int? _channel;
  double _flow = 4;
  bool _act = true;
  bool _saving = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    final ch = widget.initialChannel;
    if (ch != null && ch >= 1 && ch <= 8 && !_takenChannels.contains(ch)) _channel = ch;
    if (widget.initialMist) _water = _Water.mist;
  }

  String _t(String th, String en) => context.l10n.text(th, en);
  bool get _thai => Localizations.localeOf(context).languageCode == 'th';

  Set<int> get _takenChannels => <int>{
        for (final p in widget.ai.plots)
          if (p['enabled'] == true) (p['channel'] as num?)?.toInt() ?? 0,
        if (widget.ai.mist?['enabled'] == true) (widget.ai.mist?['channel'] as num?)?.toInt() ?? 0,
      };

  String? _deviceOn(int ch) {
    for (final d in widget.store.outputs) {
      if (d.channel == ch) return d.name;
    }
    return null;
  }

  Future<void> _save() async {
    final ch = _channel;
    if (ch == null) return;
    setState(() {
      _saving = true;
      _error = null;
    });
    final http = widget.controller.http;
    try {
      if (_water == _Water.mist) {
        await http.setMist(<String, dynamic>{'enabled': true, 'channel': ch});
        await http.setChannelInfo(channel: ch, flowLpm: 0.5, watts: 48);
      } else {
        final i = widget.ai.freePlotIndex;
        if (i == null) {
          setState(() {
            _saving = false;
            _error = _t('ครบ 4 แปลงแล้ว ลบแปลงเก่าก่อน', 'All 4 plots are in use. Remove one first.');
          });
          return;
        }
        await http.setAiPlot(<String, dynamic>{
          'i': i,
          'enabled': true,
          'crop': _crop,
          'channel': ch,
          'act': _act,
          'flowLpm': _flow,
          'areaM2': _bed == _Bed.pot ? 0.2 : 1.0,
        });
        await http.setChannelInfo(channel: ch, flowLpm: _flow, watts: 30);
      }
      // อุปกรณ์เดิมในช่องนี้ที่ตั้งเวลา/เงื่อนไขไว้: เปลี่ยนเป็นกดเอง ไม่ให้แย่งกับ AI
      for (final d in widget.store.outputs) {
        if (d.channel == ch && d.mode != OutputControlMode.manual) {
          try {
            await widget.store.updateOutput(d.copyWith(
              mode: OutputControlMode.manual,
              schedule: d.schedule.copyWith(enabled: false),
              condition: d.condition.copyWith(enabled: false),
            ));
          } catch (_) {}
        }
      }
      // ตั้งชื่อช่องในรายการอุปกรณ์ (ถ้ายังว่าง) ให้กดเอง/เห็นในหน้าหลักได้
      if (_deviceOn(ch) == null && !widget.store.isChannelUsed(ch)) {
        try {
          await widget.store.addOutput(OutputDevice(
            id: 'output-${DateTime.now().microsecondsSinceEpoch}',
            name: _water == _Water.mist ? _t('พ่นหมอก', 'Mister') : '${_t('ปั๊ม', 'Pump')} ${cropName(_crop, thai: _thai)}',
            type: _water == _Water.mist ? OutputDeviceType.fogger : OutputDeviceType.pump,
            channel: ch,
            isOn: false,
            enabled: true,
            mode: OutputControlMode.manual,
          ));
        } catch (_) {}
      }
      await widget.ai.refresh();
      if (mounted) Navigator.of(context).pop(true);
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _error = _t('บันทึกไม่สำเร็จ ตรวจว่ากล่องออนไลน์ แล้วลองอีกครั้ง', 'Could not save. Check the box is online and try again.');
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final titles = <(String, String)>[
      (_t('ปลูกอะไร?', 'What are you growing?'), _t('เลือกพืช ระบบจะใช้ค่าดูแลที่เหมาะกับพืชนั้นให้เอง', 'The system uses care values for that crop.')),
      (_t('ปลูกแบบไหน?', 'How is it planted?'), _t('ใช้คำนวณปริมาณน้ำต่อรอบ', 'Used to size each watering.')),
      (_t('ใช้อะไรให้น้ำ?', 'What gives the water?'), _t('เลือกอุปกรณ์ และช่องที่ต่อสายไว้บนบอร์ดรีเลย์', 'Pick the device and its relay channel.')),
      (_t('ระบบตั้งให้แล้ว', 'All set'), _t('ตรวจสรุป แล้วกดเริ่ม', 'Check the summary, then start.')),
    ];
    final canNext = switch (_step) { 2 => _channel != null, _ => true };
    return Scaffold(
      appBar: AppBar(
        leading: IconButton(
          tooltip: _t('ปิด', 'Close'),
          icon: const Icon(Icons.close_rounded),
          onPressed: () => Navigator.of(context).pop(false),
        ),
        title: Text(_t('เพิ่มแปลงปลูก · ขั้น ${_step + 1} จาก 4', 'Add a plot · step ${_step + 1} of 4'), style: theme.textTheme.titleSmall),
      ),
      body: SafeArea(
        child: Column(children: <Widget>[
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Row(children: <Widget>[
              for (var i = 0; i < 4; i++) ...<Widget>[
                Expanded(
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 250),
                    height: 6,
                    decoration: BoxDecoration(
                      color: i <= _step ? theme.colorScheme.primary : theme.colorScheme.outlineVariant,
                      borderRadius: BorderRadius.circular(6),
                    ),
                  ),
                ),
                if (i < 3) const SizedBox(width: 6),
              ],
            ]),
          ),
          Expanded(
            child: AnimatedSwitcher(
              duration: const Duration(milliseconds: 250),
              child: ListView(
                key: ValueKey<int>(_step),
                padding: const EdgeInsets.fromLTRB(16, 18, 16, 16),
                children: <Widget>[
                  Text(titles[_step].$1, style: theme.textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w800)),
                  Text(titles[_step].$2, style: theme.textTheme.bodyMedium?.copyWith(color: theme.colorScheme.onSurfaceVariant)),
                  const SizedBox(height: 16),
                  ...switch (_step) {
                    0 => _cropStep(),
                    1 => _bedStep(),
                    2 => _waterStep(),
                    _ => _summaryStep(),
                  },
                  if (_error != null) ...<Widget>[
                    const SizedBox(height: 12),
                    Text(_error!, style: TextStyle(color: theme.colorScheme.error)),
                  ],
                ],
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
            child: Row(children: <Widget>[
              if (_step > 0) ...<Widget>[
                SizedBox(
                  height: 54,
                  child: OutlinedButton(
                    onPressed: _saving ? null : () => setState(() => _step--),
                    child: Text(_t('ย้อนกลับ', 'Back')),
                  ),
                ),
                const SizedBox(width: 10),
              ],
              Expanded(
                child: SizedBox(
                  height: 54,
                  child: FilledButton(
                    onPressed: !canNext || _saving ? null : (_step == 3 ? _save : () => setState(() => _step++)),
                    child: Text(_saving
                        ? _t('กำลังบันทึก…', 'Saving…')
                        : (_step == 3 ? _t('เริ่มดูแลแปลงนี้', 'Start caring for it') : _t('ถัดไป', 'Next')),
                        style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800)),
                  ),
                ),
              ),
            ]),
          ),
        ]),
      ),
    );
  }

  Widget _choice({required bool selected, required IconData icon, required String title, String? sub, required VoidCallback onTap, Key? key}) {
    final theme = Theme.of(context);
    return InkWell(
      key: key,
      borderRadius: BorderRadius.circular(20),
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 180),
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: theme.colorScheme.surface,
          borderRadius: BorderRadius.circular(20),
          border: Border.all(color: selected ? theme.colorScheme.primary : theme.colorScheme.outlineVariant, width: selected ? 2 : 1),
        ),
        child: Row(children: <Widget>[
          Container(
            width: 44,
            height: 44,
            decoration: BoxDecoration(color: const Color(0xFFEAF3DE), borderRadius: BorderRadius.circular(15)),
            child: Icon(icon, color: const Color(0xFF3B6D11)),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: <Widget>[
              Text(title, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w800)),
              if (sub != null) Text(sub, style: theme.textTheme.bodySmall),
            ]),
          ),
          if (selected) Icon(Icons.check_circle_rounded, color: theme.colorScheme.primary),
        ]),
      ),
    );
  }

  List<Widget> _cropStep() {
    const notes = <String, (String, String)>{
      'water_spinach': ('โตเร็ว เก็บได้ราว 25 วัน', 'Fast, ~25 days'),
      'kale': ('ชอบดินชื้นสม่ำเสมอ', 'Likes even moisture'),
      'lettuce': ('ไม่ชอบร้อนจัด', 'Dislikes heat'),
      'chili': ('ทนแล้งได้บ้าง', 'Some drought tolerance'),
      'tomato': ('ต้องการแดดมาก', 'Needs lots of sun'),
      'other': ('ใช้ค่ากลาง', 'Uses middle values'),
    };
    return <Widget>[
      for (final k in kCropNames.keys) ...<Widget>[
        _choice(
          key: ValueKey<String>('crop-$k'),
          selected: _crop == k,
          icon: k == 'chili' || k == 'tomato' ? Icons.local_florist_rounded : Icons.spa_rounded,
          title: cropName(k, thai: _thai),
          sub: _thai ? notes[k]!.$1 : notes[k]!.$2,
          onTap: () => setState(() => _crop = k),
        ),
        const SizedBox(height: 8),
      ],
    ];
  }

  List<Widget> _bedStep() => <Widget>[
        _choice(
          selected: _bed == _Bed.bed,
          icon: Icons.grass_rounded,
          title: _t('แปลงดิน', 'Garden bed'),
          sub: _t('คิดพื้นที่ราว 1 ตร.ม. ต่อปั๊ม', 'About 1 m² per pump'),
          onTap: () => setState(() => _bed = _Bed.bed),
        ),
        const SizedBox(height: 8),
        _choice(
          selected: _bed == _Bed.pot,
          icon: Icons.yard_rounded,
          title: _t('กระถาง', 'Pots'),
          sub: _t('น้ำต่อรอบน้อยกว่า', 'Less water per run'),
          onTap: () => setState(() => _bed = _Bed.pot),
        ),
      ];

  List<Widget> _waterStep() {
    final theme = Theme.of(context);
    final taken = _takenChannels;
    return <Widget>[
      _choice(
        selected: _water == _Water.pump,
        icon: Icons.water_drop_rounded,
        title: _t('ปั๊มน้ำรดแปลง', 'Watering pump'),
        sub: _t('AI รดเมื่อดินแห้ง ตามชนิดพืช', 'AI waters when the soil dries'),
        onTap: () => setState(() => _water = _Water.pump),
      ),
      const SizedBox(height: 8),
      _choice(
        selected: _water == _Water.mist,
        icon: Icons.cloud_rounded,
        title: _t('พ่นหมอกลดร้อน', 'Cooling mister'),
        sub: _t('พ่นเมื่อร้อนและอากาศแห้ง งดเมื่อชื้นหรือฝน', 'Mists when hot and dry'),
        onTap: () => setState(() => _water = _Water.mist),
      ),
      const SizedBox(height: 18),
      Text(_t('ต่อไว้ที่ช่องไหน', 'Which relay channel'), style: theme.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w800)),
      const SizedBox(height: 8),
      Wrap(spacing: 8, runSpacing: 8, children: <Widget>[
        for (var c = 1; c <= 8; c++)
          ChoiceChip(
            label: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 4),
              child: Text('$c', style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
            ),
            selected: _channel == c,
            onSelected: taken.contains(c) ? null : (_) => setState(() => _channel = c),
          ),
      ]),
      if (_channel != null && _deviceOn(_channel!) != null)
        Padding(
          padding: const EdgeInsets.only(top: 6),
          child: Text(_t('ช่องนี้ตั้งชื่อไว้ว่า "${_deviceOn(_channel!)}"', 'This channel is named "${_deviceOn(_channel!)}"'),
              style: theme.textTheme.bodySmall),
        ),
      if (_water == _Water.pump) ...<Widget>[
        const SizedBox(height: 18),
        Text(_t('ปั๊มจ่ายน้ำได้ประมาณ', 'Pump flow'), style: theme.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w800)),
        const SizedBox(height: 8),
        Wrap(spacing: 8, children: <Widget>[
          for (final f in const <double>[2, 4, 8])
            ChoiceChip(
              label: Text(_t('${f.round()} ลิตร/นาที', '${f.round()} L/min')),
              selected: _flow == f,
              onSelected: (_) => setState(() => _flow = f),
            ),
        ]),
        Padding(
          padding: const EdgeInsets.only(top: 6),
          child: Text(_t('ไม่แน่ใจ: จับเวลาปั๊มเติมถังที่รู้ปริมาตร เช่น ถัง 10 ลิตรเต็มใน 2.5 นาที = 4 ลิตร/นาที',
              'Not sure? Time how long it fills a known bucket.'), style: theme.textTheme.bodySmall),
        ),
      ],
    ];
  }

  List<Widget> _summaryStep() {
    final theme = Theme.of(context);
    final mist = _water == _Water.mist;
    Widget row(IconData i, String k, String v) => Padding(
          padding: const EdgeInsets.symmetric(vertical: 8),
          child: Row(children: <Widget>[
            Icon(i, color: theme.colorScheme.primary),
            const SizedBox(width: 12),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: <Widget>[
                Text(k, style: theme.textTheme.bodySmall),
                Text(v, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w800)),
              ]),
            ),
          ]),
        );
    final plan = mist
        ? <String>[
            _t('พ่นรอบละ 45 วินาที เมื่อร้อนเกิน 32° และอากาศแห้ง', 'Mists 45 s when above 32° and dry'),
            _t('งดเมื่อความชื้นสูงหรือฝนใกล้มา', 'Pauses when humid or rain is near'),
            _t('ปรับละเอียดได้ที่หน้าพ่นหมอก', 'Fine-tune on the misting page'),
          ]
        : <String>[
            _t('รดเมื่อดินแห้งถึงจุดของ${cropName(_crop, thai: true)} ครั้งละพอดีกับดิน', 'Waters when the soil reaches the crop threshold'),
            _t('วันร้อนรดเร็วขึ้น ฝนใกล้มางดรด', 'Earlier on hot days, skips before rain'),
            _t('ไม่รดตอนกลางคืน ยกเว้นดินแห้งมาก', 'No night watering unless very dry'),
          ];
    return <Widget>[
      SFCard(
        child: Column(children: <Widget>[
          if (!mist) row(Icons.spa_rounded, _t('พืช', 'Crop'), cropName(_crop, thai: _thai)),
          if (!mist) row(Icons.grass_rounded, _t('ปลูกแบบ', 'Planted in'), _bed == _Bed.bed ? _t('แปลงดิน', 'Bed') : _t('กระถาง', 'Pots')),
          row(mist ? Icons.cloud_rounded : Icons.water_drop_rounded, _t('ให้น้ำด้วย', 'Water by'),
              '${mist ? _t('พ่นหมอก', 'Mister') : _t('ปั๊มน้ำ', 'Pump')} · ${_t('ช่อง', 'ch')} $_channel'),
        ]),
      ),
      const SizedBox(height: 12),
      Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(color: kAiBg, borderRadius: BorderRadius.circular(22)),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: <Widget>[
          Row(children: <Widget>[
            const Icon(Icons.auto_awesome_rounded, color: kAiFg),
            const SizedBox(width: 8),
            Text(_t('แผนที่ AI จะใช้', 'The AI plan'), style: const TextStyle(fontWeight: FontWeight.w800, color: Color(0xFF04342C))),
          ]),
          const SizedBox(height: 6),
          for (final l in plan)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Text('• $l', style: const TextStyle(color: Color(0xFF085041), height: 1.4)),
            ),
        ]),
      ),
      if (!mist) ...<Widget>[
        const SizedBox(height: 12),
        _choice(
          selected: _act,
          icon: Icons.auto_mode_rounded,
          title: _t('ให้ AI ดูแลให้', 'Let the AI run it'),
          sub: _t('กล่องรดน้ำเองตามแผนนี้ แม้เน็ตหลุด', 'The box waters by itself, even offline'),
          onTap: () => setState(() => _act = true),
        ),
        const SizedBox(height: 8),
        _choice(
          selected: !_act,
          icon: Icons.lightbulb_outline_rounded,
          title: _t('แนะนำอย่างเดียว', 'Suggest only'),
          sub: _t('AI บอกเมื่อควรรด แต่คุณกดเอง', 'The AI suggests; you switch the pump'),
          onTap: () => setState(() => _act = false),
        ),
      ],
    ];
  }
}
