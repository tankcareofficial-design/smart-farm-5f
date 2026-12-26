import '../core/ui/app_icons.dart';
import 'dart:async';

import 'package:flutter/material.dart';

import '../ai/ai_live_page.dart';
import '../ai/ai_store.dart';
import '../controllers/smart_farm_controller.dart';
import '../core/localization/app_localizations.dart';
import '../core/ui/farm_kit.dart';
import '../core/widgets/sf_card.dart';
import '../core/widgets/sf_motion.dart';
import '../home/device_reason.dart';
import '../models/output_device.dart';
import '../pages/mist_page.dart';
import '../plots/add_plot_wizard.dart';
import '../plots/plot_detail_screen.dart';
import '../plots/plot_view.dart';
import '../stores/device_store.dart';
import '../stores/sensor_store.dart';
import '../widgets/output_device_dialog.dart';
import 'channel_rows.dart';

/// สีและไอคอนของแต่ละวิธีทำงาน (ใช้ร่วมกันทั้งแท็บ)
(Color, Color, IconData) workModeStyle(WorkMode m) => switch (m) {
      WorkMode.manual => (const Color(0xFFEFEFEF), const Color(0xFF444444), AppIcons.pointer),
      WorkMode.schedule => (const Color(0xFFE6F1FB), const Color(0xFF185FA5), AppIcons.clock),
      WorkMode.condition => (const Color(0xFFFAEEDA), const Color(0xFF854F0B), AppIcons.activity),
      WorkMode.aiWater || WorkMode.aiMist => (kAiBg, kAiFg, AppIcons.sparkles),
    };

IconData _iconFor(ChannelRow r) {
  final d = r.device;
  if (d != null) return d.icon;
  return r.mode == WorkMode.aiMist ? AppIcons.cloudFog : AppIcons.droplets;
}

/// แท็บ "อุปกรณ์": ทุกอย่างที่ต่อกับรีเลย์ 8 ช่อง แต่ละตัวบอกว่าทำงานแบบไหน
class DevicesTab extends StatelessWidget {
  const DevicesTab({
    super.key,
    required this.store,
    required this.sensorStore,
    required this.controller,
    required this.ai,
  });

  final DeviceStore store;
  final SensorStore sensorStore;
  final SmartFarmController controller;
  final AiStore ai;

  bool _relayOn(int ch) {
    final i = ch - 1;
    return i >= 0 && i < controller.relays.length && controller.relays[i].on;
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: Listenable.merge(<Listenable>[store, controller, ai]),
      builder: (context, _) {
        final thai = Localizations.localeOf(context).languageCode == 'th';
        final rows = buildChannelRows(
          devices: store.outputs,
          plots: plotSummaries(ai.ai, thai: thai),
          relayOn: _relayOn,
          thai: thai,
          autoOff: (ch) => ch >= 1 && ch <= controller.relays.length
              ? autoOffText(controller.relays[ch - 1].autoOffAt, DateTime.now(), thai: thai)
              : '',
        );
        final running = rows.where((r) => r.on).length;
        return Scaffold(
          backgroundColor: Colors.transparent,
          body: SafeArea(
            child: RefreshIndicator(
              onRefresh: () async {
                await controller.refreshNow();
                await ai.refresh();
              },
              child: ListView(
                physics: const AlwaysScrollableScrollPhysics(),
                padding: const EdgeInsets.fromLTRB(16, 18, 16, 110),
                children: <Widget>[
                  FadeSlideIn(
                    child: PageHeader(
                      icon: AppIcons.toggleRight,
                      title: context.l10n.text('อุปกรณ์', 'Devices'),
                      subtitle: context.l10n.text(
                        'ใช้ ${rows.length} จาก 8 ช่อง · เปิดอยู่ $running',
                        '${rows.length} of 8 channels used · $running on',
                      ),
                    ),
                  ),
                  if (!controller.connected) ...<Widget>[
                    const SizedBox(height: 12),
                    _Notice(
                      icon: AppIcons.cloudOff,
                      text: context.l10n.text(
                        'ติดต่อกล่องไม่ได้ ตอนนี้ยังเปิด-ปิดหรือแก้ไขอุปกรณ์ไม่ได้',
                        'The box is unreachable. Devices cannot be switched or edited right now.',
                      ),
                    ),
                  ],
                  const SizedBox(height: 14),
                  if (rows.isEmpty)
                    FadeSlideIn(delayMs: 60, child: _EmptyDevices(onAdd: () => openAddDevice(context)))
                  else
                    for (final (i, r) in rows.indexed)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 10),
                        child: FadeSlideIn(
                          delayMs: 40 + i * 35,
                          child: _DeviceTile(
                            row: r,
                            store: store,
                            controller: controller,
                            onTap: () => openManage(context, r),
                          ),
                        ),
                      ),
                  if (rows.isNotEmpty && rows.length < 8) ...<Widget>[
                    const SizedBox(height: 4),
                    SizedBox(
                      height: 54,
                      child: FilledButton.tonalIcon(
                        key: const Key('devices-add'),
                        style: FilledButton.styleFrom(shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18))),
                        onPressed: () => openAddDevice(context),
                        icon: const Icon(AppIcons.plus),
                        label: Text(context.l10n.text('เพิ่มอุปกรณ์', 'Add device'),
                            style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800)),
                      ),
                    ),
                  ],
                  const SizedBox(height: 16),
                  const _ModeLegend(),
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  bool _guardOnline(BuildContext context) {
    if (controller.connected) return true;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      content: Text(context.l10n.text(
        'ติดต่อกล่องไม่ได้ ตรวจว่ากล่องเปิดอยู่และมีสัญญาณ แล้วลองอีกครั้ง',
        'Cannot reach the box. Check it is on and connected, then retry.',
      )),
    ));
    return false;
  }

  /// เพิ่มอุปกรณ์: ถามก่อนว่าให้ทำงานแบบไหน แล้วไปขั้นตอนที่ตรงกัน
  Future<void> openAddDevice(BuildContext context) async {
    if (!_guardOnline(context)) return;
    final pick = await showModalBottomSheet<WorkMode>(
      context: context,
      useSafeArea: true,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => const _ChooseModeSheet(),
    );
    if (pick == null || !context.mounted) return;
    if (pick == WorkMode.aiWater || pick == WorkMode.aiMist) {
      await Navigator.of(context).push<void>(MaterialPageRoute<void>(
        builder: (_) => AddPlotWizard(ai: ai, store: store, controller: controller),
      ));
      unawaited(ai.refresh());
      return;
    }
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: Colors.transparent,
      builder: (_) => OutputDeviceDialog(
        store: store,
        sensorStore: sensorStore,
        initialMode: _controlMode(pick),
      ),
    );
  }

  Future<void> openManage(BuildContext context, ChannelRow row) async {
    await showModalBottomSheet<void>(
      context: context,
      useSafeArea: true,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => DeviceManageSheet(
        row: row,
        store: store,
        sensorStore: sensorStore,
        controller: controller,
        ai: ai,
        hostContext: context,
      ),
    );
  }
}

OutputControlMode _controlMode(WorkMode m) => switch (m) {
      WorkMode.schedule => OutputControlMode.schedule,
      WorkMode.condition => OutputControlMode.automatic,
      _ => OutputControlMode.manual,
    };

class _DeviceTile extends StatelessWidget {
  const _DeviceTile({required this.row, required this.store, required this.controller, required this.onTap});

  final ChannelRow row;
  final DeviceStore store;
  final SmartFarmController controller;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final (mbg, mfg, micon) = workModeStyle(row.mode);
    final d = row.device;
    final pending = d != null && store.isCommandPending(d.id);
    final canSwitch = d != null && controller.connected && !controller.emergencyLatched && d.enabled && !pending;
    final statusColor = row.isAi ? aiToneColors(row.tone).$2 : (row.on ? cs.primary : cs.onSurfaceVariant);
    return SFCard(
      onTap: onTap,
      highlighted: row.on,
      padding: const EdgeInsets.fromLTRB(14, 12, 10, 12),
      child: Row(children: <Widget>[
        AnimatedContainer(
          duration: const Duration(milliseconds: 250),
          width: 50,
          height: 50,
          decoration: BoxDecoration(
            color: row.on ? cs.primaryContainer : cs.surfaceContainerHighest,
            borderRadius: BorderRadius.circular(16),
          ),
          child: Icon(_iconFor(row), color: row.on ? cs.primary : cs.onSurfaceVariant),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: <Widget>[
            Row(children: <Widget>[
              Flexible(
                child: Text(row.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontSize: 15.5, fontWeight: FontWeight.w800)),
              ),
              const SizedBox(width: 6),
              Text(context.l10n.text('ช่อง ${row.channel}', 'Ch ${row.channel}'),
                  style: theme.textTheme.labelSmall?.copyWith(color: cs.onSurfaceVariant)),
            ]),
            const SizedBox(height: 4),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
              decoration: BoxDecoration(color: mbg, borderRadius: BorderRadius.circular(999)),
              child: Row(mainAxisSize: MainAxisSize.min, children: <Widget>[
                Icon(micon, size: 13, color: mfg),
                const SizedBox(width: 4),
                Flexible(
                  child: Text(row.modeLabel,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700, color: mfg)),
                ),
              ]),
            ),
            const SizedBox(height: 4),
            Text(row.status,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: statusColor)),
          ]),
        ),
        if (pending)
          const Padding(
            padding: EdgeInsets.all(12),
            child: SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2)),
          )
        else if (d != null && (row.mode == WorkMode.manual || row.isAi))
          Switch.adaptive(
            value: row.on,
            onChanged: canSwitch ? (v) => switchDevice(context, store, d.id, v) : null,
          )
        else
          Icon(AppIcons.chevronRight, color: cs.onSurfaceVariant),
      ]),
    );
  }
}

/// สั่งเปิด-ปิด และบอกผู้ใช้เสมอถ้าไม่สำเร็จ (เดิมสวิตช์เด้งกลับเงียบ ๆ)
Future<void> switchDevice(BuildContext context, DeviceStore store, String id, bool on, {Duration? duration}) async {
  final messenger = ScaffoldMessenger.maybeOf(context);
  final thai = Localizations.localeOf(context).languageCode == 'th';
  final ok = on && duration != null ? await store.turnOnFor(id, duration) : await store.setOutputState(id, on);
  if (ok) return;
  messenger?.showSnackBar(SnackBar(
    behavior: SnackBarBehavior.floating,
    content: Text(commandErrorText(store.lastCommandError ?? '', thai: thai)),
  ));
}

/// จัดการอุปกรณ์ 1 ตัว: เปิด-ปิดตอนนี้ + เลือกวิธีทำงาน + แก้ไข/ลบ
class DeviceManageSheet extends StatelessWidget {
  const DeviceManageSheet({
    super.key,
    required this.row,
    required this.store,
    required this.sensorStore,
    required this.controller,
    required this.ai,
    required this.hostContext,
  });

  final ChannelRow row;
  final DeviceStore store;
  final SensorStore sensorStore;
  final SmartFarmController controller;
  final AiStore ai;

  /// context ของแท็บ (ยังอยู่หลังปิดแผ่นนี้) ใช้เปิดหน้าถัดไป
  final BuildContext hostContext;

  String _t(BuildContext c, String th, String en) => c.l10n.text(th, en);

  Future<bool> _stopAi(BuildContext context) async {
    final plot = row.plot;
    if (plot == null) return true;
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text(_t(c, 'ให้ AI หยุดดูแลช่องนี้?', 'Stop the AI on this channel?')),
        content: Text(_t(c, 'อุปกรณ์ยังอยู่ แค่เปลี่ยนไปทำงานแบบที่คุณเลือกแทน',
            'The device stays; it just runs the way you choose instead.')),
        actions: <Widget>[
          TextButton(onPressed: () => Navigator.pop(c, false), child: Text(_t(c, 'ยกเลิก', 'Cancel'))),
          FilledButton(onPressed: () => Navigator.pop(c, true), child: Text(_t(c, 'ตกลง', 'OK'))),
        ],
      ),
    );
    if (ok != true) return false;
    try {
      if (plot.kind == PlotKind.mist) {
        await controller.http.setMist(<String, dynamic>{'enabled': false});
      } else {
        await controller.http.setAiPlot(<String, dynamic>{'i': plot.index, 'enabled': false});
      }
      await ai.refresh();
      return true;
    } catch (_) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text(_t(context, 'สั่งกล่องไม่สำเร็จ ลองอีกครั้ง', 'Could not reach the box. Try again.')),
        ));
      }
      return false;
    }
  }

  Future<void> _choose(BuildContext context, WorkMode pick) async {
    if (pick == row.mode) {
      if (row.isAi) _openAi(context);
      if (pick == WorkMode.schedule || pick == WorkMode.condition) _openEditor(context, pick, 3);
      return;
    }
    if (!controller.connected) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text(_t(context, 'ติดต่อกล่องไม่ได้ ลองใหม่เมื่อกล่องออนไลน์', 'The box is offline. Try again later.')),
      ));
      return;
    }
    if (pick == WorkMode.aiWater || pick == WorkMode.aiMist) {
      Navigator.of(context).pop();
      await Navigator.of(hostContext).push<void>(MaterialPageRoute<void>(
        builder: (_) => AddPlotWizard(
          ai: ai,
          store: store,
          controller: controller,
          initialChannel: row.channel,
          initialMist: row.device?.type == OutputDeviceType.fogger,
        ),
      ));
      unawaited(ai.refresh());
      return;
    }
    if (!await _stopAi(context) || !context.mounted) return;
    final d = row.device;
    if (pick == WorkMode.manual) {
      if (d != null && d.mode != OutputControlMode.manual) {
        try {
          await store.updateOutput(d.copyWith(
            mode: OutputControlMode.manual,
            schedule: d.schedule.copyWith(enabled: false),
            condition: d.condition.copyWith(enabled: false),
          ));
        } catch (_) {}
      }
      if (context.mounted) Navigator.of(context).pop();
      return;
    }
    _openEditor(context, pick, d == null ? 0 : 3);
  }

  void _openEditor(BuildContext context, WorkMode pick, int step) {
    Navigator.of(context).pop();
    showModalBottomSheet<void>(
      context: hostContext,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: Colors.transparent,
      builder: (_) => OutputDeviceDialog(
        store: store,
        sensorStore: sensorStore,
        existingDevice: row.device,
        initialMode: _controlMode(pick),
        startStep: step,
      ),
    );
  }

  void _openAi(BuildContext context) {
    final plot = row.plot;
    if (plot == null) return;
    Navigator.of(context).pop();
    Navigator.of(hostContext).push<void>(MaterialPageRoute<void>(
      builder: (_) => plot.kind == PlotKind.mist
          ? MistPage(controller: controller)
          : PlotDetailScreen(ai: ai, store: store, controller: controller, index: plot.index),
    ));
  }

  Future<void> _delete(BuildContext context) async {
    final d = row.device;
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text(_t(c, 'ลบ "${row.name}"?', 'Remove "${row.name}"?')),
        content: Text(_t(c, 'กล่องจะเลิกสั่งช่อง ${row.channel} ทั้งหมด (สายไฟยังต่ออยู่เหมือนเดิม)',
            'The box stops driving channel ${row.channel}. Wiring is unchanged.')),
        actions: <Widget>[
          TextButton(onPressed: () => Navigator.pop(c, false), child: Text(_t(c, 'ยกเลิก', 'Cancel'))),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: Theme.of(c).colorScheme.error),
            onPressed: () => Navigator.pop(c, true),
            child: Text(_t(c, 'ลบ', 'Remove')),
          ),
        ],
      ),
    );
    if (ok != true || !context.mounted) return;
    final plot = row.plot;
    try {
      if (plot != null && plot.kind == PlotKind.mist) {
        await controller.http.setMist(<String, dynamic>{'enabled': false});
      } else if (plot != null) {
        await controller.http.setAiPlot(<String, dynamic>{'i': plot.index, 'enabled': false});
      }
      if (d != null) await store.removeOutput(d.id);
      await ai.refresh();
    } catch (_) {}
    if (context.mounted) Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final d = row.device;
    return AnimatedBuilder(
      animation: Listenable.merge(<Listenable>[store, controller]),
      builder: (context, _) {
        final on = row.channel >= 1 &&
            row.channel <= controller.relays.length &&
            controller.relays[row.channel - 1].on;
        final canSwitch = d != null && controller.connected && !controller.emergencyLatched && !store.isCommandPending(d.id);
        return SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: <Widget>[
            Row(children: <Widget>[
              Container(
                width: 52,
                height: 52,
                decoration: BoxDecoration(
                  color: on ? cs.primaryContainer : cs.surfaceContainerHighest,
                  borderRadius: BorderRadius.circular(16),
                ),
                child: Icon(_iconFor(row), color: on ? cs.primary : cs.onSurfaceVariant),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: <Widget>[
                  Text(row.name, style: theme.textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w800)),
                  Text(
                    '${_t(context, 'ช่อง', 'Channel')} ${row.channel} · ${on ? _t(context, 'เปิดอยู่', 'On') : _t(context, 'ปิดอยู่', 'Off')}',
                    style: theme.textTheme.bodyMedium?.copyWith(color: on ? cs.primary : cs.onSurfaceVariant),
                  ),
                ]),
              ),
            ]),
            if (d != null) ...<Widget>[
              const SizedBox(height: 16),
              if (row.mode == WorkMode.manual) ...<Widget>[
                _RunTimePicker(
                  deviceId: d.id,
                  enabled: canSwitch,
                  leftText: autoOffText(
                    row.channel >= 1 && row.channel <= controller.relays.length
                        ? controller.relays[row.channel - 1].autoOffAt
                        : null,
                    DateTime.now(),
                    thai: Localizations.localeOf(context).languageCode == 'th',
                  ),
                  onChanged: on ? (v) => switchDevice(context, store, d.id, true, duration: v) : null,
                ),
                const SizedBox(height: 12),
              ],
              Row(children: <Widget>[
                Expanded(
                  child: SizedBox(
                    height: 52,
                    child: FilledButton.icon(
                      key: const Key('manage-on'),
                      onPressed: canSwitch && !on
                          ? () => switchDevice(context, store, d.id, true,
                              duration: row.mode == WorkMode.manual ? _RunTimePicker.chosen(d.id) : null)
                          : null,
                      icon: const Icon(AppIcons.power),
                      label: Text(_t(context, 'เปิด', 'On'), style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800)),
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: SizedBox(
                    height: 52,
                    child: OutlinedButton.icon(
                      key: const Key('manage-off'),
                      onPressed: canSwitch && on ? () => switchDevice(context, store, d.id, false) : null,
                      icon: const Icon(AppIcons.powerOff),
                      label: Text(_t(context, 'ปิด', 'Off'), style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800)),
                    ),
                  ),
                ),
              ]),
              if (row.mode != WorkMode.manual)
                Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: Text(
                    row.mode == WorkMode.condition
                        ? _t(context, 'กดปิดเองได้ทุกเมื่อ แล้วจะกลับมาทำงานเองใน 30 นาที',
                            'Switch it off any time; it resumes by itself within 30 minutes.')
                        : _t(context, 'กดเองได้ทุกเมื่อ ระบบจะกลับไปทำตามแผนเอง',
                            'Override any time; the plan resumes by itself.'),
                    style: theme.textTheme.bodySmall,
                  ),
                ),
            ],
            if (row.isAi) ...<Widget>[
              const SizedBox(height: 14),
              Material(
                color: kAiBg,
                borderRadius: BorderRadius.circular(18),
                child: InkWell(
                  borderRadius: BorderRadius.circular(18),
                  onTap: () => _openAi(context),
                  child: Padding(
                    padding: const EdgeInsets.all(14),
                    child: Row(children: <Widget>[
                      const Icon(AppIcons.sparkles, color: kAiFg),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: <Widget>[
                          Text(row.status, style: const TextStyle(fontWeight: FontWeight.w800, color: Color(0xFF04342C))),
                          Text(_t(context, 'ดูว่า AI คิดอะไร · ตั้งค่าแปลง', 'See what the AI thinks · plot settings'),
                              style: const TextStyle(fontSize: 12, color: Color(0xFF085041))),
                        ]),
                      ),
                      const Icon(AppIcons.chevronRight, color: kAiFg),
                    ]),
                  ),
                ),
              ),
            ],
            const SizedBox(height: 18),
            Text(_t(context, 'ให้ทำงานแบบไหน', 'How should it run'),
                style: theme.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w800)),
            const SizedBox(height: 8),
            for (final m in kModeChoices)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: ModeChoiceTile(
                  mode: m,
                  selected: m == row.mode || (m == WorkMode.aiWater && row.mode == WorkMode.aiMist),
                  onTap: () => _choose(context, m),
                ),
              ),
            const SizedBox(height: 6),
            Row(children: <Widget>[
              if (d != null)
                Expanded(
                  child: TextButton.icon(
                    onPressed: () => _openEditor(context, row.isAi ? WorkMode.manual : row.mode, 1),
                    icon: const Icon(AppIcons.pencil),
                    label: Text(_t(context, 'แก้ชื่อ / ช่อง', 'Rename / channel')),
                  ),
                ),
              Expanded(
                child: TextButton.icon(
                  style: TextButton.styleFrom(foregroundColor: cs.error),
                  onPressed: () => _delete(context),
                  icon: const Icon(AppIcons.trash2),
                  label: Text(_t(context, 'ลบอุปกรณ์', 'Remove')),
                ),
              ),
            ]),
          ]),
        );
      },
    );
  }
}

/// เลือกว่าเปิดเองนานแค่ไหน กล่องปิดให้เมื่อครบเวลา (กันลืมปิดปั๊ม แม้มือถือหรือเน็ตหลุด)
class _RunTimePicker extends StatefulWidget {
  const _RunTimePicker({required this.deviceId, required this.enabled, required this.leftText, this.onChanged});

  final String deviceId;
  final bool enabled;
  final String leftText;

  /// มีค่าเมื่อเปิดอยู่: เลือกเวลาใหม่ = นับใหม่ทันที
  final ValueChanged<Duration>? onChanged;

  static final Map<String, Duration> _chosen = <String, Duration>{};
  static Duration chosen(String id) => _chosen[id] ?? const Duration(minutes: 5);
  static const List<Duration> choices = <Duration>[
    Duration(minutes: 5),
    Duration(minutes: 15),
    Duration(minutes: 30),
    Duration(hours: 1),
    Duration(hours: 3),
    Duration(hours: 12),
  ];

  @override
  State<_RunTimePicker> createState() => _RunTimePickerState();
}

class _RunTimePickerState extends State<_RunTimePicker> {
  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final sel = _RunTimePicker.chosen(widget.deviceId);
    String label(Duration d) => d.inMinutes < 60
        ? context.l10n.text('${d.inMinutes} นาที', '${d.inMinutes} min')
        : context.l10n.text('${d.inHours} ชม.', '${d.inHours} h');
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: <Widget>[
      Row(children: <Widget>[
        Expanded(
          child: Text(context.l10n.text('เปิดนานแค่ไหน', 'Run for how long'),
              style: Theme.of(context).textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w800)),
        ),
        if (widget.leftText.isNotEmpty)
          Text(widget.leftText,
              key: const Key('manage-auto-off'),
              style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: cs.primary)),
      ]),
      const SizedBox(height: 8),
      Wrap(spacing: 8, runSpacing: 6, children: <Widget>[
        for (final d in _RunTimePicker.choices)
          ChoiceChip(
            key: Key('run-${d.inMinutes}'),
            label: Text(label(d)),
            selected: d == sel,
            onSelected: widget.enabled
                ? (_) {
                    setState(() => _RunTimePicker._chosen[widget.deviceId] = d);
                    widget.onChanged?.call(d);
                  }
                : null,
          ),
      ]),
      const SizedBox(height: 4),
      Text(
        context.l10n.text('กล่องปิดให้เองเมื่อครบเวลา แม้มือถือปิดหรือเน็ตหลุด',
            'The box switches it off on time, even if your phone or internet is off.'),
        style: Theme.of(context).textTheme.bodySmall,
      ),
    ]);
  }
}

const List<WorkMode> kModeChoices = <WorkMode>[
  WorkMode.manual,
  WorkMode.schedule,
  WorkMode.condition,
  WorkMode.aiWater,
];

(String, String) _modeText(BuildContext c, WorkMode m) => switch (m) {
      WorkMode.manual => (c.l10n.text('เปิด-ปิดเอง', 'By hand'),
          c.l10n.text('กดสวิตช์ในแอปเมื่อต้องการ', 'Switch it in the app when you want')),
      WorkMode.schedule => (c.l10n.text('ตามเวลา', 'On a timer'),
          c.l10n.text('เช่น ทุกวัน 06:00–06:15', 'e.g. every day 06:00–06:15')),
      WorkMode.condition => (c.l10n.text('ตามเงื่อนไข', 'By a condition'),
          c.l10n.text('เช่น ร้อนเกิน 32° ให้เปิดพัดลม', 'e.g. fan on above 32°')),
      WorkMode.aiWater || WorkMode.aiMist => (c.l10n.text('ให้ AI ช่วยรดน้ำ / พ่นหมอก', 'Let the AI water / mist'),
          c.l10n.text('บอกว่าปลูกอะไร AI ดูดิน อากาศ ฝน แล้วตัดสินใจเอง', 'Tell it the crop; it watches soil, weather and rain')),
    };

class ModeChoiceTile extends StatelessWidget {
  const ModeChoiceTile({super.key, required this.mode, required this.selected, required this.onTap});

  final WorkMode mode;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final (bg, fg, icon) = workModeStyle(mode);
    final (title, sub) = _modeText(context, mode);
    final cs = Theme.of(context).colorScheme;
    return Material(
      color: selected ? bg : cs.surface,
      borderRadius: BorderRadius.circular(18),
      child: InkWell(
        key: Key('mode-${mode.name}'),
        borderRadius: BorderRadius.circular(18),
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: selected ? fg.withValues(alpha: .5) : cs.outlineVariant, width: selected ? 1.5 : 1),
          ),
          child: Row(children: <Widget>[
            Container(
              width: 42,
              height: 42,
              decoration: BoxDecoration(color: selected ? Colors.white : bg, borderRadius: BorderRadius.circular(13)),
              child: Icon(icon, color: fg),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: <Widget>[
                Text(title, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w800)),
                Text(sub, style: Theme.of(context).textTheme.bodySmall),
              ]),
            ),
            if (selected) Icon(AppIcons.circleCheck, color: fg) else Icon(AppIcons.chevronRight, color: cs.onSurfaceVariant),
          ]),
        ),
      ),
    );
  }
}

class _ChooseModeSheet extends StatelessWidget {
  const _ChooseModeSheet();

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: <Widget>[
        Text(context.l10n.text('อุปกรณ์ใหม่จะทำงานแบบไหน?', 'How will the new device run?'),
            style: theme.textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w800)),
        const SizedBox(height: 4),
        Text(context.l10n.text('เปลี่ยนทีหลังได้เสมอ', 'You can change this later'), style: theme.textTheme.bodyMedium),
        const SizedBox(height: 14),
        for (final m in kModeChoices)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: ModeChoiceTile(mode: m, selected: false, onTap: () => Navigator.of(context).pop(m)),
          ),
      ]),
    );
  }
}

class _ModeLegend extends StatelessWidget {
  const _ModeLegend();

  @override
  Widget build(BuildContext context) {
    return Text(
      context.l10n.text(
        'แตะอุปกรณ์เพื่อเปิด-ปิด หรือเปลี่ยนวิธีทำงาน · AI เป็นตัวเลือก ไม่ต้องใช้ก็ได้',
        'Tap a device to switch it or change how it runs · the AI is optional',
      ),
      textAlign: TextAlign.center,
      style: Theme.of(context).textTheme.bodySmall,
    );
  }
}

class _Notice extends StatelessWidget {
  const _Notice({required this.icon, required this.text});
  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(color: cs.errorContainer.withValues(alpha: .5), borderRadius: BorderRadius.circular(16)),
      child: Row(children: <Widget>[
        Icon(icon, color: cs.error),
        const SizedBox(width: 10),
        Expanded(child: Text(text)),
      ]),
    );
  }
}

class _EmptyDevices extends StatelessWidget {
  const _EmptyDevices({required this.onAdd});
  final VoidCallback onAdd;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return SFCard(
      child: Column(children: <Widget>[
        const SizedBox(height: 6),
        Icon(AppIcons.plug, size: 42, color: theme.colorScheme.primary),
        const SizedBox(height: 8),
        Text(context.l10n.text('ยังไม่มีอุปกรณ์', 'No devices yet'),
            style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w800)),
        const SizedBox(height: 4),
        Text(
          context.l10n.text('เพิ่มปั๊ม ไฟ พัดลม หรือพ่นหมอก ที่ต่อกับรีเลย์ไว้', 'Add the pump, light, fan or mister wired to the relay'),
          textAlign: TextAlign.center,
        ),
        const SizedBox(height: 14),
        SizedBox(
          width: double.infinity,
          height: 52,
          child: FilledButton.icon(
            key: const Key('devices-add-first'),
            onPressed: onAdd,
            icon: const Icon(AppIcons.plus),
            label: Text(context.l10n.text('เพิ่มอุปกรณ์', 'Add device'),
                style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800)),
          ),
        ),
      ]),
    );
  }
}
