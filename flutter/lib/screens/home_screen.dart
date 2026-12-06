import 'dart:async';

import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;

import '../core/localization/app_localizations.dart';
import '../core/theme/sf_colors.dart';
import '../services/auth_scope.dart';
import '../services/cloud_farm_service.dart';
import '../services/cloud_tunnel.dart';
import '../services/firestore_tunnel_transport.dart';
import '../services/firebase_cloud_farm_service.dart';
import '../stores/settings_store.dart';
import '../widgets/friendly.dart';
import 'account_screen.dart';
import 'add_controller_screen.dart';
import 'main_screen.dart';

/// หน้าแรกหลังเข้าสู่ระบบ: "ฟาร์มของฉัน" (แบบแอปกล้อง)
/// แตะการ์ดเพื่อเปิดหน้าควบคุมกล่อง, ปุ่มใหญ่ "เพิ่มกล่อง"
class HomeScreen extends StatefulWidget {
  const HomeScreen({
    super.key,
    required this.settingsStore,
    this.cloud,
    this.clock,
    this.openAdd,
    this.openController,
    this.probeLocal,
    this.tunnel,
  });

  final SettingsStore settingsStore;

  /// inject ในเทสต์
  final CloudFarmService? cloud;
  final DateTime Function()? clock;
  final Future<AddedController?> Function(BuildContext context)? openAdd;
  final void Function(BuildContext context, CloudDevice device)? openController;

  /// inject ในเทสต์: ตรวจว่าอยู่ใกล้กล่องไหม / สร้างท่อเน็ต
  final Future<bool> Function(String baseUrl)? probeLocal;
  final TunnelTransport Function(String deviceId)? tunnel;

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  late final CloudFarmService _cloud = widget.cloud ?? FirebaseCloudFarmService();
  Stream<List<CloudDevice>>? _stream;
  String? _uid;
  Timer? _tick;

  String _t(String th, String en) => context.l10n.text(th, en);
  DateTime _now() => (widget.clock ?? DateTime.now)();

  @override
  void initState() {
    super.initState();
    _tick = Timer.periodic(const Duration(seconds: 30), (_) {
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    _tick?.cancel();
    super.dispose();
  }

  Stream<List<CloudDevice>> _devices(String uid) {
    if (_stream == null || _uid != uid) {
      _uid = uid;
      _stream = _cloud.watchMine(uid);
    }
    return _stream!;
  }

  Future<void> _add() async {
    final result = await (widget.openAdd?.call(context) ??
        Navigator.of(context).push<AddedController>(
          MaterialPageRoute(builder: (_) => const AddControllerScreen()),
        ));
    if (result == null || !mounted) return;
    await widget.settingsStore.saveRealController(
      controllerId: result.deviceId,
      controllerName: result.name,
      wifiName: result.wifiName,
      controllerBaseUrl: result.stationIp.isEmpty ? null : 'http://${result.stationIp}',
    );
  }

  /// ใกล้กล่อง (Wi-Fi เดียวกัน) -> คุยตรง ไกลกล่อง -> คุยผ่านอินเทอร์เน็ต (Firebase)
  /// เปิดแอปเดิม (หน้าหลัก/อุปกรณ์/เซ็นเซอร์/ตั้งค่า) เหมือนกันทั้งสองแบบ
  Future<bool> _reachable(String url) async {
    if (widget.probeLocal != null) return widget.probeLocal!(url);
    try {
      final r = await http
          .get(Uri.parse('$url/api/device'))
          .timeout(const Duration(milliseconds: 1500));
      return r.statusCode == 200;
    } catch (_) {
      return false;
    }
  }

  Future<void> _open(CloudDevice d) async {
    if (widget.openController != null) {
      widget.openController!(context, d);
      return;
    }
    final nav = Navigator.of(context);
    final uid = AuthScope.of(context).user?.uid;
    final saved = widget.settingsStore.settings;
    final ip = d.ip.isNotEmpty
        ? d.ip
        : (saved.controllerId == d.id
              ? Uri.tryParse(saved.controllerBaseUrl)?.host ?? ''
              : '');
    final near = ip.isNotEmpty && await _reachable('http://$ip');
    if (!mounted) return;
    if (near) {
      await widget.settingsStore.saveRealController(
        controllerId: d.id,
        controllerName: d.name,
        wifiName: saved.wifiName ?? '',
        controllerBaseUrl: 'http://$ip',
      );
      if (!mounted) return;
      await nav.push<void>(
        MaterialPageRoute<void>(
          builder: (_) => MainScreen(settingsStore: widget.settingsStore),
        ),
      );
      return;
    }
    if (!d.isOnline(_now()) || uid == null) {
      _snack(
        _t(
          'กล่องออฟไลน์อยู่ จึงเปิดจากระยะไกลไม่ได้ กล่องยังทำงานตามตารางเวลาเดิมตามปกติ',
          'The box is offline, so it cannot be opened remotely. It keeps following its schedule.',
        ),
      );
      return;
    }
    await nav.push<void>(
      MaterialPageRoute<void>(
        builder: (_) => MainScreen(
          settingsStore: widget.settingsStore,
          cloudRoute: CloudRoute(
            deviceId: d.id,
            name: d.name,
            transport: widget.tunnel?.call(d.id) ?? FirestoreTunnelTransport(d.id),
            markLive: () => _cloud.markLive(d.id),
          ),
        ),
      ),
    );
  }

  Future<void> _rename(CloudDevice d) async {
    final ctrl = TextEditingController(text: d.name);
    final name = await showDialog<String>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text(_t('เปลี่ยนชื่อกล่อง', 'Rename box')),
        content: TextField(
          controller: ctrl,
          autofocus: true,
          maxLength: 40,
          style: const TextStyle(fontSize: 19),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(c),
            child: Text(_t('ยกเลิก', 'Cancel'), style: const TextStyle(fontSize: 17)),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(c, ctrl.text.trim()),
            child: Text(_t('บันทึก', 'Save'), style: const TextStyle(fontSize: 17)),
          ),
        ],
      ),
    );
    ctrl.dispose();
    if (name == null || name.isEmpty || name == d.name) return;
    try {
      await _cloud.rename(d.id, name);
    } catch (_) {
      if (!mounted) return;
      _snack(_t('บันทึกชื่อไม่สำเร็จ กรุณาลองอีกครั้ง', 'Could not save. Please try again.'));
    }
  }

  Future<void> _remove(CloudDevice d) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text(_t('นำกล่องออกจากบัญชี?', 'Remove this box?')),
        content: Text(
          _t(
            'กล่องยังทำงานตามตารางเวลาตามปกติ แต่จะไม่แสดงในแอปนี้ หากต้องการใช้อีกครั้ง ให้กด "เพิ่มกล่อง" ใหม่',
            'The box keeps its schedule but will not show here. Add it again any time.',
          ),
          style: const TextStyle(fontSize: 17, height: 1.5),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(c, false),
            child: Text(_t('ยกเลิก', 'Cancel'), style: const TextStyle(fontSize: 17)),
          ),
          FilledButton(
            key: const Key('home_remove_yes'),
            style: FilledButton.styleFrom(backgroundColor: SFColors.danger),
            onPressed: () => Navigator.pop(c, true),
            child: Text(_t('นำออก', 'Remove'), style: const TextStyle(fontSize: 17)),
          ),
        ],
      ),
    );
    if (ok != true) return;
    try {
      await _cloud.unlink(d.id);
    } catch (_) {
      if (!mounted) return;
      _snack(_t('นำออกไม่สำเร็จ กรุณาลองอีกครั้ง', 'Could not remove. Please try again.'));
    }
  }

  void _snack(String text) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(text, style: const TextStyle(fontSize: 16))),
    );
  }

  @override
  Widget build(BuildContext context) {
    final auth = AuthScope.of(context);
    final u = auth.user;
    return Scaffold(
      appBar: AppBar(
        toolbarHeight: 72,
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              _t('ฟาร์มของฉัน', 'My farm'),
              style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 24),
            ),
            if (u != null)
              Text(
                _t('สวัสดี คุณ${u.name}', 'Hello, ${u.name}'),
                style: const TextStyle(fontSize: 15),
              ),
          ],
        ),
        actions: [
          IconButton(
            key: const Key('home_account'),
            iconSize: 30,
            tooltip: _t('บัญชีของฉัน', 'My account'),
            onPressed: () => Navigator.of(context).push(
              MaterialPageRoute<void>(builder: (_) => const AccountScreen()),
            ),
            icon: const Icon(Icons.account_circle_rounded),
          ),
          const SizedBox(width: 6),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        key: const Key('home_add'),
        onPressed: _add,
        icon: const Icon(Icons.add_rounded, size: 30),
        label: Text(
          _t('เพิ่มกล่อง', 'Add box'),
          style: const TextStyle(fontSize: 19, fontWeight: FontWeight.w800),
        ),
      ),
      body: u == null
          ? const SizedBox.shrink()
          : StreamBuilder<List<CloudDevice>>(
              stream: _devices(u.uid),
              builder: (context, snap) {
                if (snap.hasError) {
                  return _centered([
                    const FriendlyPulse(icon: Icons.wifi_off_rounded, color: SFColors.warning, ripple: false),
                    Text(
                      _t(
                        'ยังโหลดข้อมูลไม่ได้\nกรุณาตรวจสอบอินเทอร์เน็ตของโทรศัพท์',
                        'Cannot load yet.\nPlease check the phone internet.',
                      ),
                      textAlign: TextAlign.center,
                      style: const TextStyle(fontSize: 19, height: 1.5),
                    ),
                  ]);
                }
                if (!snap.hasData) {
                  return const Center(child: CircularProgressIndicator());
                }
                final list = snap.data!;
                if (list.isEmpty) {
                  return _centered([
                    const FriendlyPulse(icon: Icons.eco_rounded),
                    Text(
                      _t('ยังไม่มีกล่องควบคุม', 'No controller yet'),
                      key: const Key('home_empty'),
                      textAlign: TextAlign.center,
                      style: const TextStyle(fontSize: 24, fontWeight: FontWeight.w900),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      _t(
                        'กดปุ่ม "เพิ่มกล่อง" ด้านล่าง\nแอปจะพาทำทีละขั้นตอน',
                        'Tap "Add box" below.\nThe app will guide you step by step.',
                      ),
                      textAlign: TextAlign.center,
                      style: const TextStyle(fontSize: 18, height: 1.5),
                    ),
                  ]);
                }
                return ListView.separated(
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 110),
                  itemCount: list.length,
                  separatorBuilder: (_, i) => const SizedBox(height: 14),
                  itemBuilder: (context, i) => _AppearIn(
                    delayMs: 60 * i,
                    child: FarmCard(
                      device: list[i],
                      now: _now(),
                      onTap: () => _open(list[i]),
                      onRename: () => _rename(list[i]),
                      onRemove: () => _remove(list[i]),
                    ),
                  ),
                );
              },
            ),
    );
  }

  Widget _centered(List<Widget> children) => Center(
    child: SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(28, 16, 28, 110),
      child: Column(mainAxisSize: MainAxisSize.min, children: children),
    ),
  );
}

/// การ์ดเลื่อนขึ้นตอนแสดงครั้งแรก
class _AppearIn extends StatelessWidget {
  const _AppearIn({required this.child, this.delayMs = 0});
  final Widget child;
  final int delayMs;

  @override
  Widget build(BuildContext context) {
    if (MediaQuery.maybeDisableAnimationsOf(context) ?? false) return child;
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: 1),
      duration: Duration(milliseconds: 420 + delayMs),
      curve: Curves.easeOutCubic,
      builder: (context, v, c) => Opacity(
        opacity: v,
        child: Transform.translate(offset: Offset(0, 24 * (1 - v)), child: c),
      ),
      child: child,
    );
  }
}

/// การ์ดกล่องหนึ่งใบ (ตัวใหญ่ อ่านง่าย)
class FarmCard extends StatelessWidget {
  const FarmCard({
    super.key,
    required this.device,
    required this.now,
    this.onTap,
    this.onRename,
    this.onRemove,
  });

  final CloudDevice device;
  final DateTime now;
  final VoidCallback? onTap;
  final VoidCallback? onRename;
  final VoidCallback? onRemove;

  @override
  Widget build(BuildContext context) {
    String t(String th, String en) => context.l10n.text(th, en);
    final d = device;
    final online = d.isOnline(now);
    final scheme = Theme.of(context).colorScheme;
    final statusColor = online ? SFColors.success : scheme.outline;
    final onCount = List.generate(8, d.relayOn).where((v) => v).length;

    String ago(DateTime? at) {
      if (at == null) return t('ยังไม่ได้รับข้อมูล', 'No data yet');
      final diff = now.difference(at);
      if (diff.inMinutes < 1) return t('เมื่อสักครู่', 'just now');
      if (diff.inHours < 1) return t('${diff.inMinutes} นาทีที่แล้ว', '${diff.inMinutes} min ago');
      if (diff.inDays < 1) return t('${diff.inHours} ชั่วโมงที่แล้ว', '${diff.inHours} h ago');
      return t('${diff.inDays} วันที่แล้ว', '${diff.inDays} days ago');
    }

    String val(double? v, String unit) => v == null ? '-' : '${v.toStringAsFixed(0)}$unit';

    return Card(
      key: Key('farm_card_${d.id}'),
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(22)),
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(18, 14, 6, 18),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Container(
                    width: 52,
                    height: 52,
                    decoration: BoxDecoration(
                      color: SFColors.primary.withValues(alpha: .12),
                      borderRadius: BorderRadius.circular(16),
                    ),
                    child: const Icon(Icons.yard_rounded, color: SFColors.primary, size: 32),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          d.name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(fontSize: 21, fontWeight: FontWeight.w900),
                        ),
                        const SizedBox(height: 2),
                        Row(
                          children: [
                            _LiveDot(color: statusColor, live: online),
                            const SizedBox(width: 6),
                            Flexible(
                              child: Text(
                                online
                                    ? t('ออนไลน์', 'Online')
                                    : '${t('ออฟไลน์', 'Offline')} · ${ago(d.lastSeen)}',
                                key: Key('farm_status_${d.id}'),
                                style: TextStyle(
                                  color: statusColor,
                                  fontSize: 16,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                  PopupMenuButton<int>(
                    key: Key('farm_menu_${d.id}'),
                    iconSize: 30,
                    onSelected: (v) {
                      if (v == 0) {
                        onRename?.call();
                      } else {
                        onRemove?.call();
                      }
                    },
                    itemBuilder: (_) => [
                      PopupMenuItem(
                        value: 0,
                        child: Text(t('เปลี่ยนชื่อ', 'Rename'), style: const TextStyle(fontSize: 18)),
                      ),
                      PopupMenuItem(
                        value: 1,
                        child: Text(
                          t('นำออกจากบัญชี', 'Remove'),
                          style: const TextStyle(fontSize: 18, color: SFColors.danger),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
              if (d.emergency) ...[
                const SizedBox(height: 12),
                Padding(
                  padding: const EdgeInsets.only(right: 12),
                  child: FriendlyNotice(
                    key: Key('farm_emergency_${d.id}'),
                    error: true,
                    icon: Icons.warning_amber_rounded,
                    text: t(
                      'หยุดฉุกเฉินอยู่ อุปกรณ์ทั้งหมดถูกปิด',
                      'Emergency stop is on. All outputs are off.',
                    ),
                  ),
                ),
              ],
              const SizedBox(height: 14),
              Padding(
                padding: const EdgeInsets.only(right: 12),
                child: Row(
                  children: [
                    _Metric(icon: Icons.water_drop_rounded, color: SFColors.info, label: t('ดิน', 'Soil'), value: val(d.soil, '%')),
                    _Metric(icon: Icons.thermostat_rounded, color: SFColors.warning, label: t('อุณหภูมิ', 'Temp'), value: val(d.temp, '°')),
                    _Metric(icon: Icons.cloud_rounded, color: SFColors.secondary, label: t('อากาศชื้น', 'Humidity'), value: val(d.hum, '%')),
                  ],
                ),
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Icon(
                    onCount > 0 ? Icons.power_rounded : Icons.power_off_rounded,
                    color: onCount > 0 ? SFColors.success : scheme.outline,
                  ),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      onCount > 0
                          ? t('เปิดอยู่ $onCount อุปกรณ์', '$onCount outputs on')
                          : t('ปิดทุกอุปกรณ์', 'All outputs off'),
                      key: Key('farm_relays_${d.id}'),
                      style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w700),
                    ),
                  ),
                  Text(
                    t('แตะเพื่อควบคุม', 'Tap to control'),
                    style: TextStyle(fontSize: 15, color: scheme.primary, fontWeight: FontWeight.w700),
                  ),
                  Icon(Icons.chevron_right_rounded, color: scheme.primary),
                  const SizedBox(width: 8),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Metric extends StatelessWidget {
  const _Metric({required this.icon, required this.color, required this.label, required this.value});
  final IconData icon;
  final Color color;
  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Expanded(
      child: Container(
        margin: const EdgeInsets.only(right: 8),
        padding: const EdgeInsets.symmetric(vertical: 10),
        decoration: BoxDecoration(
          color: color.withValues(alpha: .10),
          borderRadius: BorderRadius.circular(14),
        ),
        child: Column(
          children: [
            Icon(icon, color: color, size: 26),
            const SizedBox(height: 2),
            Text(value, style: const TextStyle(fontSize: 21, fontWeight: FontWeight.w900)),
            Text(label, style: const TextStyle(fontSize: 14)),
          ],
        ),
      ),
    );
  }
}

/// จุดสถานะ: ตอนออนไลน์จะกะพริบเบา ๆ
class _LiveDot extends StatefulWidget {
  const _LiveDot({required this.color, required this.live});
  final Color color;
  final bool live;

  @override
  State<_LiveDot> createState() => _LiveDotState();
}

class _LiveDotState extends State<_LiveDot> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1400),
  );

  void _sync() {
    final still = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    if (widget.live && !still) {
      if (!_c.isAnimating) _c.repeat(reverse: true);
    } else {
      _c.stop();
      _c.value = 1;
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _sync();
  }

  @override
  void didUpdateWidget(_LiveDot old) {
    super.didUpdateWidget(old);
    _sync();
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => FadeTransition(
    opacity: Tween(begin: .35, end: 1.0).animate(_c),
    child: Icon(Icons.circle, size: 12, color: widget.color),
  );
}
