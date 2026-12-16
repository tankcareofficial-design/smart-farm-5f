import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:smart_farm/models/farm_state.dart';
import 'package:smart_farm/models/sensor_model.dart';
import 'package:smart_farm/models/sensor_reading.dart';
import 'package:smart_farm/stores/sensor_store.dart';
import 'package:smart_farm/widgets/dashboard/dashboard_data_widgets.dart';
import 'package:smart_farm/widgets/dashboard/dashboard_overview_widgets.dart';

void main() {
  Widget host(Widget child) {
    return MaterialApp(
      home: Scaffold(
        body: SingleChildScrollView(
          child: SizedBox(width: 360, child: child),
        ),
      ),
    );
  }

  testWidgets('energy card never invents battery or solar values', (tester) async {
    await tester.pumpWidget(
      host(const DashboardEnergyCard(state: FarmState.empty)),
    );

    expect(find.text('แบตเตอรี่'), findsOneWidget);
    expect(find.text('โซลาร์เซลล์'), findsOneWidget);
    expect(find.text('ไม่มีข้อมูล'), findsNWidgets(2));
    expect(find.text('91%'), findsNothing);
    expect(find.text('13.7 V'), findsNothing);
  });

  testWidgets('dashboard hero renders disconnected empty state safely',
      (tester) async {
    await tester.pumpWidget(
      host(const DashboardHeroCard(state: FarmState.empty)),
    );

    expect(find.text('ระบบควบคุมฟาร์ม'), findsOneWidget);
    expect(find.text('ออฟไลน์'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('environment cards show box values even before a sensor is registered',
      (tester) async {
    final state = FarmState.empty.copyWith(
      connected: true,
      sensorReadings: <SensorReading>[
        SensorReading(
          id: 'temperature',
          type: SensorType.temperature,
          name: 'Temperature',
          unit: '°C',
          value: 31.5,
          state: SensorLiveState.live,
          updatedAt: DateTime.now(),
        ),
      ],
    );
    await tester.pumpWidget(
      host(
        DashboardSensorGrid(
          store: SensorStore(),
          state: state,
          onAdd: () {},
        ),
      ),
    );

    expect(find.text('31.5 °C'), findsOneWidget);
    expect(find.text('กำลังโหลดการตั้งค่าเซ็นเซอร์'), findsNWidgets(3));
  });

  testWidgets('light and voltage cards appear when the box sends them',
      (tester) async {
    SensorReading reading(String id, SensorType type, String unit, double v) =>
        SensorReading(
          id: id,
          type: type,
          name: id,
          unit: unit,
          value: v,
          state: SensorLiveState.live,
          updatedAt: DateTime.now(),
        );
    final state = FarmState.empty.copyWith(
      connected: true,
      sensorReadings: <SensorReading>[
        reading('lux', SensorType.light, 'lux', 1200),
        reading('busVolts', SensorType.voltage, 'V', 12.4),
      ],
    );
    await tester.pumpWidget(
      host(
        DashboardSensorGrid(
          store: SensorStore(),
          state: state,
          onAdd: () {},
        ),
      ),
    );

    expect(find.text('1200 lux'), findsOneWidget);
    expect(find.text('12.4 V'), findsOneWidget);
  });
}
