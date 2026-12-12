import 'package:flutter_test/flutter_test.dart';
import 'package:smart_farm/ai/ai_explain.dart';

Map<String, dynamic> ai({required String action, double dep = .32, double pAdj = .31, int rain = 70, bool act = true}) =>
    <String, dynamic>{
      'rainProb': rain,
      'env': <String, dynamic>{'soil': 68.0, 'temp': 33.4, 'hum': 48},
      'plots': <Map<String, dynamic>>[
        <String, dynamic>{
          'i': 0, 'enabled': true, 'channel': 1, 'crop': 'water_spinach', 'act': act, 'action': action,
          'depletion': dep, 'pBase': .35, 'pAdj': pAdj, 'minutes': 7.0, 'waterL': 28.0, 'confidence': 82, 'remainS': 300,
        },
        <String, dynamic>{'i': 1, 'enabled': false, 'channel': 2, 'crop': 'kale'},
      ],
    };

void main() {
  test('hold_rain explains the rain rule in plain Thai', () {
    final v = explainAll(ai(action: 'hold_rain'), thai: true);
    expect(v, hasLength(1));
    expect(v.first.title, 'แปลง 1 · ผักบุ้งจีน');
    expect(v.first.decision, 'งดรดน้ำรอบนี้');
    expect(v.first.tone, AiTone.wait);
    expect(v.first.steps.map((s) => s.title), contains('ฝน 70% ใน 3 ชม. → รอฝนก่อน'));
    expect(v.first.steps[1].title, contains('ร้อน 33°'));
    expect(v.first.steps[1].detail, contains('ถึงจุดต้องรดแล้ว'));
  });

  test('shadow mode is labelled and recommends minutes', () {
    final v = explainAll(ai(action: 'water', act: false), thai: true).first;
    expect(v.title, contains('แนะนำอย่างเดียว'));
    expect(v.subline, contains('7 นาที'));
    expect(v.steps.last.detail, contains('ยังไม่สั่งปั๊มเอง'));
  });

  test('no forecast is said honestly', () {
    final v = explainAll(ai(action: 'ok', dep: .2, rain: -1), thai: true).first;
    expect(v.steps.last.detail, contains('ยังไม่มีพยากรณ์'));
    expect(v.inputs.last.value, 'ยังไม่มี');
  });

  test('headline picks the most urgent plot; empty and loading states', () {
    expect(aiHeadline(ai(action: 'hold_rain'), thai: true), startsWith('ผักบุ้งจีน: งดรดน้ำรอบนี้'));
    expect(aiHeadline(<String, dynamic>{'plots': <Object>[]}, thai: true), contains('ยังไม่มีแปลง'));
    expect(aiHeadline(null, thai: false), contains('Asking'));
  });
}
