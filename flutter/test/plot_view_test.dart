import 'package:flutter_test/flutter_test.dart';
import 'package:smart_farm/ai/ai_explain.dart';
import 'package:smart_farm/plots/plot_view.dart';

void main() {
  final ai = <String, dynamic>{
    'rainProb': -1,
    'env': {'soil': 42.0, 'temp': 30.0, 'hum': 60},
    'plots': [
      {'i': 0, 'enabled': true, 'channel': 1, 'crop': 'water_spinach', 'act': true, 'areaM2': 1.0,
        'action': 'ok', 'depletion': .2, 'pBase': .35, 'pAdj': .31, 'minutes': 3.0, 'waterL': 12.0, 'confidence': 90},
      {'i': 1, 'enabled': false},
      {'i': 2, 'enabled': true, 'channel': 2, 'crop': 'chili', 'act': false, 'areaM2': 0.2, 'action': 'water',
        'depletion': .5, 'pBase': .3, 'pAdj': .3, 'minutes': 2.0, 'waterL': 8.0, 'confidence': 70},
    ],
    'mist': {'enabled': true, 'channel': 8, 'spraying': true},
  };

  test('plots, pots and the mister become plot cards', () {
    final s = plotSummaries(ai, thai: true);
    expect(s.map((e) => e.name), ['แปลง 1 · ผักบุ้งจีน', 'แปลง 3 · พริก', 'โรงเรือน · พ่นหมอก']);
    expect(s[0].mode, 'AI ดูแล');
    expect(s[1].mode, 'แนะนำอย่างเดียว');
    expect(s[1].meta, startsWith('กระถาง'));
    expect(s[2].tone, AiTone.active);
    expect(s[0].soilPct, 42.0);
  });

  test('threshold shown as soil percent', () {
    expect(waterBelowPct((ai['plots'] as List).first as Map<String, dynamic>), 69);
  });
}
