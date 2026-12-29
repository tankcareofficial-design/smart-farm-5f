import 'package:flutter/material.dart';

import '../alerts/alert_rules.dart';
import '../alerts/alert_storage.dart';
import '../alerts/phone_notifier.dart';
import '../core/localization/app_localizations.dart';
import '../core/ui/app_icons.dart';
import '../core/ui/farm_kit.dart';
import '../services/auth_scope.dart';
import '../stores/settings_store.dart';

/// การแจ้งเตือน: สวิตช์หลัก เลือกเรื่องที่จะเตือน ตั้งระดับ และทดสอบ
class NotificationSettingsPage extends StatefulWidget {
  const NotificationSettingsPage({super.key, required this.store, this.notifier, this.storage});

  final SettingsStore store;

  /// inject ในเทสต์
  final PhoneNotifier? notifier;
  final AlertStorage? storage;

  @override
  State<NotificationSettingsPage> createState() => _NotificationSettingsPageState();
}

class _NotificationSettingsPageState extends State<NotificationSettingsPage> with WidgetsBindingObserver {
  late final PhoneNotifier _notifier = widget.notifier ?? LocalPhoneNotifier();
  late final AlertStorage _storage = widget.storage ?? AlertStorage();
  AlertPrefs _prefs = const AlertPrefs();
  bool? _allowed;

  String _t(String th, String en) => context.l10n.text(th, en);

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _load();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // กลับมาจากหน้าตั้งค่าของมือถือ: อ่านสิทธิ์ใหม่
    if (state == AppLifecycleState.resumed) _load();
  }

  Future<void> _load() async {
    try {
      final prefs = await _storage.loadPrefs();
      final allowed = await _notifier.allowed();
      if (!mounted) return;
      setState(() {
        _prefs = prefs;
        _allowed = allowed;
      });
    } catch (_) {}
  }

  Future<void> _save(AlertPrefs next) async {
    setState(() => _prefs = next);
    await _storage.savePrefs(next);
  }

  Future<void> _master(bool on) async {
    await widget.store.setNotificationsEnabled(on);
    if (on && _allowed != true) await _ask();
  }

  Future<void> _ask() async {
    final ok = await _notifier.requestPermission();
    if (!mounted) return;
    setState(() => _allowed = ok);
    if (!ok) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text(_t('มือถือยังไม่อนุญาต ไปที่ ตั้งค่ามือถือ > แอป > Smartfarm+ > การแจ้งเตือน แล้วเปิด',
            'Not allowed yet. Open phone Settings > Apps > Smartfarm+ > Notifications.')),
      ));
    }
  }

  Future<void> _test() async {
    if (_allowed != true) {
      await _ask();
      if (_allowed != true) return;
    }
    if (!mounted) return;
    await _notifier.show(FarmAlert(
      id: 1,
      kind: AlertKind.offline,
      title: _t('ทดสอบแจ้งเตือน', 'Test alert'),
      body: _t('มือถือเครื่องนี้รับแจ้งเตือนจากฟาร์มได้แล้ว', 'This phone can receive farm alerts.'),
    ));
  }

  Widget _kindRow(AlertKind k, IconData icon, Color color, String title, String sub, {bool last = false}) {
    final on = !_prefs.off.contains(k);
    void set(bool v) => _save(_prefs.copyWith(off: <AlertKind>{
          for (final x in _prefs.off)
            if (x != k) x,
          if (!v) k,
        }));
    return MenuRow(
      icon: icon,
      color: color,
      title: title,
      subtitle: sub,
      last: last,
      onTap: () => set(!on),
      trailing: Switch.adaptive(key: Key('notify_${k.name}'), value: on, onChanged: set),
    );
  }

  Widget _level(String label, double value, String unit, double min, double max, double step, AlertPrefs Function(double) apply, {bool last = false}) {
    void go(double d) => _save(apply((value + d).clamp(min, max)));
    return Column(children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(14, 6, 6, 6),
        child: Row(children: [
          Expanded(
            child: Text(label, style: TextStyle(color: context.titleColor, fontSize: 14.5, fontWeight: FontWeight.w700)),
          ),
          IconButton.filledTonal(
            tooltip: _t('ลด', 'Less'),
            onPressed: value <= min ? null : () => go(-step),
            icon: const Icon(Icons.remove_rounded),
          ),
          SizedBox(
            width: 66,
            child: Text('${value.round()}$unit',
                textAlign: TextAlign.center,
                style: TextStyle(color: context.titleColor, fontSize: 17, fontWeight: FontWeight.w900)),
          ),
          IconButton.filledTonal(
            tooltip: _t('เพิ่ม', 'More'),
            onPressed: value >= max ? null : () => go(step),
            icon: const Icon(AppIcons.plus),
          ),
        ]),
      ),
      if (!last) Divider(height: 1, indent: 14, endIndent: 14, color: context.borderColor),
    ]);
  }

  @override
  Widget build(BuildContext context) {
    final signedIn = AuthScope.of(context).user != null;
    return ListenableBuilder(
      listenable: widget.store,
      builder: (context, _) {
        final on = widget.store.settings.notificationsEnabled;
        final blocked = on && _allowed == false;
        return SubPage(
          title: _t('การแจ้งเตือน', 'Notifications'),
          children: [
            Panel(
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                Row(children: [
                  Container(
                    width: 48,
                    height: 48,
                    decoration: BoxDecoration(
                      color: kWater.withValues(alpha: .13),
                      borderRadius: BorderRadius.circular(15),
                    ),
                    child: const Icon(AppIcons.bellRing, color: kWater),
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text(_t('เตือนในมือถือ', 'Phone alerts'),
                          style: TextStyle(color: context.titleColor, fontSize: 16, fontWeight: FontWeight.w800)),
                      Text(
                        blocked
                            ? _t('มือถือยังไม่อนุญาต', 'Blocked by the phone')
                            : on
                                ? _t('เปิดอยู่', 'On')
                                : _t('ปิดอยู่', 'Off'),
                        key: const Key('notify_state'),
                        style: TextStyle(
                            color: blocked ? kRose : (on ? kLeaf : context.mutedColor), fontWeight: FontWeight.w700),
                      ),
                    ]),
                  ),
                  Switch.adaptive(key: const Key('notify_master'), value: on, onChanged: _master),
                ]),
                if (on) ...[
                  const SizedBox(height: 12),
                  FilledButton.tonalIcon(
                    key: const Key('notify_test'),
                    onPressed: _test,
                    icon: Icon(blocked ? AppIcons.shieldCheck : AppIcons.bellRing),
                    label: Text(blocked ? _t('ขออนุญาตแจ้งเตือน', 'Allow notifications') : _t('ลองส่งแจ้งเตือน', 'Send a test alert')),
                  ),
                ],
              ]),
            ),
            if (on && !signedIn)
              Padding(
                padding: const EdgeInsets.only(top: 12),
                child: Text(
                  _t('ต้องเข้าสู่ระบบและเชื่อมกล่องกับบัญชีก่อน จึงจะเตือนได้', 'Sign in and link the box to receive alerts.'),
                  style: const TextStyle(color: kRose, fontWeight: FontWeight.w700),
                ),
              ),
            if (on) ...[
              SectionTitle(_t('เลือกเรื่องที่จะเตือน', 'What to tell you')),
              MenuGroup(children: [
                _kindRow(AlertKind.offline, AppIcons.cloudOff, kRose, _t('กล่องขาดการติดต่อ', 'Box went offline'),
                    _t('ไฟดับหรือ Wi-Fi หลุดเกิน 10 นาที', 'Power or Wi-Fi lost for 10 minutes')),
                _kindRow(AlertKind.emergency, AppIcons.power, kRose, _t('หยุดฉุกเฉิน', 'Emergency stop'),
                    _t('มีคนกดหยุดทุกอย่าง', 'Someone stopped everything')),
                _kindRow(AlertKind.water, AppIcons.droplets, kWater, _t('น้ำในถังใกล้หมด', 'Water tank is low'),
                    _t('ต้องต่อเซ็นเซอร์ระดับน้ำ', 'Needs the water level sensor')),
                _kindRow(AlertKind.soil, AppIcons.sprout, kSoil, _t('ดินแห้งมาก', 'Soil is very dry'),
                    _t('ต้องต่อเซ็นเซอร์ความชื้นดิน', 'Needs the soil sensor')),
                _kindRow(AlertKind.soilSensor, AppIcons.unlink, kSoil, _t('เซ็นเซอร์ดินหลุด', 'Soil sensor lost'),
                    _t('เคยอ่านค่าได้แล้วหายไปเกิน 5 นาที', 'It was reading, then stopped for 5 minutes')),
                _kindRow(AlertKind.hot, AppIcons.thermometer, kSun, _t('อากาศร้อนจัด', 'Very hot'),
                    _t('ต้องต่อเซ็นเซอร์อุณหภูมิ', 'Needs the temperature sensor'),
                    last: true),
              ]),
              SectionTitle(_t('เตือนเมื่อ', 'Alert when')),
              MenuGroup(children: [
                _level(_t('น้ำในถังต่ำกว่า', 'Tank below'), _prefs.waterMin, '%', 5, 60, 5, (v) => _prefs.copyWith(waterMin: v)),
                _level(_t('ความชื้นดินต่ำกว่า', 'Soil below'), _prefs.soilMin, '%', 5, 70, 5, (v) => _prefs.copyWith(soilMin: v)),
                _level(_t('อุณหภูมิตั้งแต่', 'Temperature from'), _prefs.tempMax, '°', 28, 50, 1, (v) => _prefs.copyWith(tempMax: v),
                    last: true),
              ]),
              const SizedBox(height: 14),
              Text(
                _t('เปิดแอปอยู่: เตือนทันที · ปิดแอปแล้ว: มือถือตรวจให้ประมาณทุก 15 นาที อาจช้ากว่านั้นเมื่อมือถือประหยัดแบต\nเรื่องเดิมเตือนซ้ำไม่เกินทุก 6 ชั่วโมง',
                    'App open: right away. App closed: the phone checks about every 15 minutes, later in battery saver.\nThe same problem repeats at most every 6 hours.'),
                style: TextStyle(color: context.mutedColor, fontSize: 12.5, height: 1.5),
              ),
            ],
          ],
        );
      },
    );
  }
}
