import '../core/ui/app_icons.dart';
import 'package:flutter/material.dart';

import '../ai/ai_store.dart';
import '../controllers/smart_farm_controller.dart';
import '../core/localization/app_localizations.dart';
import '../core/ui/farm_kit.dart';
import '../devices_v2/channel_rows.dart';
import '../devices_v2/devices_tab.dart';
import '../plots/plot_view.dart';
import '../stores/device_store.dart';
import '../stores/sensor_store.dart';
import 'garden_map.dart';
import 'garden_model.dart';

/// การ์ดผังสวนบนหน้าแรก (และหน้าเต็มจอ) อ่านสถานะจริงของรีเลย์ 8 ช่อง
class GardenCard extends StatefulWidget {
  const GardenCard({
    super.key,
    required this.store,
    required this.sensorStore,
    required this.controller,
    required this.ai,
    required this.onAdd,
    this.full = false,
  });

  final DeviceStore store;
  final SensorStore sensorStore;
  final SmartFarmController controller;
  final AiStore ai;
  final VoidCallback onAdd;
  final bool full;

  @override
  State<GardenCard> createState() => _GardenCardState();
}

class _GardenCardState extends State<GardenCard> {
  bool _sound = true;

  @override
  void initState() {
    super.initState();
    GardenPrefs.loadSound().then((v) {
      if (mounted) setState(() => _sound = v);
    });
  }

  bool _relayOn(int ch) {
    final i = ch - 1;
    return i >= 0 && i < widget.controller.relays.length && widget.controller.relays[i].on;
  }

  void _openZone(BuildContext context, GardenZone z) {
    showModalBottomSheet<void>(
      context: context,
      useSafeArea: true,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => DeviceManageSheet(
        row: z.row,
        store: widget.store,
        sensorStore: widget.sensorStore,
        controller: widget.controller,
        ai: widget.ai,
        hostContext: context,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: Listenable.merge(<Listenable>[widget.store, widget.controller, widget.ai]),
      builder: (context, _) {
        final thai = Localizations.localeOf(context).languageCode == 'th';
        final rows = buildChannelRows(
          devices: widget.store.outputs,
          plots: plotSummaries(widget.ai.ai, thai: thai),
          relayOn: _relayOn,
          thai: thai,
        );
        final zones = gardenZonesFromRows(rows, thai: thai);
        final running = zones.where((z) => z.on).length;
        final rain = (widget.ai.ai?['rainProb'] as num?)?.toInt() ?? -1;
        return Panel(
          padding: const EdgeInsets.fromLTRB(10, 10, 10, 6),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              if (zones.isEmpty)
                _Empty(onAdd: widget.onAdd)
              else
                GardenMap(
                  zones: zones,
                  rainSoon: rain >= 60,
                  soundOn: _sound,
                  zoneHeight: widget.full ? 112 : 96,
                  onTapZone: (z) => _openZone(context, z),
                ),
              if (zones.isNotEmpty)
                Row(children: <Widget>[
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      running == 0
                          ? context.l10n.text('ตอนนี้ปิดทุกช่อง · แตะโซนเพื่อเปิดหรือตั้งค่า', 'All off · tap a zone to switch or set up')
                          : context.l10n.text('กำลังทำงาน $running จาก ${zones.length} ช่อง', '$running of ${zones.length} channels on'),
                      style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: context.mutedColor),
                    ),
                  ),
                  IconButton(
                    key: const Key('garden-sound'),
                    tooltip: context.l10n.text('เสียงคลิกวาล์ว', 'Valve click sound'),
                    constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
                    onPressed: () {
                      setState(() => _sound = !_sound);
                      GardenPrefs.saveSound(_sound);
                    },
                    icon: Icon(_sound ? Icons.volume_up_rounded : Icons.volume_off_rounded, color: context.mutedColor),
                  ),
                ]),
            ],
          ),
        );
      },
    );
  }
}

class _Empty extends StatelessWidget {
  const _Empty({required this.onAdd});

  final VoidCallback onAdd;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(8, 12, 8, 8),
      child: Column(children: <Widget>[
        const Icon(AppIcons.sprout, size: 44, color: kLeafLight),
        const SizedBox(height: 8),
        Text(
          context.l10n.text('ยังไม่มีอุปกรณ์ในผังสวน', 'No devices on the garden map yet'),
          style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: context.titleColor),
        ),
        const SizedBox(height: 4),
        Text(
          context.l10n.text('เพิ่มวาล์วหรือปั๊มสักตัว แล้วผังสวนจะขึ้นที่นี่', 'Add a valve or pump and it shows up here'),
          textAlign: TextAlign.center,
          style: TextStyle(fontSize: 13, color: context.mutedColor),
        ),
        const SizedBox(height: 12),
        SizedBox(
          height: 48,
          child: FilledButton.tonalIcon(
            key: const Key('garden-add'),
            onPressed: onAdd,
            icon: const Icon(AppIcons.plus),
            label: Text(context.l10n.text('เพิ่มอุปกรณ์', 'Add device')),
          ),
        ),
      ]),
    );
  }
}

/// ผังสวนเต็มจอ
class GardenScreen extends StatelessWidget {
  const GardenScreen({
    super.key,
    required this.store,
    required this.sensorStore,
    required this.controller,
    required this.ai,
    required this.onAdd,
  });

  final DeviceStore store;
  final SensorStore sensorStore;
  final SmartFarmController controller;
  final AiStore ai;
  final VoidCallback onAdd;

  @override
  Widget build(BuildContext context) {
    return SubPage(
      title: context.l10n.text('ผังสวน', 'Garden map'),
      children: <Widget>[
        GardenCard(
          full: true,
          store: store,
          sensorStore: sensorStore,
          controller: controller,
          ai: ai,
          onAdd: onAdd,
        ),
        const SizedBox(height: 12),
        Text(
          context.l10n.text(
            'แสดงสถานะจริงจากกล่องควบคุม วาล์วเปิดจริงภาพจึงขยับตาม ท่อน้ำจะไหลไปเฉพาะโซนที่เปิดอยู่',
            'Shows the real state from the control box. Pipes only flow to zones that are on.',
          ),
          style: TextStyle(fontSize: 13, color: context.mutedColor),
        ),
      ],
    );
  }
}
