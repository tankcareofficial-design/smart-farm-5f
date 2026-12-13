import '../core/ui/app_icons.dart';
import 'dart:async';

import 'package:flutter/material.dart';

import '../controllers/smart_farm_controller.dart';
import '../core/localization/app_localizations.dart';
import '../services/esp32_http_service.dart';

/// เหตุผลล่าสุดของโหมดพ่นหมอก (รหัสจากกล่อง) เป็นข้อความอ่านง่าย
String mistReasonText(String code, {required bool thai}) {
  const th = <String, String>{
    'off': 'ปิดอยู่',
    'idle': 'รอ — ยังไม่ร้อนและแห้งพอ',
    'spray_hot_dry': 'กำลังพ่น (ร้อนและอากาศแห้ง)',
    'spray_done': 'พ่นครบรอบแล้ว',
    'rest': 'พักระหว่างรอบ',
    'hour_cap': 'ครบเพดานพ่นต่อชั่วโมง',
    'lock_sensor': 'งดพ่น — อ่านเซ็นเซอร์ไม่ได้',
    'lock_rh': 'งดพ่น — ความชื้นสูงเกินกำหนด',
    'lock_rain': 'งดพ่น — ฝนใกล้มา',
    'lock_emergency': 'งดพ่น — หยุดฉุกเฉินอยู่',
    'lock_manual': 'งดพ่น — คุณสั่งช่องนี้เองอยู่',
    'lock_busy': 'งดพ่น — ช่องนี้ถูกตารางเวลาใช้อยู่',
    'out_of_hours': 'นอกช่วงเวลาทำงาน',
    'lock_water': 'งดพ่น — น้ำในถังน้อยหรืออ่านระดับน้ำไม่ได้',
  };
  const en = <String, String>{
    'off': 'Off',
    'idle': 'Waiting — not hot and dry enough',
    'spray_hot_dry': 'Spraying (hot and dry)',
    'spray_done': 'Spray cycle finished',
    'rest': 'Resting between cycles',
    'hour_cap': 'Hourly spray limit reached',
    'lock_sensor': 'Paused — sensor unreadable',
    'lock_rh': 'Paused — humidity too high',
    'lock_rain': 'Paused — rain expected',
    'lock_emergency': 'Paused — emergency stop active',
    'lock_manual': 'Paused — you control this channel',
    'lock_busy': 'Paused — channel used by a schedule',
    'out_of_hours': 'Outside working hours',
    'lock_water': 'Paused — tank low or level unreadable',
  };
  return (thai ? th : en)[code] ?? code;
}

/// ตั้งค่าและดูสถานะโหมดพ่นหมอก (ทำงานในกล่อง ไม่ต้องพึ่งเน็ต)
class MistPage extends StatefulWidget {
  const MistPage({super.key, required this.controller});

  final SmartFarmController controller;

  @override
  State<MistPage> createState() => _MistPageState();
}

class _MistPageState extends State<MistPage> {
  Map<String, dynamic>? _s;
  String? _error;
  bool _loading = true;
  bool _saving = false;
  bool _dirty = false;
  Timer? _timer;
  Timer? _saveTimer;

  bool _enabled = false;
  int _channel = 8;
  double _tOn = 32;
  double _vpdOn = 1.2;
  double _rhMax = 85;
  double _sprayS = 45;
  double _restS = 300;
  double _capS = 600;
  bool _needWater = false;
  double _waterMin = 15;
  RangeValues _hours = const RangeValues(8, 18);

  String _t(String th, String en) => context.l10n.text(th, en);

  @override
  void initState() {
    super.initState();
    _load(first: true);
    _timer = Timer.periodic(const Duration(seconds: 6), (_) {
      if (!_dirty && !_saving) _load();
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    _saveTimer?.cancel();
    super.dispose();
  }

  double _n(Object? v, double d) => v is num ? v.toDouble() : d;

  void _apply(Map<String, dynamic> s) {
    _s = s;
    if (_dirty) return; // ไม่ทับค่าที่ผู้ใช้กำลังแก้
    _enabled = s['enabled'] == true;
    _channel = _n(s['channel'], 8).round().clamp(1, 8);
    _tOn = _n(s['tOn'], 32).clamp(25, 40);
    _vpdOn = _n(s['vpdOn'], 1.2).clamp(0.6, 2.5);
    _rhMax = _n(s['rhMax'], 85).clamp(70, 95);
    _sprayS = _n(s['sprayS'], 45).clamp(10, 90);
    _restS = _n(s['restS'], 300).clamp(60, 900);
    _capS = _n(s['hourCapS'], 600).clamp(60, 1200);
    _needWater = s['needWater'] == true;
    _waterMin = _n(s['waterMinPct'], 15).clamp(5, 50);
    final a = _n(s['startHour'], 8).clamp(0, 23).toDouble();
    final b = _n(s['endHour'], 18).clamp(1, 24).toDouble();
    _hours = RangeValues(a < b ? a : 0.0, a < b ? b : 24.0);
  }

  Future<void> _load({bool first = false}) async {
    try {
      final s = await widget.controller.http.getMist();
      if (!mounted) return;
      setState(() {
        _error = null;
        _apply(s);
      });
    } on Esp32HttpException catch (e) {
      if (!mounted) return;
      setState(
        () => _error = e.statusCode == 404
            ? _t('กล่องยังไม่รองรับโหมดนี้ อัปเดตเฟิร์มแวร์กล่องก่อน',
                'The box does not support this yet. Update its firmware first.')
            : _t('ติดต่อกล่องไม่ได้ ตรวจว่ากล่องเปิดอยู่และมีสัญญาณ',
                'Cannot reach the box. Check that it is on and connected.'),
      );
    } finally {
      if (mounted && first) setState(() => _loading = false);
    }
  }

  Future<void> _save() async {
    if (!mounted) return;
    if (_saving) {
      _saveTimer = Timer(const Duration(milliseconds: 800), _save);
      return;
    }
    final messenger = ScaffoldMessenger.of(context);
    setState(() => _saving = true);
    try {
      final s = await widget.controller.http.setMist(<String, dynamic>{
        'enabled': _enabled,
        'channel': _channel,
        'tOn': double.parse(_tOn.toStringAsFixed(1)),
        'vpdOn': double.parse(_vpdOn.toStringAsFixed(2)),
        'rhMax': _rhMax.round(),
        'sprayS': _sprayS.round(),
        'restS': _restS.round(),
        'hourCapS': _capS.round(),
        'needWater': _needWater,
        'waterMinPct': _waterMin.round(),
        'startHour': _hours.start.round(),
        'endHour': _hours.end.round(),
      });
      if (!mounted) return;
      setState(() {
        _dirty = false;
        _apply(s);
      });
    } on Esp32HttpException {
      messenger.showSnackBar(SnackBar(
        content: Text(_t('บันทึกไม่สำเร็จ ลองอีกครั้ง', 'Could not save. Try again.')),
      ));
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  // แก้ค่าแล้วบันทึกลงกล่องเองหลังหยุดแก้ ~1 วินาที (ไม่ต้องหาปุ่มบันทึก)
  void _edit(VoidCallback f) {
    setState(() {
      f();
      _dirty = true;
    });
    _saveTimer?.cancel();
    _saveTimer = Timer(const Duration(milliseconds: 1000), _save);
  }

  Widget _slider(String label, double v, double min, double max, int div,
      String unit, ValueChanged<double> on, {int dec = 0}) {
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('$label: ${v.toStringAsFixed(dec)} $unit',
              style: Theme.of(context).textTheme.bodyMedium),
          Slider(value: v, min: min, max: max, divisions: div, onChanged: (x) => _edit(() => on(x))),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final thai = Localizations.localeOf(context).languageCode == 'th';
    final s = _s;
    return Scaffold(
      appBar: AppBar(title: Text(_t('โหมดพ่นหมอก', 'Misting mode'))),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : ListView(
              padding: const EdgeInsets.all(16),
              children: [
                if (_error != null)
                  Card(
                    child: Padding(
                      padding: const EdgeInsets.all(14),
                      child: Text(_error!),
                    ),
                  ),
                if (s != null) ...[
                  Card(
                    child: ListTile(
                      leading: Icon(
                        s['spraying'] == true ? AppIcons.droplet : AppIcons.droplet,
                        color: s['spraying'] == true ? Theme.of(context).colorScheme.primary : null,
                      ),
                      title: Text(mistReasonText('${s['reason']}', thai: thai)),
                      subtitle: Text(_t(
                        'VPD ตอนนี้ ${s['vpd'] is num ? (s['vpd'] as num).toStringAsFixed(2) : '-'} kPa · พ่นแล้ว ${s['sprays'] ?? 0} รอบ · ชั่วโมงนี้ ${s['hourSprayS'] ?? 0} วินาที',
                        'VPD now ${s['vpd'] is num ? (s['vpd'] as num).toStringAsFixed(2) : '-'} kPa · ${s['sprays'] ?? 0} cycles · ${s['hourSprayS'] ?? 0} s this hour',
                      )),
                    ),
                  ),
                  const SizedBox(height: 8),
                  SwitchListTile(
                    title: Text(_t('เปิดโหมดพ่นหมอก', 'Enable misting mode')),
                    subtitle: Text(_t('ปิดไว้เป็นค่าเริ่มต้น เปิดเมื่อต่อปั๊มและรีเลย์เรียบร้อย',
                        'Off by default. Turn on after the pump and relay are wired.')),
                    value: _enabled,
                    onChanged: (v) => _edit(() => _enabled = v),
                  ),
                  ListTile(
                    title: Text(_t('รีเลย์ที่ต่อปั๊ม', 'Pump relay')),
                    trailing: DropdownButton<int>(
                      value: _channel,
                      items: [for (var i = 1; i <= 8; i++) DropdownMenuItem(value: i, child: Text('CH$i'))],
                      onChanged: (v) => _edit(() => _channel = v ?? _channel),
                    ),
                  ),
                  _slider(_t('เริ่มพ่นเมื่ออุณหภูมิ ≥', 'Start when temperature ≥'), _tOn, 25, 40, 30, '°C',
                      (x) => _tOn = x, dec: 1),
                  _slider(_t('และ VPD ≥', 'and VPD ≥'), _vpdOn, 0.6, 2.5, 38, 'kPa',
                      (x) => _vpdOn = x, dec: 2),
                  _slider(_t('งดพ่นเมื่อความชื้น ≥', 'Pause when humidity ≥'), _rhMax, 70, 95, 25, '%',
                      (x) => _rhMax = x),
                  _slider(_t('พ่นรอบละ', 'Spray per cycle'), _sprayS, 10, 90, 16, _t('วินาที', 's'),
                      (x) => _sprayS = x),
                  _slider(_t('พักระหว่างรอบ', 'Rest between cycles'), _restS, 60, 900, 28, _t('วินาที', 's'),
                      (x) => _restS = x),
                  _slider(_t('เพดานพ่นรวมต่อชั่วโมง', 'Max spray per hour'), _capS, 60, 1200, 38, _t('วินาที', 's'),
                      (x) => _capS = x),
                  SwitchListTile(
                    title: Text(_t('ใช้เซ็นเซอร์ระดับน้ำกันปั๊มเดินแห้ง', 'Use tank level to prevent dry running')),
                    subtitle: Text(_t('เปิดเมื่อติด JSN-SR04T และคาลิเบรตถังแล้ว น้ำต่ำหรืออ่านไม่ได้จะงดพ่น',
                        'Turn on once the JSN-SR04T is fitted and the tank is calibrated. Low or unreadable level pauses spraying.')),
                    value: _needWater,
                    onChanged: (v) => _edit(() => _needWater = v),
                  ),
                  if (_needWater)
                    _slider(_t('งดพ่นเมื่อน้ำต่ำกว่า', 'Pause when water below'), _waterMin, 5, 50, 45, '%',
                        (x) => _waterMin = x),
                  Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: Text(_t(
                      'ช่วงเวลาทำงาน: ${_hours.start.round()}:00 – ${_hours.end.round()}:00',
                      'Working hours: ${_hours.start.round()}:00 – ${_hours.end.round()}:00',
                    )),
                  ),
                  RangeSlider(
                    values: _hours,
                    min: 0,
                    max: 24,
                    divisions: 24,
                    onChanged: (v) => _edit(() => _hours = v),
                  ),
                  const SizedBox(height: 12),
                  Center(
                    child: Text(
                      _saving
                          ? _t('กำลังบันทึก…', 'Saving…')
                          : _dirty
                              ? _t('กำลังจะบันทึกอัตโนมัติ…', 'Saving automatically…')
                              : _t('บันทึกลงกล่องแล้ว ✓', 'Saved to the box ✓'),
                      style: Theme.of(context).textTheme.bodyMedium,
                    ),
                  ),
                  const SizedBox(height: 12),
                  Text(
                    _t(
                      'ความปลอดภัย: กล่องตัดการพ่นทันทีเมื่อความชื้นสูง ฝนใกล้มา เซ็นเซอร์อ่านไม่ได้ หรือกดหยุดฉุกเฉิน และปั๊มจะหยุดเมื่อไฟดับ ใช้ปั๊มผ่านรีเลย์เท่านั้น ห้ามต่อเข้าขา ESP32 ตรง',
                      'Safety: the box stops spraying at once when humidity is high, rain is near, the sensor fails or emergency stop is pressed, and the pump stops on power loss. Always drive the pump through a relay.',
                    ),
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                ],
              ],
            ),
    );
  }
}
