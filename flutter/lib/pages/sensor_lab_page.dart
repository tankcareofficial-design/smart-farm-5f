import 'dart:async';

import 'package:flutter/material.dart';

import '../controllers/smart_farm_controller.dart';
import '../core/localization/app_localizations.dart';
import '../services/esp32_http_service.dart';

/// ข้อความเลขทศนิยมของค่าเซ็นเซอร์ ('-' ถ้าไม่มีค่า)
String sensorNum(Object? v, {int dec = 1, String unit = ''}) {
  if (v is! num) return '-';
  final s = v.toStringAsFixed(dec);
  return unit.isEmpty ? s : '$s $unit';
}

/// ดูค่าเซ็นเซอร์เสริมแบบสด และคาลิเบรตความชื้นดิน/ถังน้ำ
class SensorLabPage extends StatefulWidget {
  const SensorLabPage({super.key, required this.controller});

  final SmartFarmController controller;

  @override
  State<SensorLabPage> createState() => _SensorLabPageState();
}

class _SensorLabPageState extends State<SensorLabPage> {
  Map<String, dynamic>? _s;
  String? _error;
  bool _loading = true;
  Timer? _timer;

  String _t(String th, String en) => context.l10n.text(th, en);

  @override
  void initState() {
    super.initState();
    _load();
    _timer = Timer.periodic(const Duration(seconds: 3), (_) => _load());
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final s = await widget.controller.http.getSensors();
      if (!mounted) return;
      setState(() {
        _s = s;
        _error = null;
        _loading = false;
      });
    } on Esp32HttpException catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = e.statusCode == 404
            ? _t('กล่องยังไม่รองรับ อัปเดตเฟิร์มแวร์กล่องเป็นรุ่นล่าสุดก่อน',
                'The box does not support this yet. Update its firmware first.')
            : _t('ติดต่อกล่องไม่ได้ ตรวจว่ากล่องเปิดอยู่และมีสัญญาณ',
                'Cannot reach the box. Check that it is on and connected.');
      });
    }
  }

  Future<void> _cal(String what, String label) async {
    final messenger = ScaffoldMessenger.of(context);
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text(label),
        content: Text(_t('ใช้ค่าที่อ่านอยู่ตอนนี้เป็นจุดอ้างอิงนี้ ตรวจว่าเซ็นเซอร์อยู่ในสภาพที่ถูกต้องก่อนกด',
            'Uses the current reading as this reference point. Make sure the sensor is in the right condition first.')),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: Text(_t('ยกเลิก', 'Cancel'))),
          FilledButton(onPressed: () => Navigator.pop(c, true), child: Text(_t('บันทึก', 'Save'))),
        ],
      ),
    );
    if (ok != true) return;
    try {
      final s = await widget.controller.http.calibrateSensor(what);
      if (!mounted) return;
      setState(() => _s = s);
      messenger.showSnackBar(SnackBar(content: Text(_t('บันทึกแล้ว', 'Saved'))));
    } on Esp32HttpException {
      messenger.showSnackBar(SnackBar(
        content: Text(_t('บันทึกไม่ได้ เซ็นเซอร์ยังไม่มีค่า หรือค่าแห้ง/เปียก (เต็ม/ว่าง) ใกล้กันเกินไป',
            'Could not save. No reading yet, or the two reference values are too close.')),
      ));
    }
  }

  Widget _card(IconData icon, String title, String value, String sub, bool ok,
      {List<Widget> actions = const []}) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(children: [
              Icon(icon, color: ok ? Theme.of(context).colorScheme.primary : Theme.of(context).disabledColor),
              const SizedBox(width: 10),
              Expanded(child: Text(title, style: Theme.of(context).textTheme.titleSmall)),
              Text(ok ? value : _t('ไม่พบ', 'Not found'),
                  style: Theme.of(context).textTheme.titleMedium),
            ]),
            const SizedBox(height: 4),
            Text(sub, style: Theme.of(context).textTheme.bodySmall),
            if (actions.isNotEmpty) ...[
              const SizedBox(height: 8),
              Wrap(spacing: 8, runSpacing: 4, children: actions),
            ],
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final s = _s;
    Map<String, dynamic> m(String k) => (s?[k] as Map?)?.cast<String, dynamic>() ?? const {};
    final soil = m('soil'), water = m('water'), light = m('light'), power = m('power');
    return Scaffold(
      appBar: AppBar(title: Text(_t('ทดสอบเซ็นเซอร์', 'Sensor test'))),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : ListView(
              padding: const EdgeInsets.all(16),
              children: [
                if (_error != null) Card(child: Padding(padding: const EdgeInsets.all(14), child: Text(_error!))),
                if (s != null) ...[
                  _card(
                    Icons.grass_rounded,
                    _t('ความชื้นดิน', 'Soil moisture'),
                    sensorNum(soil['pct'], dec: 0, unit: '%'),
                    _t('ค่าดิบ ${sensorNum(soil['raw'], dec: 0)} · แห้ง ${soil['dry']} · เปียก ${soil['wet']}'
                        '${soil['calibrated'] == true ? '' : ' · ยังไม่ได้คาลิเบรต'}',
                        'Raw ${sensorNum(soil['raw'], dec: 0)} · dry ${soil['dry']} · wet ${soil['wet']}'
                        '${soil['calibrated'] == true ? '' : ' · not calibrated'}'),
                    soil['pct'] is num,
                    actions: [
                      OutlinedButton(
                        onPressed: soil['pct'] is num ? () => _cal('soil_dry', _t('บันทึกค่าแห้ง (วางในอากาศ)', 'Save dry value (in air)')) : null,
                        child: Text(_t('บันทึกค่าแห้ง', 'Set dry')),
                      ),
                      OutlinedButton(
                        onPressed: soil['pct'] is num ? () => _cal('soil_wet', _t('บันทึกค่าเปียก (แช่น้ำ)', 'Save wet value (in water)')) : null,
                        child: Text(_t('บันทึกค่าเปียก', 'Set wet')),
                      ),
                    ],
                  ),
                  _card(
                    Icons.water_rounded,
                    _t('ระดับน้ำในถัง', 'Tank level'),
                    sensorNum(water['pct'], dec: 0, unit: '%'),
                    _t('ระยะถึงผิวน้ำ ${sensorNum(water['cm'], unit: 'ซม.')} · ว่าง ${water['emptyCm']} ซม. · เต็ม ${water['fullCm']} ซม.'
                        '${water['calibrated'] == true ? '' : ' · ยังไม่ได้คาลิเบรต'}',
                        'Distance ${sensorNum(water['cm'], unit: 'cm')} · empty ${water['emptyCm']} cm · full ${water['fullCm']} cm'
                        '${water['calibrated'] == true ? '' : ' · not calibrated'}'),
                    water['ok'] == true,
                    actions: [
                      OutlinedButton(
                        onPressed: water['ok'] == true ? () => _cal('tank_empty', _t('บันทึกว่าถังว่าง', 'Save as empty tank')) : null,
                        child: Text(_t('ตอนนี้ถังว่าง', 'Tank is empty')),
                      ),
                      OutlinedButton(
                        onPressed: water['ok'] == true ? () => _cal('tank_full', _t('บันทึกว่าถังเต็ม', 'Save as full tank')) : null,
                        child: Text(_t('ตอนนี้ถังเต็ม', 'Tank is full')),
                      ),
                    ],
                  ),
                  _card(
                    Icons.wb_sunny_rounded,
                    _t('ความเข้มแสง', 'Light'),
                    sensorNum(light['lux'], dec: 0, unit: 'lux'),
                    _t('VEML7700 · แดดจัดราว 50,000–100,000 lux', 'VEML7700 · full sun is roughly 50,000–100,000 lux'),
                    light['ok'] == true,
                  ),
                  _card(
                    Icons.bolt_rounded,
                    _t('แรงดันไฟ', 'Supply voltage'),
                    sensorNum(power['volts'], dec: 2, unit: 'V'),
                    _t('INA226 (วัดแรงดันอย่างเดียว)', 'INA226 (voltage only)'),
                    power['ok'] == true,
                  ),
                  const SizedBox(height: 8),
                  Text(
                    _t('ค่าอัปเดตทุก 3 วินาที ถ้าขึ้น "ไม่พบ" ให้ตรวจสายและไฟเลี้ยงของเซ็นเซอร์ตัวนั้น',
                        'Values refresh every 3 seconds. If a sensor shows "Not found", check its wiring and power.'),
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                ],
              ],
            ),
    );
  }
}
