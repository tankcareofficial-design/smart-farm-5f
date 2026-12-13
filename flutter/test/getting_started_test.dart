import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:smart_farm/home/getting_started_card.dart';

void main() {
  test('ขั้นตอนตามสถานะจริง', () {
    var s = startSteps(connected: false, devices: 0, automated: false, thai: true);
    expect(s.map((e) => e.done), <bool>[false, false, false]);
    s = startSteps(connected: true, devices: 2, automated: false, thai: true);
    expect(s.map((e) => e.done), <bool>[true, true, false]);
    expect(s.first.tab, 4);
  });

  testWidgets('ปุ่มใหญ่ปุ่มเดียวพาไปขั้นถัดไป และหายเมื่อครบ', (tester) async {
    int? went;
    Widget host(List<StartStep> steps) => MaterialApp(
          home: Scaffold(body: GettingStartedCard(steps: steps, onGo: (t) => went = t)),
        );
    await tester.pumpWidget(host(startSteps(connected: true, devices: 0, automated: false, thai: true)));
    await tester.tap(find.byKey(const Key('start-next')));
    expect(went, 1);
    await tester.pumpWidget(host(startSteps(connected: true, devices: 1, automated: true, thai: true)));
    expect(find.byKey(const Key('start-next')), findsNothing);
  });
}
