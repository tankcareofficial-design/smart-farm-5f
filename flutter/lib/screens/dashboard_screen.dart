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
import '../core/widgets/sf_card.dart';
import '../core/widgets/sf_motion.dart';
import '../widgets/dashboard/dashboard_data_widgets.dart';
import '../ai/ai_home_card.dart';
import '../ai/ai_store.dart';
import '../plots/home_plots_preview.dart';
import '../plots/plot_view.dart';
import '../ai/ai_live_page.dart';

class DashboardScreen extends StatefulWidget {
  const DashboardScreen({
    super.key,
    required this.store,
    required this.sensorStore,
    required this.controller,
    required this.onNavigate,
    this.settingsStore,
    this.aiStore,
  });

  final DeviceStore store;
  final SensorStore sensorStore;
  final SmartFarmController controller;
  final ValueChanged<int> onNavigate;
  final SettingsStore? settingsStore;
  final AiStore? aiStore;

  @override
  State<DashboardScreen> createState() => _DashboardScreenState();
}

class _DashboardScreenState extends State<DashboardScreen> {
  static const FarmHealthEngine _healthEngine = FarmHealthEngine();

  late Listenable _dashboardListenable;
  FarmState _lastGoodState = FarmState.empty;
  Object? _lastBuildError;

  @override
  void initState() {
    super.initState();
    _dashboardListenable = _createListenable();
  }

  Map<String, dynamic>? get _ai => widget.aiStore?.ai;
  Map<String, dynamic>? get _mist => widget.aiStore?.mist;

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
    if (added == true) unawaited(widget.aiStore?.refresh());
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
    if (widget.aiStore != null) widget.aiStore!,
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
                  const FadeSlideIn(child: LiveDateTimeHeader()),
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
                  Builder(builder: (context) {
                    final st = farmStatusText(
                      thai: Localizations.localeOf(context).languageCode == 'th',
                      connected: widget.controller.connected,
                      emergency: farmState.emergencyActive,
                      temperature: widget.controller.temperature,
                      humidity: widget.controller.humidity,
                      runningNames: widget.store.outputs.where((d) => d.isOn).map((d) => d.name).toList(),
                      mistSpraying: _mist?['spraying'] == true,
                    );
                    return FadeSlideIn(
                      delayMs: 40,
                      child: DashboardHeroCard(
                        state: farmState,
                        health: health,
                        controllerName: widget.settingsStore?.settings.controllerName ?? farmState.identity.displayName,
                        statusLine: st.headline,
                        statusDetail: st.detail,
                        temperature: widget.controller.temperature,
                        humidity: widget.controller.humidity,
                        soil: widget.controller.soilMoisture,
                      ),
                    );
                  }),
                  const SizedBox(height: 12),
                  FadeSlideIn(
                    delayMs: 90,
                    child: AiHomeCard(
                      ai: _ai,
                      available: widget.aiStore?.available ?? true,
                      onOpen: () => Navigator.of(context).push<void>(
                        MaterialPageRoute<void>(builder: (_) => AiLivePage(controller: widget.controller)),
                      ),
                    ),
                  ),
                  if (widget.aiStore != null) ...<Widget>[
                    FadeSlideIn(
                      delayMs: 105,
                      child: SFSectionTitle(
                        context.l10n.text('แปลงของฉัน', 'My plots'),
                        action: context.l10n.text('ดูทั้งหมด', 'View all'),
                        onAction: () => widget.onNavigate(1),
                      ),
                    ),
                    FadeSlideIn(
                      delayMs: 110,
                      child: HomePlotsPreview(
                        plots: plotSummaries(_ai, thai: Localizations.localeOf(context).languageCode == 'th'),
                        onOpen: () => widget.onNavigate(1),
                      ),
                    ),
                  ],
                  FadeSlideIn(
                    delayMs: 120,
                    child: SFSectionTitle(
                      context.l10n.text('อุปกรณ์', 'Devices'),
                      action: context.l10n.text('ตั้งค่าอุปกรณ์', 'Manage'),
                      onAction: () => widget.onNavigate(1),
                    ),
                  ),
                  FadeSlideIn(
                    delayMs: 160,
                    child: DashboardDevicePreview(
                      store: widget.store,
                      controller: widget.controller,
                      onAdd: () => _openAddDevice(context),
                    ),
                  ),
                  FadeSlideIn(
                    delayMs: 220,
                    child: SFSectionTitle(
                      context.l10n.text('สภาพแวดล้อม', 'Environment'),
                      action: context.l10n.text('ดูทั้งหมด', 'View all'),
                      onAction: () => widget.onNavigate(2),
                    ),
                  ),
                  FadeSlideIn(
                    delayMs: 260,
                    child: DashboardSensorGrid(
                      store: widget.sensorStore,
                      state: farmState,
                      onAdd: () => widget.onNavigate(2),
                    ),
                  ),
                  const SizedBox(height: 18),
                  FadeSlideIn(
                    delayMs: 300,
                    child: SizedBox(
                      height: 54,
                      child: OutlinedButton.icon(
                        key: const Key('home-emergency'),
                        style: OutlinedButton.styleFrom(
                          foregroundColor: Theme.of(context).colorScheme.error,
                          side: BorderSide(color: Theme.of(context).colorScheme.error.withValues(alpha: .6)),
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
                        ),
                        onPressed: () => _handleEmergency(context),
                        icon: const Icon(Icons.power_settings_new_rounded),
                        label: Text(
                          farmState.emergencyActive
                              ? context.l10n.text('ปลดล็อกหยุดฉุกเฉิน', 'Release emergency stop')
                              : context.l10n.text('หยุดทุกอย่างทันที', 'Stop everything now'),
                          style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 14),
                  FadeSlideIn(
                    delayMs: 340,
                    child: SFCard(
                      padding: EdgeInsets.zero,
                      child: Theme(
                        data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
                        child: ExpansionTile(
                          key: const Key('home-more-tools'),
                          leading: const Icon(Icons.widgets_outlined),
                          title: Text(context.l10n.text('เครื่องมือเพิ่มเติม', 'More tools'),
                              style: const TextStyle(fontWeight: FontWeight.w800)),
                          subtitle: Text(context.l10n.text(
                            'ความพร้อมระบบ ชุดค่าปลูกผัก โซนให้น้ำ แจ้งเตือน',
                            'System readiness, crop presets, zones, alerts',
                          )),
                          childrenPadding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
                          children: <Widget>[
                            FarmHealthCard(result: health),
                            const SizedBox(height: 8),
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
                                    existingDeviceChannels: widget.store.outputs.map((d) => d.channel).toSet(),
                                  ),
                                ),
                              ),
                            ),
                            DashboardAlertCard(
                              alerts: health.alerts,
                              status: farmState.controllerStatus,
                              events: farmState.events,
                            ),
                          ],
                        ),
                      ),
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
