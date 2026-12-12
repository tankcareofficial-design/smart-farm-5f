import 'package:flutter_test/flutter_test.dart';
import 'package:smart_farm/home/add_device_sheet.dart';
import 'package:smart_farm/models/output_device.dart';

void main() {
  test('pump automatic uses the morning schedule', () {
    final d = buildDeviceFromChoice(
        id: 'x', preset: presetFor(OutputDeviceType.pump), channel: 1, name: 'ปั๊ม', automatic: true);
    expect(d.mode, OutputControlMode.schedule);
    expect(d.schedule.enabled, isTrue);
    expect(d.schedule.startLabel, '06:00');
    expect(d.schedule.endLabel, '06:05');
  });

  test('mister automatic stays manual in the profile so box mist rules own the channel', () {
    final p = presetFor(OutputDeviceType.fogger);
    expect(p.usesMistRules, isTrue);
    final d = buildDeviceFromChoice(id: 'x', preset: p, channel: 7, name: 'หมอก', automatic: true);
    expect(d.mode, OutputControlMode.manual);
    expect(d.schedule.enabled, isFalse);
  });

  test('manual choice never schedules; custom has no auto option', () {
    final d = buildDeviceFromChoice(
        id: 'x', preset: presetFor(OutputDeviceType.light), channel: 2, name: 'ไฟ', automatic: false);
    expect(d.mode, OutputControlMode.manual);
    expect(presetFor(OutputDeviceType.custom).hasAuto, isFalse);
  });
}
