import 'dart:async';

import 'package:flutter/material.dart';

import '../core/localization/app_localizations.dart';
import '../core/theme/sf_colors.dart';
import '../services/auth_service.dart';
import '../services/cloud_farm_service.dart';
import '../widgets/friendly.dart';

/// สั่งงานกล่องผ่านอินเทอร์เน็ต (ไม่ต้องอยู่ใกล้กล่อง ไม่ต้องใช้ Wi-Fi เดียวกัน)
/// แตะช่อง: ถ้าปิดอยู่ เลือกเปิดกี่นาที (หมดเวลากล่องปิดเอง) ถ้าเปิดอยู่ แตะเพื่อปิด
class RemoteControlScreen extends StatefulWidget {
  const RemoteControlScreen({
    super.key,
    required this.cloud,
    required this.uid,
    required this.deviceId,
    this.onOpenLocal,
    this.clock,
    this.ackTimeout = const Duration(seconds: 45),
  });

  final CloudFarmService cloud;
  final String uid;
  final String deviceId;

  /// เปิดหน้าตั้งค่า/ตารางเวลาแบบเดิม (ต้องอยู่ใกล้กล่อง)
  final VoidCallback? onOpenLocal;
  final DateTime Function()? clock;
  final Duration ackTimeout;

  @override
  State<RemoteControlScreen> createState() => _RemoteControlScreenState();
}

class _Pending {
  _Pending(this.id, this.on, this.startedAt);
  final String id;
  final bool on;
  final DateTime startedAt;
}

class _RemoteControlScreenState extends State<RemoteControlScreen> {
  StreamSubscription<List<CloudDevice>>? _sub;
  Timer? _live;
  Timer? _tick;
  CloudDevice? _device;
  bool _loadFailed = false;
  final _pending = <int, _Pending>{};

  String _t(String th, String en) => context.l10n.text(th, en);
  DateTime _now() => (widget.clock ?? DateTime.now)();

  @override
  void initState() {
    super.initState();
    _sub = widget.cloud
        .watchMine(widget.uid)
        .listen(
          _onDevices,
          onError: (_) {
            if (mounted) setState(() => _loadFailed = true);
          },
        );
    _markLive();
    _live = Timer.periodic(const Duration(seconds: 45), (_) => _markLive());
    _tick = Timer.periodic(const Duration(seconds: 1), (_) => _expire());
  }

  @override
  void dispose() {
    _sub?.cancel();
    _live?.cancel();
    _tick?.cancel();
    super.dispose();
  }

  void _markLive() {
    unawaited(
      widget.cloud.markLive(widget.deviceId).catchError((Object _) {
        // บอกว่าเปิดแอปอยู่ ไม่สำเร็จก็ไม่เป็นไร กล่องแค่รับคำสั่งช้าลงเล็กน้อย
      }),
    );
  }

  void _onDevices(List<CloudDevice> list) {
    CloudDevice? d;
    for (final x in list) {
      if (x.id == widget.deviceId) d = x;
    }
    if (!mounted) return;
    final done = <int, bool>{};
    String? reason;
    if (d != null) {
      _pending.forEach((ch, p) {
        if (p.id.isNotEmpty && d!.ackId == p.id) {
          done[ch] = d.ackOk;
          if (!d.ackOk) reason = d.ackReason;
        }
      });
    }
    setState(() {
      _device = d;
      _loadFailed = false;
      for (final ch in done.keys) {
        _pending.remove(ch);
      }
    });
    if (done.isNotEmpty) {
      if (done.values.every((v) => v)) {
        _snack(_t('กล่องทำตามคำสั่งแล้ว', 'Done. The box followed your command.'));
      } else {
        _snack(_reasonText(reason));
      }
    }
  }

  void _expire() {
    if (_pending.isEmpty || !mounted) return;
    final now = _now();
    final late = _pending.entries
        .where((e) => now.difference(e.value.startedAt) > widget.ackTimeout)
        .map((e) => e.key)
        .toList();
    if (late.isEmpty) return;
    setState(() {
      for (final ch in late) {
        _pending.remove(ch);
      }
    });
    _snack(
      _t(
        'กล่องยังไม่ตอบกลับ กรุณาตรวจว่ากล่องมีไฟและมีอินเทอร์เน็ต แล้วลองใหม่',
        'The box has not replied. Check it has power and internet, then try again.',
      ),
    );
  }

  String _reasonText(String? reason) => switch (reason) {
    'emergency' => _t(
      'กล่องอยู่ในโหมดหยุดฉุกเฉิน จึงเปิดไม่ได้ กรุณาปลดล็อกที่หน้ากล่องก่อน',
      'The box is in emergency stop, so it cannot turn on. Release it at the box first.',
    ),
    'expired' => _t(
      'คำสั่งมาถึงช้าเกินไป กรุณากดอีกครั้ง',
      'The command arrived too late. Please tap again.',
    ),
    _ => _t(
      'กล่องทำตามคำสั่งไม่ได้ กรุณาลองอีกครั้ง',
      'The box could not follow the command. Please try again.',
    ),
  };

  void _snack(String text) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(text, style: const TextStyle(fontSize: 16))));
  }

  Future<void> _send(int ch, bool on, int seconds) async {
    if (_pending.containsKey(ch)) return;
    setState(() => _pending[ch] = _Pending('', on, _now()));
    try {
      final id = await widget.cloud.sendRelay(
        deviceId: widget.deviceId,
        channel: ch,
        on: on,
        seconds: seconds,
      );
      if (!mounted) return;
      setState(() => _pending[ch] = _Pending(id, on, _now()));
    } on AuthFailure catch (e) {
      if (!mounted) return;
      setState(() => _pending.remove(ch));
      _snack(
        e.code == 'permission-denied'
            ? _t(
                'ส่งคำสั่งไม่ได้ กรุณาตรวจสอบว่ากล่องยังอยู่ในบัญชีของคุณ',
                'Cannot send. Please check the box is still in your account.',
              )
            : _t(
                'ส่งคำสั่งไม่สำเร็จ กรุณาตรวจสอบอินเทอร์เน็ตของโทรศัพท์ แล้วลองอีกครั้ง',
                'Could not send. Please check the phone internet and try again.',
              ),
      );
    }
  }

  Future<void> _tap(int ch) async {
    final d = _device;
    if (d == null || _pending.containsKey(ch)) return;
    if (!d.isOnline(_now())) {
      _snack(
        _t(
          'กล่องออฟไลน์อยู่ จึงสั่งงานไม่ได้ กล่องยังทำงานตามตารางเวลาเดิมตามปกติ',
          'The box is offline, so it cannot be controlled now. It keeps its schedule.',
        ),
      );
      return;
    }
    if (d.relayOn(ch)) {
      await _send(ch, false, 30);
      return;
    }
    if (d.emergency) {
      _snack(_reasonText('emergency'));
      return;
    }
    final minutes = await showModalBottomSheet<int>(
      context: context,
      showDragHandle: true,
      builder: (c) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 4, 20, 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                _t('เปิดช่อง ${ch + 1} นานเท่าไร?', 'Turn on channel ${ch + 1} for how long?'),
                style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w900),
              ),
              const SizedBox(height: 4),
              Text(
                _t(
                  'ครบเวลาแล้วกล่องจะปิดให้เอง',
                  'The box turns it off by itself when the time is up.',
                ),
                style: const TextStyle(fontSize: 16),
              ),
              const SizedBox(height: 14),
              for (final m in const [5, 10, 30, 60]) ...[
                BigButton(
                  key: Key('remote_minutes_$m'),
                  label: _t('$m นาที', '$m minutes'),
                  icon: Icons.timer_rounded,
                  outlined: m != 10,
                  onPressed: () => Navigator.pop(c, m),
                ),
                const SizedBox(height: 10),
              ],
            ],
          ),
        ),
      ),
    );
    if (minutes == null || !mounted) return;
    await _send(ch, true, minutes * 60);
  }

  @override
  Widget build(BuildContext context) {
    final d = _device;
    final online = d != null && d.isOnline(_now());
    return Scaffold(
      appBar: AppBar(
        toolbarHeight: 72,
        title: Text(
          d?.name ?? _t('กล่องควบคุม', 'Controller'),
          style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 24),
        ),
      ),
      body: d == null
          ? Center(
              child: _loadFailed
                  ? Padding(
                      padding: const EdgeInsets.all(28),
                      child: Text(
                        _t(
                          'ยังโหลดข้อมูลไม่ได้ กรุณาตรวจสอบอินเทอร์เน็ตของโทรศัพท์',
                          'Cannot load yet. Please check the phone internet.',
                        ),
                        textAlign: TextAlign.center,
                        style: const TextStyle(fontSize: 19, height: 1.5),
                      ),
                    )
                  : const CircularProgressIndicator(),
            )
          : ListView(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 28),
              children: [
                _status(d, online),
                const SizedBox(height: 14),
                if (!online)
                  FriendlyNotice(
                    icon: Icons.cloud_off_rounded,
                    text: _t(
                      'กล่องออฟไลน์อยู่ ยังสั่งงานจากที่นี่ไม่ได้ กล่องยังรดน้ำตามตารางเวลาเดิมตามปกติ',
                      'The box is offline, so it cannot be controlled here. It keeps following its schedule.',
                    ),
                  ),
                if (online && d.emergency)
                  FriendlyNotice(
                    icon: Icons.warning_amber_rounded,
                    text: _reasonText('emergency'),
                  ),
                const SizedBox(height: 10),
                GridView.count(
                  crossAxisCount: 2,
                  shrinkWrap: true,
                  physics: const NeverScrollableScrollPhysics(),
                  mainAxisSpacing: 12,
                  crossAxisSpacing: 12,
                  childAspectRatio: 1.25,
                  children: [
                    for (var ch = 0; ch < 8; ch++) _tile(d, ch, online),
                  ],
                ),
                const SizedBox(height: 18),
                if (widget.onOpenLocal != null)
                  BigButton(
                    key: const Key('remote_open_local'),
                    label: _t('ตั้งค่าและตารางเวลา (ต้องอยู่ใกล้กล่อง)', 'Settings and schedule (near the box)'),
                    icon: Icons.tune_rounded,
                    outlined: true,
                    onPressed: widget.onOpenLocal,
                  ),
              ],
            ),
    );
  }

  Widget _status(CloudDevice d, bool online) {
    String val(double? v, String unit) => v == null ? '-' : '${v.toStringAsFixed(0)}$unit';
    return Card(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(22)),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(
                  online ? Icons.cloud_done_rounded : Icons.cloud_off_rounded,
                  color: online ? SFColors.success : Theme.of(context).colorScheme.outline,
                  size: 30,
                ),
                const SizedBox(width: 10),
                Text(
                  online ? _t('ออนไลน์', 'Online') : _t('ออฟไลน์', 'Offline'),
                  key: const Key('remote_status'),
                  style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w900),
                ),
              ],
            ),
            const SizedBox(height: 12),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceAround,
              children: [
                _metric(Icons.water_drop_rounded, _t('ดิน', 'Soil'), val(d.soil, '%'), SFColors.info),
                _metric(Icons.thermostat_rounded, _t('อุณหภูมิ', 'Temp'), val(d.temp, '°'), SFColors.warning),
                _metric(Icons.cloud_rounded, _t('อากาศชื้น', 'Humidity'), val(d.hum, '%'), SFColors.primary),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _metric(IconData icon, String label, String value, Color color) => Column(
    children: [
      Icon(icon, color: color, size: 28),
      const SizedBox(height: 4),
      Text(value, style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w900)),
      Text(label, style: const TextStyle(fontSize: 14)),
    ],
  );

  Widget _tile(CloudDevice d, int ch, bool online) {
    final on = d.relayOn(ch);
    final p = _pending[ch];
    final color = on ? SFColors.success : Theme.of(context).colorScheme.outline;
    return Card(
      key: Key('remote_ch_$ch'),
      clipBehavior: Clip.antiAlias,
      color: on ? SFColors.success.withValues(alpha: .12) : null,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(20),
        side: BorderSide(color: on ? SFColors.success : Colors.transparent, width: 2),
      ),
      child: InkWell(
        onTap: () => _tap(ch),
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Icon(Icons.power_settings_new_rounded, size: 34, color: color),
                  if (p != null)
                    const SizedBox(
                      width: 22,
                      height: 22,
                      child: CircularProgressIndicator(strokeWidth: 3),
                    ),
                ],
              ),
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    _t('ช่อง ${ch + 1}', 'Channel ${ch + 1}'),
                    style: const TextStyle(fontSize: 19, fontWeight: FontWeight.w900),
                  ),
                  Text(
                    p != null
                        ? _t('กำลังส่งคำสั่ง...', 'Sending...')
                        : on
                            ? _t('เปิดอยู่ แตะเพื่อปิด', 'On. Tap to turn off')
                            : _t('ปิดอยู่ แตะเพื่อเปิด', 'Off. Tap to turn on'),
                    key: Key('remote_state_$ch'),
                    style: TextStyle(fontSize: 15, color: color, fontWeight: FontWeight.w700),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
