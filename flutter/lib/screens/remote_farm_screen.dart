import 'dart:async';

import 'package:flutter/material.dart';

import '../core/localization/app_localizations.dart';
import '../services/auth_scope.dart';
import '../services/auth_service.dart';
import '../services/cloud_farm_service.dart';
import '../services/esp32_http_service.dart';
import '../services/firebase_cloud_farm_service.dart';
import 'account_screen.dart';

/// ดูฟาร์มจากระยะไกล (อ่านอย่างเดียว) — ต้องเข้าสู่ระบบ
/// การสั่งรีเลย์ยังทำผ่านกล่องโดยตรงเท่านั้น
class RemoteFarmScreen extends StatefulWidget {
  const RemoteFarmScreen({
    super.key,
    required this.controllerBaseUrl,
    this.cloud,
    this.box,
    this.clock,
  });

  final String controllerBaseUrl;

  /// inject ในเทสต์
  final CloudFarmService? cloud;
  final CloudBoxApi? box;
  final DateTime Function()? clock;

  @override
  State<RemoteFarmScreen> createState() => _RemoteFarmScreenState();
}

class _RemoteFarmScreenState extends State<RemoteFarmScreen> {
  CloudFarmService? _cloud;
  Stream<List<CloudDevice>>? _stream;
  String? _streamUid;
  bool _busy = false;
  String? _error, _info;
  Timer? _tick;

  String _t(String th, String en) => context.l10n.text(th, en);
  DateTime _now() => (widget.clock ?? DateTime.now)();

  @override
  void initState() {
    super.initState();
    // วาดใหม่ทุก 30 วินาที เพื่ออัปเดตสถานะออนไลน์/ออฟไลน์แม้กล่องเงียบ
    _tick = Timer.periodic(const Duration(seconds: 30), (_) {
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    _tick?.cancel();
    super.dispose();
  }

  CloudFarmService get _svc =>
      _cloud ??= widget.cloud ?? FirebaseCloudFarmService();

  Stream<List<CloudDevice>> _devices(String uid) {
    if (_stream == null || _streamUid != uid) {
      _streamUid = uid;
      _stream = _svc.watchMine(uid);
    }
    return _stream!;
  }

  String _message(AuthFailure e) {
    switch (e.code) {
      case 'box-unreachable':
        return _t(
          'ไม่พบกล่องควบคุม กรุณาเชื่อมต่อ Wi-Fi เดียวกับกล่อง แล้วลองอีกครั้ง',
          'Controller not found - join the same Wi-Fi as the controller and try again',
        );
      case 'box-old-firmware':
        return _t(
          'กล่องใช้เฟิร์มแวร์รุ่นเก่า กรุณาอัปเดตเฟิร์มแวร์ก่อน',
          'The controller firmware is too old - please update it first',
        );
      case 'box-rejected':
        return _t(
          'กล่องไม่รับการตั้งค่า กรุณาอัปเดตแอปและเฟิร์มแวร์ให้ตรงกัน',
          'The controller refused the settings - update the app and firmware',
        );
      case 'permission-denied':
        return _t(
          'กล่องนี้เชื่อมกับบัญชีอื่นอยู่ หรือยังไม่ได้ตั้งกฎฐานข้อมูล',
          'This controller belongs to another account, or the database rules are not set',
        );
      default:
        return authMessage(context, e.code, e.detail);
    }
  }

  Future<void> _link() async {
    setState(() {
      _busy = true;
      _error = null;
      _info = null;
    });
    try {
      final box =
          widget.box ??
          Esp32CloudBox(Esp32HttpService(baseUrl: widget.controllerBaseUrl));
      await linkController(
        cloud: _svc,
        box: box,
        name: _t('กล่องควบคุมฟาร์ม', 'Farm controller'),
      );
      if (mounted) {
        setState(
          () => _info = _t(
            'เชื่อมกล่องกับบัญชีแล้ว ข้อมูลจะขึ้นภายใน 1 นาทีเมื่อกล่องต่ออินเทอร์เน็ต',
            'Controller linked. Data appears within a minute once it is online',
          ),
        );
      }
    } on AuthFailure catch (e) {
      if (mounted) setState(() => _error = _message(e));
    } catch (_) {
      if (mounted) setState(() => _error = authMessage(context, 'network'));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _unlink(CloudDevice d) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text(_t('ยกเลิกการเชื่อมกล่องนี้?', 'Unlink this controller?')),
        content: Text(
          _t(
            'จะดูกล่องนี้จากระยะไกลไม่ได้อีก จนกว่าจะเชื่อมใหม่ตอนอยู่ใกล้กล่อง กล่องยังทำงานตามตารางตามปกติ',
            'You will not see it remotely until you link it again near the controller. Schedules keep running.',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(c, false),
            child: Text(_t('ยกเลิก', 'Cancel')),
          ),
          FilledButton(
            key: const Key('remote_unlink_yes'),
            onPressed: () => Navigator.pop(c, true),
            child: Text(_t('ยกเลิกการเชื่อม', 'Unlink')),
          ),
        ],
      ),
    );
    if (ok != true) return;
    try {
      await _svc.unlink(d.id);
    } on AuthFailure catch (e) {
      if (mounted) setState(() => _error = _message(e));
    }
  }

  @override
  Widget build(BuildContext context) {
    final auth = AuthScope.of(context);
    return Scaffold(
      appBar: AppBar(
        title: Text(
          _t('ดูฟาร์มจากระยะไกล', 'Remote farm view'),
          style: const TextStyle(fontWeight: FontWeight.w900),
        ),
      ),
      body: ListenableBuilder(
        listenable: auth,
        builder: (context, _) {
          final u = auth.user;
          if (!auth.available && widget.cloud == null) {
            return _padded([
              _note(
                Icons.cloud_off_rounded,
                _t(
                  'แอปนี้ยังไม่ได้เปิดระบบบัญชี จึงดูฟาร์มจากระยะไกลไม่ได้ คุณยังควบคุมกล่องผ่าน Wi-Fi ได้ตามปกติ',
                  'Accounts are not enabled in this build, so remote view is unavailable. Local control still works.',
                ),
              ),
            ]);
          }
          if (u == null) {
            return _padded([
              _note(
                Icons.lock_outline_rounded,
                _t(
                  'กรุณาเข้าสู่ระบบก่อน เพื่อดูสถานะฟาร์มเมื่ออยู่นอกบ้าน',
                  'Please sign in to see your farm while away',
                ),
              ),
              const SizedBox(height: 12),
              FilledButton.icon(
                key: const Key('remote_signin'),
                onPressed: () => Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) => const AccountScreen(),
                  ),
                ),
                icon: const Icon(Icons.login_rounded),
                label: Text(_t('เข้าสู่ระบบ', 'Sign in')),
              ),
            ]);
          }
          return StreamBuilder<List<CloudDevice>>(
            stream: _devices(u.uid),
            builder: (context, snap) {
              final list = snap.data ?? const <CloudDevice>[];
              return _padded([
                if (snap.hasError)
                  _msg(
                    _t(
                      'โหลดข้อมูลจากคลาวด์ไม่สำเร็จ กรุณาตรวจสอบอินเทอร์เน็ต',
                      'Could not load cloud data - check the internet',
                    ),
                    const Color(0xFFD32F2F),
                  ),
                if (!snap.hasData && !snap.hasError)
                  const Padding(
                    padding: EdgeInsets.all(24),
                    child: Center(child: CircularProgressIndicator()),
                  ),
                if (snap.hasData && list.isEmpty)
                  _note(
                    Icons.info_outline_rounded,
                    _t(
                      'ยังไม่มีกล่องที่เชื่อมกับบัญชีนี้ เมื่ออยู่ใกล้กล่องและแอปเชื่อมต่อกล่องอยู่ ให้กดปุ่ม "เชื่อมกล่องกับบัญชีนี้" ด้านล่าง',
                      'No controller linked yet. When you are near the controller and connected to it, tap "Link this controller" below.',
                    ),
                  ),
                for (final d in list) ...[
                  _deviceCard(d),
                  const SizedBox(height: 12),
                ],
                if (_error != null) _msg(_error!, const Color(0xFFD32F2F)),
                if (_info != null) _msg(_info!, const Color(0xFF2E7D32)),
                const SizedBox(height: 12),
                OutlinedButton.icon(
                  key: const Key('remote_link'),
                  onPressed: _busy ? null : _link,
                  icon: _busy
                      ? const SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.link_rounded),
                  label: Text(_t('เชื่อมกล่องกับบัญชีนี้', 'Link this controller')),
                ),
                const SizedBox(height: 8),
                Text(
                  _t(
                    'หน้านี้แสดงสถานะอย่างเดียว การเปิด-ปิดรีเลย์ยังทำได้เมื่อเชื่อมต่อกับกล่องโดยตรง',
                    'View only. Relays are switched when connected to the controller directly.',
                  ),
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              ]);
            },
          );
        },
      ),
    );
  }

  Widget _padded(List<Widget> children) =>
      ListView(padding: const EdgeInsets.all(16), children: children);

  Widget _note(IconData icon, String text) => Card(
    child: Padding(
      padding: const EdgeInsets.all(14),
      child: Row(
        children: [
          Icon(icon),
          const SizedBox(width: 12),
          Expanded(child: Text(text, style: const TextStyle(height: 1.5))),
        ],
      ),
    ),
  );

  Widget _msg(String text, Color color) => Padding(
    padding: const EdgeInsets.only(top: 10),
    child: Text(
      text,
      key: const Key('remote_msg'),
      style: TextStyle(color: color, height: 1.5, fontWeight: FontWeight.w600),
    ),
  );

  String _ago(DateTime? t) {
    if (t == null) return _t('ยังไม่เคยได้รับข้อมูล', 'No data yet');
    final d = _now().difference(t);
    if (d.inMinutes < 1) return _t('เมื่อสักครู่', 'just now');
    if (d.inHours < 1) {
      return _t('${d.inMinutes} นาทีที่แล้ว', '${d.inMinutes} min ago');
    }
    if (d.inDays < 1) return _t('${d.inHours} ชั่วโมงที่แล้ว', '${d.inHours} h ago');
    return _t('${d.inDays} วันที่แล้ว', '${d.inDays} days ago');
  }

  String _val(double? v, String unit) =>
      v == null ? '-' : '${v.toStringAsFixed(1)}$unit';

  Widget _deviceCard(CloudDevice d) {
    final online = d.isOnline(_now());
    final scheme = Theme.of(context).colorScheme;
    final statusColor = online ? const Color(0xFF2E7D32) : scheme.outline;
    return Card(
      key: Key('remote_device_${d.id}'),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 10, 4, 14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    d.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 17,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
                PopupMenuButton<String>(
                  key: Key('remote_menu_${d.id}'),
                  onSelected: (_) => _unlink(d),
                  itemBuilder: (_) => [
                    PopupMenuItem(
                      value: 'unlink',
                      child: Text(_t('ยกเลิกการเชื่อม', 'Unlink')),
                    ),
                  ],
                ),
              ],
            ),
            Row(
              children: [
                Icon(Icons.circle, size: 10, color: statusColor),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    '${online ? _t('ออนไลน์', 'Online') : _t('ออฟไลน์', 'Offline')} · ${_t('อัปเดตล่าสุด', 'Updated')} ${_ago(d.lastSeen)}',
                    key: Key('remote_status_${d.id}'),
                    style: TextStyle(color: statusColor, fontSize: 13),
                  ),
                ),
              ],
            ),
            if (!online && d.hasReported)
              Padding(
                padding: const EdgeInsets.only(top: 6, right: 10),
                child: Text(
                  _t(
                    'ค่าด้านล่างเป็นค่าล่าสุดก่อนกล่องขาดการเชื่อมต่อ กล่องยังทำงานตามตารางได้แม้ไม่มีอินเทอร์เน็ต',
                    'Values below are the last ones received. The controller keeps running its schedule offline.',
                  ),
                  style: const TextStyle(fontSize: 12.5, height: 1.4),
                ),
              ),
            if (d.emergency)
              Container(
                margin: const EdgeInsets.only(top: 10, right: 10),
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: const Color(0xFFFFEBEE),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Text(
                  _t('หยุดฉุกเฉินอยู่ รีเลย์ทั้งหมดถูกปิด', 'Emergency stop is on - all relays are off'),
                  key: Key('remote_emergency_${d.id}'),
                  style: const TextStyle(
                    color: Color(0xFFC62828),
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            const SizedBox(height: 12),
            Wrap(
              spacing: 18,
              runSpacing: 8,
              children: [
                _metric(Icons.water_drop_outlined, _t('ความชื้นดิน', 'Soil'), _val(d.soil, '%')),
                _metric(Icons.thermostat_rounded, _t('อุณหภูมิ', 'Temp'), _val(d.temp, '°C')),
                _metric(Icons.cloud_outlined, _t('ความชื้นอากาศ', 'Humidity'), _val(d.hum, '%')),
              ],
            ),
            const SizedBox(height: 12),
            Text(
              _t('รีเลย์', 'Relays'),
              style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13),
            ),
            const SizedBox(height: 6),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                for (var i = 0; i < 8; i++)
                  Container(
                    key: Key('remote_relay_${d.id}_$i'),
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                    decoration: BoxDecoration(
                      color: d.relayOn(i)
                          ? const Color(0xFF2E7D32)
                          : scheme.surfaceContainerHighest,
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Text(
                      'CH${i + 1} ${d.relayOn(i) ? _t('เปิด', 'ON') : _t('ปิด', 'OFF')}',
                      style: TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w700,
                        color: d.relayOn(i) ? Colors.white : scheme.onSurfaceVariant,
                      ),
                    ),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _metric(IconData icon, String label, String value) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      Icon(icon, size: 18),
      const SizedBox(width: 4),
      Text('$label ', style: const TextStyle(fontSize: 13)),
      Text(value, style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w800)),
    ],
  );
}
