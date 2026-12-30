import 'package:flutter_test/flutter_test.dart';
import 'package:smart_farm/alerts/alert_rules.dart';
import 'package:smart_farm/services/cloud_farm_service.dart';

final DateTime _t0 = DateTime(2026, 12, 26, 9);

CloudDevice _box({DateTime? seen, bool emergency = false, double? soil, double? temp, double? water}) => CloudDevice(
      id: 'sf-1',
      name: 'สวนหลังบ้าน',
      lastSeen: seen ?? _t0,
      emergency: emergency,
      soil: soil,
      temp: temp,
      water: water,
    );

AlertOutcome _run(CloudDevice b, DateTime now, Map<String, int> memory, {AlertPrefs prefs = const AlertPrefs()}) =>
    evaluateAlerts(boxes: <CloudDevice>[b], prefs: prefs, memory: memory, now: now, thai: true);

void main() {
  test('normal values: silent', () {
    final r = _run(_box(soil: 60, temp: 30, water: 80), _t0, const <String, int>{});
    expect(r.alerts, isEmpty);
    expect(r.memory.keys, <String>['sf-1|soilSeen']);
  });

  test('offline after 10 minutes, once, then a single "back online"', () {
    final box = _box(seen: _t0);
    expect(_run(box, _t0.add(const Duration(minutes: 9)), const <String, int>{}).alerts, isEmpty);
    final first = _run(box, _t0.add(const Duration(minutes: 10)), const <String, int>{});
    expect(first.alerts.single.kind, AlertKind.offline);
    expect(first.alerts.single.body, contains('09:00'));
    final again = _run(box, _t0.add(const Duration(minutes: 30)), first.memory);
    expect(again.alerts, isEmpty);
    final backAt = _t0.add(const Duration(minutes: 40));
    final back = _run(_box(seen: backAt), backAt, again.memory);
    expect(back.alerts.single.title, contains('กลับมาแล้ว'));
    expect(_run(_box(seen: backAt), backAt, back.memory).alerts, isEmpty);
  });

  test('stale readings of an offline box are never used', () {
    final r = _run(_box(soil: 5, water: 1, emergency: true), _t0.add(const Duration(hours: 1)), const <String, int>{});
    expect(r.alerts.map((a) => a.kind), <AlertKind>[AlertKind.offline]);
  });

  test('hovering around the limit alerts once until it clearly recovers', () {
    var memory = const <String, int>{};
    var count = 0;
    for (final v in <double>[14, 16, 14, 17, 14]) {
      final r = _run(_box(water: v), _t0, memory);
      memory = r.memory;
      count += r.alerts.length;
    }
    expect(count, 1);
    memory = _run(_box(water: 60), _t0, memory).memory;
    expect(memory, isEmpty);
    expect(_run(_box(water: 10), _t0, memory).alerts, hasLength(1));
  });

  test('soil reading that disappears: one alert after 5 minutes, silent for a box that never had one', () {
    expect(_run(_box(), _t0, const <String, int>{}).memory, isEmpty);
    var m = _run(_box(soil: 55), _t0, const <String, int>{}).memory;
    var r = _run(_box(), _t0, m);
    expect(r.alerts, isEmpty);
    r = _run(_box(), _t0.add(const Duration(minutes: 4)), r.memory);
    expect(r.alerts, isEmpty);
    r = _run(_box(), _t0.add(const Duration(minutes: 6)), r.memory);
    expect(r.alerts.single.kind, AlertKind.soilSensor);
    expect(r.alerts.single.body, contains('งดรดน้ำอัตโนมัติ'));
    m = r.memory;
    expect(_run(_box(), _t0.add(const Duration(minutes: 9)), m).alerts, isEmpty);
    // กลับมาแล้วหายสั้น ๆ (กล่องรีสตาร์ต) ไม่เตือน
    m = _run(_box(soil: 50), _t0, m).memory;
    m = _run(_box(), _t0, m).memory;
    r = _run(_box(soil: 50), _t0.add(const Duration(minutes: 2)), m);
    expect(r.alerts, isEmpty);
    expect(r.memory.containsKey('sf-1|soilLost'), isFalse);
  });

  test('repeats after 6 hours while still bad', () {
    final r = _run(_box(water: 5), _t0, const <String, int>{});
    final later = _t0.add(const Duration(hours: 6));
    expect(_run(_box(seen: later, water: 5), later, r.memory).alerts, hasLength(1));
  });

  test('a missing sensor neither alerts nor clears', () {
    final r = _run(_box(soil: 10), _t0, const <String, int>{});
    expect(r.alerts, hasLength(1));
    final gone = _run(_box(), _t0, r.memory);
    expect(gone.alerts, isEmpty);
    expect(gone.memory['sf-1|soil'], r.memory['sf-1|soil']);
  });

  test('switched-off topics and custom levels are respected', () {
    expect(_run(_box(soil: 10), _t0, const <String, int>{}, prefs: const AlertPrefs(off: <AlertKind>{AlertKind.soil})).alerts, isEmpty);
    expect(_run(_box(temp: 36), _t0, const <String, int>{}, prefs: const AlertPrefs(tempMax: 35)).alerts, hasLength(1));
  });

  test('a box that never reported is not "offline"', () {
    const fresh = CloudDevice(id: 'sf-2', name: 'ใหม่');
    expect(_run(fresh, _t0, const <String, int>{}).alerts, isEmpty);
  });

  test('prefs survive JSON and bad values are clamped', () {
    final p = AlertPrefs.fromJson(const AlertPrefs(off: <AlertKind>{AlertKind.hot}, soilMin: 30).toJson(), enabled: true);
    expect(p.off, <AlertKind>{AlertKind.hot});
    expect(p.soilMin, 30);
    expect(AlertPrefs.fromJson(<String, dynamic>{'tempMax': 999, 'waterMin': 'x'}, enabled: true).tempMax, 50);
    expect(alertId('sf-1', AlertKind.water), isNot(alertId('sf-1', AlertKind.soil)));
  });

  test('cloud document ext fields', () {
    final d = CloudDevice.fromMap('sf-1', <String, dynamic>{'ext': <String, dynamic>{'water': 12, 'volts': 12.1}});
    expect(d.water, 12);
    expect(CloudDevice.fromMap('sf-1', const <String, dynamic>{}).water, isNull);
  });
}
