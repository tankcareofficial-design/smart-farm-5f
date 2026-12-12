import 'dart:async';

import 'package:flutter/material.dart';

import '../controllers/smart_farm_controller.dart';
import '../core/localization/app_localizations.dart';
import '../models/farm_state.dart';
import '../services/farm_health_engine.dart';
import '../stores/device_store.dart';
import '../stores/sensor_store.dart';
import '../stores/settings_store.dart';
import 'crop_profiles_screen.dart';
import 'irrigation_zones_screen.dart';
import '../widgets/dashboard/dashboard_overview_widgets.dart';
import '../widgets/dashboard/live_datetime_header.dart';
import '../home/add_device_sheet.dart';
import '../home/farm_status_text.dart';
import '../home/home_widgets.dart';
import '../models/output_device.dart';

class DashboardScreen extends StatefulWidget {
  const DashboardScreen({
    super.key,
    required this.store,
    required this.sensorStore,
    required this.controller,
    required this.onNavigate,
    this.settingsStore,
  });

  final DeviceStore store;
  final SensorStore sensorStore;
  final SmartFarmController controller;
  final ValueChanged<int> onNavigate;
  final SettingsStore? settingsStore;

  @override
  State<DashboardScreen> createState() => _DashboardScreenState();
}

class _DashboardScreenState extends State<DashboardScreen> {
  static const FarmHealthEngine _healthEngine = FarmHealthEngine();

  late Listenable _dashboardListenable;
  FarmState _lastGoodState = FarmState.empty;
  Object? _lastBuildError;
  final Set<String> _busy = <String>{};
  Map<String, dynamic>? _mist;
  Timer? _mistTimer;

  @override
  void initState() {
    super.initState();
    _dashboardListenable = _createListenable();
    _refreshMist();
    _mistTimer = Timer.periodic(const Duration(seconds: 10), (_) => _refreshMist());
  }

  @override
  void dispose() {
    _mistTimer?.cancel();
    super.dispose();
  }

  // อ่านสถานะพ่นหมอกเฉพาะเมื่อมีอุปกรณ์พ่นหมอก (ไม่ยิงคำขอเปล่า)
  Future<void> _refreshMist() async {
    final hasMister = widget.store.outputs.any((d) => d.type == OutputDeviceType.fogger);
    if (!hasMister || !widget.controller.connected) return;
    try {
      final m = await widget.controller.http.getMist();
      if (mounted) setState(() => _mist = m);
    } catch (_) {
      // เฟิร์มแวร์เก่าหรือเน็ตสะดุด: แสดงแบบไม่มีสถานะพ่นหมอก
    }
  }

  String? _autoLabel(BuildContext context, OutputDevice d) {
    if (d.type == OutputDeviceType.fogger && _mist?['enabled'] == true && _mist?['channel'] == d.channel + 1) {
      return _mist?['spraying'] == true
          ? context.l10n.text('กำลังพ่นเอง', 'Misting automatically')
          : context.l10n.text('พ่นเองเมื่อร้อน', 'Mists when hot');
    }
    return switch (d.mode) {
      OutputControlMode.schedule => context.l10n.text(
        'ทำงานเอง ${d.schedule.startLabel}–${d.schedule.endLabel}',
        'Auto ${d.schedule.startLabel}–${d.schedule.endLabel}',
      ),
      OutputControlMode.automatic => context.l10n.text('ทำงานเองตามเซ็นเซอร์', 'Auto by sensor'),
      OutputControlMode.manual => null,
    };
  }

  Future<void> _toggle(BuildContext context, OutputDevice d) async {
    setState(() => _busy.add(d.id));
    final ok = await widget.store.setOutputState(d.id, !d.isOn);
    if (!mounted) return;
    setState(() => _busy.remove(d.id));
    if (!ok && context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            widget.store.lastCommandError ??
                context.l10n.text('สั่งไม่สำเร็จ ลองอีกครั้ง', 'Command failed. Try again.'),
          ),
        ),
      );
    }
  }

  Future<void> _openAddDevice(BuildContext context) async {
    if (!widget.store.controllerConnected) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          key: const Key('dashboard-controller-offline-warning'),
          content: Text(context.l10n.text(
            'ยังเพิ่มอุปกรณ์ไม่ได้ เพราะติดต่อกล่องไม่ได้ ตรวจว่ากล่องเปิดอยู่และมีสัญญาณ',
            'Cannot add a device while the box is unreachable.',
          )),
        ),
      );
      return;
    }
    final added = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: Colors.transparent,
      builder: (_) => AddDeviceSheet(store: widget.store, controller: widget.controller),
    );
    if (added == true) _refreshMist();
  }

  @override
  void didUpdateWidget(covariant DashboardScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.store != widget.store ||
        oldWidget.sensorStore != widget.sensorStore ||
        oldWidget.controller != widget.controller ||
        oldWidget.settingsStore != widget.settingsStore) {
      _dashboardListenable = _createListenable();
    }
  }

  Listenable _createListenable() => Listenable.merge(<Listenable>[
    widget.store,
    widget.sensorStore,
    widget.controller,
    if (widget.settingsStore != null) widget.settingsStore!,
  ]);

  FarmState _buildSafeState() {
    try {
      final next = FarmState.fromSources(
        controller: widget.controller,
        deviceStore: widget.store,
        sensorStore: widget.sensorStore,
      );
      _lastGoodState = next;
      _lastBuildError = null;
      return next;
    } catch (error, stackTrace) {
      _lastBuildError = error;
      FlutterError.reportError(
        FlutterErrorDetails(
          exception: error,
          stack: stackTrace,
          library: 'smart_farm.dashboard',
          context: ErrorDescription('while creating the dashboard FarmState'),
        ),
      );
      return _lastGoodState;
    }
  }

  FarmHealthResult _buildSafeHealth(FarmState state) {
    try {
      return _healthEngine.evaluate(state);
    } catch (error, stackTrace) {
      _lastBuildError = error;
      FlutterError.reportError(
        FlutterErrorDetails(
          exception: error,
          stack: stackTrace,
          library: 'smart_farm.dashboard',
          context: ErrorDescription('while evaluating farm health'),
        ),
      );
      return const FarmHealthResult(
        score: 0,
        level: FarmHealthLevel.critical,
        readiness: FarmReadinessState.needsAttention,
        confidence: 0,
        factors: <FarmHealthFactor>[],
        alerts: <String>['Dashboard data temporarily unavailable'],
        isAssessable: false,
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _dashboardListenable,
      builder: (context, _) {
        final farmState = _buildSafeState();
        final health = _buildSafeHealth(farmState);
        return Scaffold(
          body: SafeArea(
            child: RefreshIndicator(
              onRefresh: widget.controller.connected
                  ? widget.controller.refreshNow
                  : () async {},
              child: ListView(
                physics: const AlwaysScrollableScrollPhysics(),
                padding: const EdgeInsets.fromLTRB(16, 18, 16, 110),
                children: <Widget>[
                  const LiveDateTimeHeader(),
                  const SizedBox(height: 14),
                  if (_lastBuildError != null) ...<Widget>[
                    Card(
                      child: Padding(
                        padding: const EdgeInsets.all(12),
                        child: Row(
                          children: <Widget>[
                            const Icon(Icons.warning_amber_rounded),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Text(
                                context.l10n.text(
                                  'ข้อมูลบางส่วนโหลดไม่สำเร็จ กำลังแสดงข้อมูลล่าสุดที่ใช้ได้',
                                  'Some data failed to load. Showing the last usable state.',
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(height: 12),
                  ],
                  if (farmState.emergencyActive) ...<Widget>[
                    EmergencyBanner(onRelease: () => _handleEmergency(context)),
                    const SizedBox(height: 12),
                  ],
                  HomeStatusCard(
                    status: farmStatusText(
                      thai: Localizations.localeOf(context).languageCode == 'th',
                      connected: widget.controller.connected,
                      emergency: farmState.emergencyActive,
                      temperature: widget.controller.temperature,
                      humidity: widget.controller.humidity,
                      runningNames: widget.store.outputs
                          .where((d) => d.isOn)
                          .map((d) => d.name)
                          .toList(),
                      mistSpraying: _mist?['spraying'] == true,
                    ),
                    chips: <Widget>[
                      if (widget.controller.temperature != null)
                        HomeValueChip(
                          icon: Icons.thermostat_rounded,
                          label: '${widget.controller.temperature!.toStringAsFixed(1)} °C',
                        ),
                      if (widget.controller.humidity != null)
                        HomeValueChip(
                          icon: Icons.water_drop_outlined,
                          label: context.l10n.text(
                            'ชื้น ${widget.controller.humidity!.round()}%',
                            'Humidity ${widget.controller.humidity!.round()}%',
                          ),
                        ),
                      if (widget.controller.soilMoisture != null)
                        HomeValueChip(
                          icon: Icons.grass_rounded,
                          label: context.l10n.text(
                            'ดิน ${widget.controller.soilMoisture!.round()}%',
                            'Soil ${widget.controller.soilMoisture!.round()}%',
                          ),
                        ),
                    ],
                  ),
                  const SizedBox(height: 20),
                  Text(
                    context.l10n.text('อุปกรณ์', 'Devices'),
                    style: Theme.of(context).textTheme.titleLarge?.copyWith(
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  const SizedBox(height: 10),
                  GridView.count(
                    crossAxisCount: 2,
                    shrinkWrap: true,
                    physics: const NeverScrollableScrollPhysics(),
                    mainAxisSpacing: 12,
                    crossAxisSpacing: 12,
                    childAspectRatio: 1.15,
                    children: <Widget>[
                      for (final d in widget.store.outputs)
                        HomeDeviceTile(
                          key: ValueKey('home-device-${d.id}'),
                          device: d,
                          autoLabel: _autoLabel(context, d),
                          busy: _busy.contains(d.id),
                          onTap: () => _toggle(context, d),
                          onLongPress: () => widget.onNavigate(1),
                        ),
                      HomeAddTile(onTap: () => _openAddDevice(context)),
                    ],
                  ),
                  const SizedBox(height: 16),
                  SizedBox(
                    height: 54,
                    child: OutlinedButton.icon(
                      key: const Key('home-emergency'),
                      style: OutlinedButton.styleFrom(
                        foregroundColor: Theme.of(context).colorScheme.error,
                        side: BorderSide(color: Theme.of(context).colorScheme.error, width: 1.5),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
                      ),
                      onPressed: () => _handleEmergency(context),
                      icon: const Icon(Icons.power_settings_new_rounded),
                      label: Text(
                        farmState.emergencyActive
                            ? context.l10n.text('ปลดล็อกหยุดฉุกเฉิน', 'Release emergency stop')
                            : context.l10n.text('หยุดทุกอย่างทันที', 'Stop everything now'),
                        style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w800),
                      ),
                    ),
                  ),
                  const SizedBox(height: 18),
                  Card(
                    child: ExpansionTile(
                      key: const Key('home-more-tools'),
                      leading: const Icon(Icons.more_horiz_rounded),
                      title: Text(context.l10n.text('เครื่องมือเพิ่มเติม', 'More tools')),
                      subtitle: Text(context.l10n.text(
                        'ชุดค่าปลูกผัก โซนให้น้ำ และประวัติแจ้งเตือน',
                        'Crop presets, watering zones and alert history',
                      )),
                      children: <Widget>[
                        ListTile(
                          key: const Key('open-crop-presets'),
                          leading: const Icon(Icons.eco_rounded),
                          title: Text(context.l10n.text('ชุดค่าแนะนำสำหรับปลูกผัก', 'Crop growing recommendations')),
                          trailing: const Icon(Icons.chevron_right_rounded),
                          onTap: () => Navigator.of(context).push<void>(
                            MaterialPageRoute<void>(builder: (_) => const CropProfilesScreen()),
                          ),
                        ),
                        ListTile(
                          key: const Key('open-irrigation-zones'),
                          leading: const Icon(Icons.account_tree_outlined),
                          title: Text(context.l10n.text('ออกแบบโซนให้น้ำ', 'Plan watering zones')),
                          trailing: const Icon(Icons.chevron_right_rounded),
                          onTap: () => Navigator.of(context).push<void>(
                            MaterialPageRoute<void>(
                              builder: (_) => IrrigationZonesScreen(
                                existingDeviceChannels:
                                    widget.store.outputs.map((device) => device.channel).toSet(),
                              ),
                            ),
                          ),
                        ),
                        Padding(
                          padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
                          child: DashboardAlertCard(
                            alerts: health.alerts,
                            status: farmState.controllerStatus,
                            events: farmState.events,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 18),
                  const ProjectCreditCard(),
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  Future<void> _handleEmergency(BuildContext context) async {
    final active = widget.controller.emergencyLatched;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(
          active
              ? context.l10n.text(
                  'ปลดล็อกระบบฉุกเฉิน?',
                  'Release emergency stop?',
                )
              : context.l10n.text(
                  'ยืนยันหยุดฉุกเฉิน?',
                  'Confirm emergency stop?',
                ),
        ),
        content: Text(
          active
              ? context.l10n.text(
                  'รีเลย์จะไม่เปิดกลับเองหลังปลดล็อก',
                  'Relays will not turn back on automatically.',
                )
              : context.l10n.text(
                  'กล่องควบคุมจะปิดอุปกรณ์ทุกช่องและหยุดระบบอัตโนมัติ',
                  'The control box will turn off all outputs and pause automation.',
                ),
        ),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: Text(context.l10n.text('ยกเลิก', 'Cancel')),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: Text(context.l10n.text('ยืนยัน', 'Confirm')),
          ),
        ],
      ),
    );
    if (confirmed != true || !context.mounted) {
      return;
    }
    final ok = active
        ? await widget.store.releaseEmergencyStop()
        : await widget.store.emergencyStopAllOutputs();
    if (!context.mounted) {
      return;
    }
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          ok
              ? widget.controller.status
              : widget.store.lastCommandError ??
                    context.l10n.text('คำสั่งไม่สำเร็จ', 'Command failed'),
        ),
      ),
    );
  }
}
