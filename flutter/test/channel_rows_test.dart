import 'package:flutter_test/flutter_test.dart';
import 'package:smart_farm/ai/ai_explain.dart';
import 'package:smart_farm/devices_v2/channel_rows.dart';
import 'package:smart_farm/models/output_device.dart';
import 'package:smart_farm/plots/plot_view.dart';

OutputDevice dev(String id, int ch, OutputControlMode mode, {DeviceScheduleConfig? s}) => OutputDevice(
      id: id,
      name: 'D$ch',
      type: OutputDeviceType.pump,
      channel: ch,
      isOn: false,
      enabled: true,
      mode: mode,
      schedule: s ?? const DeviceScheduleConfig(),
    );

PlotSummary plot(int ch, {PlotKind kind = PlotKind.water}) => PlotSummary(
      kind: kind,
      index: 0,
      name: 'แปลง 1 · ผักบุ้งจีน',
      meta: '',
      status: 'ดินชื้นพอ',
      mode: 'AI ดูแล',
      tone: AiTone.good,
      channel: ch,
    );

void main() {
  test('channels are 1-8 and relay state uses the same number', () {
    final rows = buildChannelRows(
      devices: <OutputDevice>[dev('a', 3, OutputControlMode.manual)],
      plots: const <PlotSummary>[],
      relayOn: (ch) => ch == 3,
      thai: true,
    );
    expect(rows.single.channel, 3);
    expect(rows.single.on, isTrue);
    expect(rows.single.mode, WorkMode.manual);
    expect(rows.single.modeLabel, 'เปิด-ปิดเอง');
  });

  test('AI plot on a device channel shows as AI mode, not as a second row', () {
    final rows = buildChannelRows(
      devices: <OutputDevice>[dev('a', 2, OutputControlMode.manual)],
      plots: <PlotSummary>[plot(2)],
      relayOn: (_) => false,
      thai: true,
    );
    expect(rows, hasLength(1));
    expect(rows.single.mode, WorkMode.aiWater);
    expect(rows.single.modeLabel, contains('ผักบุ้งจีน'));
    expect(rows.single.status, 'ดินชื้นพอ');
  });

  test('AI channel without a named device still appears, sorted by channel', () {
    final rows = buildChannelRows(
      devices: <OutputDevice>[dev('a', 5, OutputControlMode.schedule, s: const DeviceScheduleConfig(enabled: true))],
      plots: <PlotSummary>[plot(8, kind: PlotKind.mist)],
      relayOn: (_) => false,
      thai: true,
    );
    expect(rows.map((r) => r.channel), <int>[5, 8]);
    expect(rows.first.modeLabel, startsWith('ตามเวลา 06:00–06:15'));
    expect(rows.last.mode, WorkMode.aiMist);
    expect(freeChannels(rows), <int>[1, 2, 3, 4, 6, 7]);
  });

  test('condition label is readable', () {
    final d = dev('c', 1, OutputControlMode.automatic).copyWith(
      condition: const DeviceConditionConfig(enabled: true, metric: 'temperature', operator: '>', value: 32),
    );
    expect(modeText(d, thai: true), 'ตามเงื่อนไข · อุณหภูมิเกิน 32');
  });
}
