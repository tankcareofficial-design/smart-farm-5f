import '../core/ui/app_icons.dart';
import 'package:flutter/material.dart';

import '../controllers/smart_farm_controller.dart';
import '../core/localization/app_localizations.dart';
import 'device_reason.dart';
import '../models/output_device.dart';
import '../stores/device_store.dart';

/// แบบแผนการทำงานอัตโนมัติเริ่มต้นตามชนิดอุปกรณ์ (ปรับละเอียดภายหลังได้)
class DeviceTypePreset {
  const DeviceTypePreset({
    required this.type,
    required this.icon,
    required this.th,
    required this.en,
    this.autoTh,
    this.autoEn,
    this.schedule,
    this.usesMistRules = false,
  });

  final OutputDeviceType type;
  final IconData icon;
  final String th;
  final String en;

  /// null = ชนิดนี้ไม่มีโหมดอัตโนมัติสำเร็จรูป
  final String? autoTh;
  final String? autoEn;
  final DeviceScheduleConfig? schedule;

  /// ใช้กฎพ่นหมอกในกล่อง (ร้อน+แห้ง, งดเมื่อชื้น) แทนตารางเวลา
  final bool usesMistRules;

  bool get hasAuto => autoTh != null;
}

const List<DeviceTypePreset> kDevicePresets = <DeviceTypePreset>[
  DeviceTypePreset(
    type: OutputDeviceType.pump,
    icon: AppIcons.droplet,
    th: 'ปั๊มรดน้ำ',
    en: 'Watering pump',
    autoTh: 'รดน้ำทุกเช้า 06:00 นาน 5 นาที',
    autoEn: 'Water every morning at 06:00 for 5 minutes',
    schedule: DeviceScheduleConfig(enabled: true, hour: 6, minute: 0, endHour: 6, endMinute: 5),
  ),
  DeviceTypePreset(
    type: OutputDeviceType.fogger,
    icon: AppIcons.cloud,
    th: 'พ่นหมอก',
    en: 'Mister',
    autoTh: 'พ่นเองเมื่อร้อนและอากาศแห้ง งดเมื่อชื้นมาก',
    autoEn: 'Sprays when hot and dry, pauses when very humid',
    usesMistRules: true,
  ),
  DeviceTypePreset(
    type: OutputDeviceType.fan,
    icon: AppIcons.wind,
    th: 'พัดลม',
    en: 'Fan',
    autoTh: 'เปิดช่วงร้อน 11:00–15:00',
    autoEn: 'On during the hot hours 11:00–15:00',
    schedule: DeviceScheduleConfig(enabled: true, hour: 11, minute: 0, endHour: 15, endMinute: 0),
  ),
  DeviceTypePreset(
    type: OutputDeviceType.light,
    icon: AppIcons.lightbulb,
    th: 'ไฟ',
    en: 'Light',
    autoTh: 'เปิดตอนเย็น 18:00–22:00',
    autoEn: 'On in the evening 18:00–22:00',
    schedule: DeviceScheduleConfig(enabled: true, hour: 18, minute: 0, endHour: 22, endMinute: 0),
  ),
  DeviceTypePreset(
    type: OutputDeviceType.valve,
    icon: Icons.plumbing_rounded,
    th: 'วาล์วน้ำ',
    en: 'Water valve',
    autoTh: 'เปิดทุกเช้า 06:00 นาน 5 นาที',
    autoEn: 'Open every morning at 06:00 for 5 minutes',
    schedule: DeviceScheduleConfig(enabled: true, hour: 6, minute: 0, endHour: 6, endMinute: 5),
  ),
  DeviceTypePreset(type: OutputDeviceType.custom, icon: AppIcons.power, th: 'อื่นๆ', en: 'Other'),
];

DeviceTypePreset presetFor(OutputDeviceType type) =>
    kDevicePresets.firstWhere((p) => p.type == type, orElse: () => kDevicePresets.last);

/// สร้างอุปกรณ์จากตัวเลือก 3 ขั้น (ฟังก์ชันล้วน ทดสอบได้)
/// พ่นหมอกอัตโนมัติ: เก็บเป็นโหมดกดเองในโปรไฟล์ เพื่อไม่ให้ตารางเวลาของกล่องจองช่องนี้ แล้วให้กฎพ่นหมอกในกล่องคุมแทน
OutputDevice buildDeviceFromChoice({
  required String id,
  required DeviceTypePreset preset,
  required int channel,
  required String name,
  required bool automatic,
}) {
  final scheduled = automatic && preset.schedule != null;
  return OutputDevice(
    id: id,
    name: name,
    type: preset.type,
    channel: channel,
    isOn: false,
    enabled: true,
    mode: scheduled ? OutputControlMode.schedule : OutputControlMode.manual,
    schedule: scheduled ? preset.schedule! : const DeviceScheduleConfig(),
  );
}

/// เพิ่มอุปกรณ์ 3 ขั้น: ชนิด → ช่องที่ต่อ → ทำงานเอง/กดเอง
class AddDeviceSheet extends StatefulWidget {
  const AddDeviceSheet({super.key, required this.store, required this.controller});

  final DeviceStore store;
  final SmartFarmController controller;

  @override
  State<AddDeviceSheet> createState() => _AddDeviceSheetState();
}

class _AddDeviceSheetState extends State<AddDeviceSheet> {
  int _step = 0;
  DeviceTypePreset? _preset;
  int? _channel;
  final TextEditingController _name = TextEditingController();
  bool _saving = false;
  String? _error;

  String _t(String th, String en) => context.l10n.text(th, en);
  bool get _thai => Localizations.localeOf(context).languageCode == 'th';

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  void _pickType(DeviceTypePreset p) {
    final free = List<int>.generate(8, (i) => i + 1).where((c) => !widget.store.isChannelUsed(c));
    setState(() {
      _preset = p;
      _channel = free.isEmpty ? null : free.first;
      _name.text = _thai ? p.th : p.en;
      _step = 1;
    });
  }

  Future<void> _finish(bool automatic) async {
    final p = _preset, ch = _channel;
    if (p == null || ch == null) return;
    setState(() {
      _saving = true;
      _error = null;
    });
    final device = buildDeviceFromChoice(
      id: 'output-${DateTime.now().microsecondsSinceEpoch}',
      preset: p,
      channel: ch,
      name: _name.text.trim().isEmpty ? (_thai ? p.th : p.en) : _name.text.trim(),
      automatic: automatic,
    );
    var ok = false;
    try {
      ok = await widget.store.addOutput(device);
      if (ok && p.usesMistRules) {
        // เปิด/ปิดกฎพ่นหมอกในกล่องให้ตรงกับที่เลือก
        await widget.controller.http.setMist(<String, dynamic>{'enabled': automatic, 'channel': ch});
      }
    } catch (_) {
      ok = false;
    }
    if (!mounted) return;
    if (ok) {
      Navigator.of(context).pop(true);
      return;
    }
    setState(() {
      _saving = false;
      _error = commandErrorOr(
        widget.store.lastCommandError,
        _t('เพิ่มไม่สำเร็จ ตรวจว่ากล่องออนไลน์แล้วลองอีกครั้ง', 'Could not add. Check the box is online and try again.'),
        thai: context.l10n.isThai,
      );
    });
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Container(
      decoration: BoxDecoration(
        color: theme.colorScheme.surface,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
      ),
      padding: EdgeInsets.fromLTRB(20, 12, 20, 20 + MediaQuery.of(context).viewInsets.bottom),
      child: SafeArea(
        top: false,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Center(
              child: Container(
                width: 44,
                height: 5,
                decoration: BoxDecoration(color: theme.dividerColor, borderRadius: BorderRadius.circular(3)),
              ),
            ),
            const SizedBox(height: 14),
            Row(children: <Widget>[
              if (_step > 0)
                IconButton(
                  onPressed: _saving ? null : () => setState(() => _step--),
                  icon: const Icon(AppIcons.arrowLeft),
                ),
              Expanded(
                child: Text(
                  switch (_step) {
                    0 => _t('จะเพิ่มอุปกรณ์อะไร?', 'What are you adding?'),
                    1 => _t('ต่อไว้ที่ช่องไหน?', 'Which channel is it on?'),
                    _ => _t('ให้ทำงานอย่างไร?', 'How should it run?'),
                  },
                  style: theme.textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w800),
                ),
              ),
              Text('${_step + 1}/3', style: theme.textTheme.titleMedium),
            ]),
            const SizedBox(height: 16),
            AnimatedSwitcher(
              duration: const Duration(milliseconds: 200),
              child: switch (_step) {
                0 => _typeStep(theme),
                1 => _channelStep(theme),
                _ => _modeStep(theme),
              },
            ),
            if (_error != null) ...<Widget>[
              const SizedBox(height: 12),
              Text(_error!, style: TextStyle(color: theme.colorScheme.error)),
            ],
          ],
        ),
      ),
    );
  }

  Widget _typeStep(ThemeData theme) {
    return GridView.count(
      key: const ValueKey('type'),
      crossAxisCount: 3,
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      mainAxisSpacing: 10,
      crossAxisSpacing: 10,
      childAspectRatio: 0.95,
      children: kDevicePresets.map((p) {
        return InkWell(
          key: ValueKey('preset-${p.type.name}'),
          borderRadius: BorderRadius.circular(20),
          onTap: () => _pickType(p),
          child: Ink(
            decoration: BoxDecoration(
              color: theme.colorScheme.primaryContainer.withValues(alpha: .45),
              borderRadius: BorderRadius.circular(20),
            ),
            child: Column(mainAxisAlignment: MainAxisAlignment.center, children: <Widget>[
              Icon(p.icon, size: 36, color: theme.colorScheme.primary),
              const SizedBox(height: 8),
              Text(_thai ? p.th : p.en,
                  textAlign: TextAlign.center,
                  style: theme.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w700)),
            ]),
          ),
        );
      }).toList(),
    );
  }

  Widget _channelStep(ThemeData theme) {
    return Column(
      key: const ValueKey('channel'),
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Text(_t('ดูหมายเลขบนบอร์ดรีเลย์ที่ต่อสายไว้', 'Check the number on the relay board you wired'),
            style: theme.textTheme.bodyMedium),
        const SizedBox(height: 12),
        Wrap(
          spacing: 10,
          runSpacing: 10,
          children: List<Widget>.generate(8, (i) {
            final c = i + 1; // ช่องในแอปและบนบอร์ดนับ 1–8
            final used = widget.store.isChannelUsed(c);
            return ChoiceChip(
              label: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 6),
                child: Text('${i + 1}', style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w800)),
              ),
              selected: _channel == c,
              onSelected: used ? null : (_) => setState(() => _channel = c),
              tooltip: used ? _t('ช่องนี้ใช้อยู่แล้ว', 'Already in use') : null,
            );
          }),
        ),
        const SizedBox(height: 16),
        TextField(
          controller: _name,
          decoration: InputDecoration(
            labelText: _t('ชื่อ (เปลี่ยนได้)', 'Name (optional)'),
            border: const OutlineInputBorder(),
          ),
        ),
        const SizedBox(height: 16),
        SizedBox(
          width: double.infinity,
          height: 52,
          child: FilledButton(
            onPressed: _channel == null ? null : () => setState(() => _step = 2),
            child: Text(_channel == null ? _t('ช่องเต็มแล้ว', 'All channels used') : _t('ถัดไป', 'Next'),
                style: const TextStyle(fontSize: 17)),
          ),
        ),
      ],
    );
  }

  Widget _modeCard(ThemeData theme, {required IconData icon, required String title, required String sub,
      required VoidCallback? onTap, Key? key, bool primary = false}) {
    return InkWell(
      key: key,
      borderRadius: BorderRadius.circular(20),
      onTap: _saving ? null : onTap,
      child: Ink(
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: primary ? theme.colorScheme.primaryContainer : theme.colorScheme.surfaceContainerHighest,
          borderRadius: BorderRadius.circular(20),
        ),
        child: Row(children: <Widget>[
          Icon(icon, size: 32, color: theme.colorScheme.primary),
          const SizedBox(width: 14),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: <Widget>[
              Text(title, style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w800)),
              const SizedBox(height: 2),
              Text(sub, style: theme.textTheme.bodyMedium),
            ]),
          ),
        ]),
      ),
    );
  }

  Widget _modeStep(ThemeData theme) {
    final p = _preset!;
    return Column(
      key: const ValueKey('mode'),
      children: <Widget>[
        if (p.hasAuto) ...<Widget>[
          _modeCard(theme,
              key: const ValueKey('mode-auto'),
              primary: true,
              icon: Icons.auto_mode_rounded,
              title: _t('ให้ทำงานเอง', 'Run automatically'),
              sub: _thai ? p.autoTh! : p.autoEn!,
              onTap: () => _finish(true)),
          const SizedBox(height: 10),
        ],
        _modeCard(theme,
            key: const ValueKey('mode-manual'),
            icon: AppIcons.pointer,
            title: _t('กดเปิด-ปิดเอง', 'I will switch it myself'),
            sub: _t('กดปุ่มบนหน้าหลักครั้งเดียว', 'One tap on the home screen'),
            onTap: () => _finish(false)),
        const SizedBox(height: 12),
        if (_saving) const LinearProgressIndicator(),
        Text(_t('ปรับเวลาและเงื่อนไขละเอียดได้ภายหลังที่หน้าอุปกรณ์', 'Fine-tune times and conditions later on the Devices tab'),
            style: theme.textTheme.bodySmall),
      ],
    );
  }
}
