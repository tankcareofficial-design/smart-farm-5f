import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../controllers/smart_farm_controller.dart';
import '../core/localization/app_localizations.dart';
import '../core/ui/app_icons.dart';
import '../core/ui/farm_kit.dart';
import '../home/device_reason.dart';
import '../services/esp32_http_service.dart';

/// ล็อก Wi-Fi ของกล่องด้วยรหัสสุ่มประจำกล่อง (กล่อง cloud-19 ขึ้นไป)
/// กด BOOT ที่กล่องเพื่อเปิดรหัสตั้งค่า 10 นาที เวลาเปลี่ยน Wi-Fi บ้านหรือเพิ่มจอ
class BoxWifiLockPage extends StatefulWidget {
  const BoxWifiLockPage({super.key, required this.controller});

  final SmartFarmController controller;

  @override
  State<BoxWifiLockPage> createState() => _BoxWifiLockPageState();
}

class _BoxWifiLockPageState extends State<BoxWifiLockPage> {
  Map<String, dynamic>? _ap;
  String? _error;
  bool _busy = true;

  String _t(String th, String en) => context.l10n.text(th, en);

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _send(null));
  }

  Future<void> _send(bool? lock) async {
    if (!mounted) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final ap = await widget.controller.http.boxAccessPoint(lock: lock);
      if (!mounted) return;
      setState(() => _ap = ap);
    } on Esp32HttpException catch (e) {
      if (!mounted) return;
      final thai = Localizations.localeOf(context).languageCode == 'th';
      setState(() => _error = e.statusCode == 404
          ? _t('กล่องยังไม่รองรับ อัปเดตกล่องเป็นรุ่นล่าสุดก่อน', 'Update the box firmware first.')
          : e.errorCode == 'home_only'
              ? _t('หน้านี้ใช้ได้เมื่อโทรศัพท์อยู่ Wi-Fi เดียวกับกล่องเท่านั้น', 'Connect your phone to the same Wi-Fi as the box.')
              : commandErrorText(e.message, thai: thai));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _toggle(bool lock) async {
    if (lock) {
      final ok = await showDialog<bool>(
        context: context,
        builder: (c) => AlertDialog(
          title: Text(_t('ล็อก Wi-Fi ของกล่อง?', 'Lock the box Wi-Fi?')),
          content: Text(_t(
              'กล่องจะเปลี่ยนไปใช้รหัสเฉพาะของเครื่องนี้ใน 10 วินาที โทรศัพท์ที่ต่อ Wi-Fi ของกล่องโดยตรงต้องใส่รหัสใหม่ จอหน้าตู้ที่จับคู่แล้วเปลี่ยนให้เอง ถ้าจอยังไม่จับคู่ ให้จับคู่ก่อน',
              'The box switches to its own password in 10 seconds. Phones joined directly to the box Wi-Fi need the new password. A paired screen updates by itself; pair it first if you have not.')),
          actions: [
            TextButton(onPressed: () => Navigator.pop(c, false), child: Text(_t('ยกเลิก', 'Cancel'))),
            FilledButton(onPressed: () => Navigator.pop(c, true), child: Text(_t('ล็อก', 'Lock'))),
          ],
        ),
      );
      if (ok != true) return;
    }
    await _send(lock);
  }

  Widget _row(String label, String value, {bool copy = false}) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 6),
        child: Row(children: [
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(label, style: TextStyle(color: context.mutedColor, fontSize: 13)),
              SelectableText(value,
                  style: TextStyle(color: context.titleColor, fontSize: 20, fontWeight: FontWeight.w800)),
            ]),
          ),
          if (copy)
            IconButton(
              tooltip: _t('คัดลอก', 'Copy'),
              icon: const Icon(Icons.copy_rounded),
              onPressed: () {
                Clipboard.setData(ClipboardData(text: value));
                ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(_t('คัดลอกแล้ว', 'Copied'))));
              },
            ),
        ]),
      );

  @override
  Widget build(BuildContext context) {
    final ap = _ap;
    final locked = ap?['locked'] == true;
    return SubPage(
      title: _t('ล็อก Wi-Fi ของกล่อง', 'Lock the box Wi-Fi'),
      children: [
        if (_busy && ap == null)
          const Padding(padding: EdgeInsets.all(40), child: Center(child: CircularProgressIndicator())),
        if (_error != null) ...[
          Panel(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(_error!, style: TextStyle(color: context.titleColor, fontSize: 15, height: 1.45)),
              const SizedBox(height: 10),
              OutlinedButton(onPressed: _busy ? null : () => _send(null), child: Text(_t('ลองอีกครั้ง', 'Try again'))),
            ]),
          ),
          const SizedBox(height: 12),
        ],
        if (ap != null) ...[
          Panel(
            highlighted: locked,
            child: SwitchListTile.adaptive(
              key: const Key('ap_lock'),
              contentPadding: EdgeInsets.zero,
              value: locked,
              onChanged: _busy ? null : _toggle,
              title: Text(locked ? _t('ล็อกอยู่', 'Locked') : _t('ยังไม่ล็อก', 'Not locked'),
                  style: TextStyle(color: context.titleColor, fontSize: 18, fontWeight: FontWeight.w800)),
              subtitle: Text(
                  locked
                      ? _t('ใช้รหัสเฉพาะของกล่องนี้', 'Uses a password unique to this box')
                      : _t('ใช้รหัสตั้งค่าที่เหมือนกันทุกกล่อง คนใกล้เคียงอาจต่อเข้ามาได้',
                          'Uses the shared setup password; people nearby could join'),
                  style: TextStyle(color: context.mutedColor)),
            ),
          ),
          const SizedBox(height: 12),
          Panel(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              _row(_t('ชื่อ Wi-Fi', 'Wi-Fi name'), '${ap['ssid'] ?? '-'}'),
              _row(_t('รหัสผ่าน', 'Password'), '${ap['password'] ?? '-'}', copy: true),
              if (locked) ...[
                const SizedBox(height: 6),
                Text(
                    _t('จดหรือถ่ายรูปรหัสนี้เก็บไว้ ถ้าลืม กดปุ่ม BOOT ที่กล่อง 1 ครั้ง รหัสตั้งค่าเดิมจะใช้ได้ 10 นาที',
                        'Keep a copy. If you forget it, press BOOT on the box once: the setup password works for 10 minutes.'),
                    style: TextStyle(color: context.mutedColor, fontSize: 14, height: 1.45)),
              ],
            ]),
          ),
        ],
      ],
    );
  }
}
