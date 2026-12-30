import '../core/ui/app_icons.dart';
import 'dart:async';

import 'package:flutter/material.dart';

import '../controllers/smart_farm_controller.dart';
import '../core/localization/app_localizations.dart';
import '../core/ui/farm_kit.dart';
import '../core/widgets/sf_motion.dart';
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

  Future<void> _setGuard(bool on) async {
    final messenger = ScaffoldMessenger.of(context);
    final failed = _t('บันทึกไม่ได้ ลองอีกครั้ง', 'Could not save. Try again.');
    try {
      final s = await widget.controller.http.calibrateSensor(on ? 'guard_on' : 'guard_off');
      if (mounted) setState(() => _s = s);
    } on Esp32HttpException {
      messenger.showSnackBar(SnackBar(content: Text(failed)));
    }
  }

  /// การ์ดเซ็นเซอร์ 1 ตัว: ไอคอนสี + ชื่อ + ป้ายสถานะ, ค่าตัวใหญ่, รายละเอียด
  /// ถ้าไม่พบ: บอกว่าต่อที่ขาไหน แทนปุ่มที่กดไม่ได้
  Widget _sensor({
    required IconData icon,
    required Color color,
    required String title,
    required bool ok,
    required String value,
    required String detail,
    required String wiring,
    String? warning,
    List<(String, VoidCallback)> actions = const [],
    int delay = 0,
  }) {
    final warn = ok && warning != null;
    final tagColor = warn ? kSun : ok ? kLeafBright : kRose;
    final tagInk = warn ? context.titleColor : ok ? kLeaf : kRose;
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: FadeSlideIn(
        delayMs: delay,
        child: Panel(
          highlighted: ok,
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              Container(
                width: 46,
                height: 46,
                decoration: BoxDecoration(
                  color: (ok ? color : context.mutedColor).withValues(alpha: .13),
                  borderRadius: BorderRadius.circular(14),
                ),
                child: Icon(icon, color: ok ? color : context.mutedColor),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Text(title,
                    style: TextStyle(color: context.titleColor, fontSize: 16, fontWeight: FontWeight.w800)),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                decoration: BoxDecoration(
                  color: tagColor.withValues(alpha: warn ? .28 : .13),
                  borderRadius: BorderRadius.circular(20),
                ),
                child: Row(mainAxisSize: MainAxisSize.min, children: [
                  Icon(ok && !warn ? AppIcons.circleCheck : AppIcons.unlink, size: 15, color: tagInk),
                  const SizedBox(width: 4),
                  Text(warn ? warning : ok ? _t('ทำงาน', 'Working') : _t('ไม่พบ', 'Not found'),
                      style: TextStyle(color: tagInk, fontSize: 12.5, fontWeight: FontWeight.w800)),
                ]),
              ),
            ]),
            if (ok) ...[
              const SizedBox(height: 12),
              Text(value,
                  style: TextStyle(color: context.titleColor, fontSize: 30, fontWeight: FontWeight.w900, height: 1)),
              const SizedBox(height: 6),
              Text(detail, style: TextStyle(color: context.mutedColor, fontSize: 13, height: 1.4)),
              if (actions.isNotEmpty) ...[
                const SizedBox(height: 12),
                Row(children: [
                  for (final (i, a) in actions.indexed) ...[
                    if (i > 0) const SizedBox(width: 10),
                    Expanded(
                      child: SizedBox(
                        height: 48,
                        child: OutlinedButton(
                          style: OutlinedButton.styleFrom(
                            foregroundColor: kLeaf,
                            side: const BorderSide(color: kLeafLight),
                            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                          ),
                          onPressed: a.$2,
                          child: Text(a.$1, style: const TextStyle(fontWeight: FontWeight.w800)),
                        ),
                      ),
                    ),
                  ],
                ]),
              ],
            ] else ...[
              const SizedBox(height: 10),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: context.isDark ? Colors.white10 : const Color(0xFFF4F8F5),
                  borderRadius: BorderRadius.circular(14),
                ),
                child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Icon(AppIcons.cable, size: 18, color: context.mutedColor),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(wiring, style: TextStyle(color: context.titleColor, fontSize: 13, height: 1.45)),
                  ),
                ]),
              ),
            ],
          ]),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final s = _s;
    Map<String, dynamic> m(String k) => (s?[k] as Map?)?.cast<String, dynamic>() ?? const {};
    final soil = m('soil'), water = m('water'), light = m('light'), power = m('power');
    final found = [soil['pct'] is num || soil['probe'] == 'open', water['ok'] == true, light['ok'] == true, power['ok'] == true]
        .where((x) => x)
        .length;
    final soilCal = soil['calibrated'] == true ? '' : _t(' · ยังไม่ได้คาลิเบรต', ' · not calibrated');
    final probeOpen = soil['probe'] == 'open';
    final tankSetup = _t(
        'นี่คือระยะถึงผิวน้ำ ตั้งให้ครบ 2 จุดจึงจะรู้ว่าน้ำเหลือกี่เปอร์เซ็นต์: ถังว่าง ${water['emptySet'] == true ? 'ตั้งแล้ว' : 'ยังไม่ตั้ง'} · ถังเต็ม ${water['fullSet'] == true ? 'ตั้งแล้ว' : 'ยังไม่ตั้ง'}',
        'This is the distance to the water. Set both points to get a percentage: empty ${water['emptySet'] == true ? 'set' : 'not set'} · full ${water['fullSet'] == true ? 'set' : 'not set'}');
    return SubPage(
      title: _t('ทดสอบเซ็นเซอร์', 'Sensor test'),
      children: [
        if (_loading)
          const Padding(padding: EdgeInsets.all(40), child: Center(child: CircularProgressIndicator()))
        else ...[
          if (_error != null)
            Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: Panel(
                child: Row(children: [
                  const Icon(AppIcons.cloudOff, color: kRose),
                  const SizedBox(width: 10),
                  Expanded(child: Text(_error!, style: TextStyle(color: context.titleColor))),
                ]),
              ),
            ),
          if (s != null) ...[
            GlowPanel(
              padding: const EdgeInsets.all(18),
              child: Row(children: [
                const Icon(AppIcons.activity, color: Colors.white, size: 34),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(_t('พบ $found จาก 4 ตัว', '$found of 4 found'),
                        style: const TextStyle(color: Colors.white, fontSize: 20, fontWeight: FontWeight.w900)),
                    Text(_t('อ่านค่าใหม่ทุก 3 วินาที', 'Refreshes every 3 seconds'),
                        style: TextStyle(color: Colors.white.withValues(alpha: .9))),
                  ]),
                ),
              ]),
            ),
            const SizedBox(height: 14),
            _sensor(
              icon: AppIcons.sprout,
              color: kSoil,
              title: _t('ความชื้นดิน', 'Soil moisture'),
              ok: soil['pct'] is num || probeOpen,
              warning: probeOpen ? _t('โพรบหลุด', 'Probe off') : null,
              value: probeOpen ? _t('ไม่อยู่ในดิน', 'Not in soil') : sensorNum(soil['pct'], dec: 0, unit: '%'),
              detail: probeOpen
                  ? _t(
                      'ค่าดิบ ${sensorNum(soil['raw'], dec: 0)} · เสียบโพรบลงดินหรือตรวจสาย 2 เส้นที่ก้าน ระหว่างนี้กล่องงดรดน้ำอัตโนมัติ ถ้ากำลังคาลิเบรตในอากาศ กดบันทึกค่าแห้งได้เลย',
                      'Raw ${sensorNum(soil['raw'], dec: 0)} · push the probe into the soil or check its two wires. Automatic watering is paused. If you are calibrating in air, tap Set dry now.')
                  : _t('ค่าดิบ ${sensorNum(soil['raw'], dec: 0)} · แห้ง ${soil['dry']} · เปียก ${soil['wet']}$soilCal',
                  'Raw ${sensorNum(soil['raw'], dec: 0)} · dry ${soil['dry']} · wet ${soil['wet']}$soilCal'),
              wiring: _t(
                  'ต่อขา AO → GPIO1, VCC → GPIO2 (กล่องจ่ายไฟให้เอง), GND → GND${soil['raw'] is num ? ' · ค่าดิบตอนนี้ ${sensorNum(soil['raw'], dec: 0)} (ต่ำเกินจะถือว่าไม่ได้ต่อ)' : ''}',
                  'AO → GPIO1, VCC → GPIO2 (powered by the box), GND → GND'),
              actions: [
                (_t('บันทึกค่าแห้ง', 'Set dry'), () => _cal('soil_dry', _t('บันทึกค่าแห้ง (วางในอากาศ)', 'Save dry value (in air)'))),
                (_t('บันทึกค่าเปียก', 'Set wet'), () => _cal('soil_wet', _t('บันทึกค่าเปียก (แช่น้ำ)', 'Save wet value (in water)'))),
              ],
              delay: 40,
            ),
            _sensor(
              icon: AppIcons.droplets,
              color: kWater,
              title: _t('ระดับน้ำในถัง', 'Tank level'),
              ok: water['ok'] == true,
              warning: water['calibrated'] == false ? _t('ยังไม่ตั้งถัง', 'Set tank') : null,
              value: water['pct'] is num
                  ? sensorNum(water['pct'], dec: 0, unit: '%')
                  : sensorNum(water['cm'], dec: 0, unit: _t('ซม.', 'cm')),
              detail: water['calibrated'] == false ? tankSetup : _t(
                  'ระยะถึงผิวน้ำ ${sensorNum(water['cm'], unit: 'ซม.')} · ว่าง ${water['emptyCm']} ซม. · เต็ม ${water['fullCm']} ซม.',
                  'Distance ${sensorNum(water['cm'], unit: 'cm')} · empty ${water['emptyCm']} cm · full ${water['fullCm']} cm'),
              wiring: _t('JSN-SR04T: Trig → GPIO11, Echo → GPIO12 (ผ่านตัวแบ่งแรงดัน 5V→3.3V), ไฟ 5V และ GND',
                  'JSN-SR04T: Trig → GPIO11, Echo → GPIO12 (via a 5V→3.3V divider), 5V and GND'),
              actions: [
                (_t('ตอนนี้ถังว่าง', 'Tank is empty'), () => _cal('tank_empty', _t('บันทึกว่าถังว่าง', 'Save as empty tank'))),
                (_t('ตอนนี้ถังเต็ม', 'Tank is full'), () => _cal('tank_full', _t('บันทึกว่าถังเต็ม', 'Save as full tank'))),
              ],
              delay: 80,
            ),
            if (water['guard'] is bool)
              Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: Panel(
                  child: SwitchListTile.adaptive(
                    key: const Key('water_guard'),
                    contentPadding: EdgeInsets.zero,
                    value: water['guard'] == true,
                    onChanged: _setGuard,
                    title: Text(_t('ตัดปั๊มเมื่อน้ำหมด', 'Stop the pump when the tank is low'),
                        style: TextStyle(color: context.titleColor, fontWeight: FontWeight.w800)),
                    subtitle: Text(
                        water['pumpCut'] == true
                            ? _t('ตัดอยู่ตอนนี้ เติมน้ำเกิน 15% แล้วใช้ได้เอง', 'Off now. Refill above 15% to use it again')
                            : water['calibrated'] == true
                                ? _t('ต่ำกว่า 10% ปั๊มและพ่นหมอกจะหยุด', 'Pump and misting stop below 10%')
                                : _t('เริ่มทำงานเมื่อตั้งถังว่างและถังเต็มครบ', 'Works after both tank points are set'),
                        style: TextStyle(color: water['pumpCut'] == true ? kRose : context.mutedColor)),
                  ),
                ),
              ),
            _sensor(
              icon: AppIcons.sun,
              color: kSun,
              title: _t('ความเข้มแสง', 'Light'),
              ok: light['ok'] == true,
              value: sensorNum(light['lux'], dec: 0, unit: 'lux'),
              detail: _t('แดดจัดราว 50,000–100,000 lux · ในร่มราว 1,000–10,000 lux',
                  'Full sun ≈ 50,000–100,000 lux · shade ≈ 1,000–10,000 lux'),
              wiring: _t('VEML7700 (I2C 0x10): SDA → GPIO8, SCL → GPIO9, ไฟ 3.3V และ GND',
                  'VEML7700 (I2C 0x10): SDA → GPIO8, SCL → GPIO9, 3.3V and GND'),
              delay: 120,
            ),
            _sensor(
              icon: AppIcons.zap,
              color: kBerry,
              title: _t('แรงดันไฟ', 'Supply voltage'),
              ok: power['ok'] == true,
              value: sensorNum(power['volts'], dec: 2, unit: 'V'),
              detail: _t('INA226 วัดแรงดันของแหล่งจ่ายไฟ', 'INA226 measures the supply voltage'),
              wiring: _t('INA226 (I2C 0x40): SDA → GPIO8, SCL → GPIO9 ใช้สายร่วมกับเซ็นเซอร์แสงได้, VBUS → ไฟที่จะวัด',
                  'INA226 (I2C 0x40): SDA → GPIO8, SCL → GPIO9 (shared bus), VBUS → the supply to measure'),
              delay: 160,
            ),
          ],
        ],
      ],
    );
  }
}
