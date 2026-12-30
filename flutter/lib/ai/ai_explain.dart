/// แปลง "สิ่งที่ AI ในกล่องกำลังคิด" (GET /api/v3/ai) เป็นข้อความภาษาคนทั่วไป
/// ฟังก์ชันล้วน ไม่ผูก UI ทดสอบได้ — ตัวเลขทั้งหมดมาจากกล่อง แอปแค่เรียบเรียง
library;

/// ชื่อพืชตามรหัสในเฟิร์มแวร์ (BrainLogic.h CROPS)
const Map<String, (String, String)> kCropNames = <String, (String, String)>{
  'water_spinach': ('ผักบุ้งจีน', 'Water spinach'),
  'kale': ('คะน้า', 'Kale'),
  'lettuce': ('ผักสลัด', 'Lettuce'),
  'chili': ('พริก', 'Chili'),
  'tomato': ('มะเขือเทศ', 'Tomato'),
  'other': ('พืชอื่นๆ', 'Other crop'),
};

String cropName(String? key, {required bool thai}) {
  final n = kCropNames[key] ?? kCropNames['other']!;
  return thai ? n.$1 : n.$2;
}

/// 0 = ดี (เขียว), 1 = ต้องดู/รอ (ส้ม), 2 = ปัญหา (แดง), 3 = กลาง (เทา), 4 = กำลังทำงาน (ฟ้า)
enum AiTone { good, wait, problem, neutral, active }

class AiStep {
  const AiStep(this.title, this.detail, this.tone);
  final String title;
  final String detail;
  final AiTone tone;
}

class AiPlotView {
  const AiPlotView({
    required this.index,
    required this.title,
    required this.decision,
    required this.tone,
    required this.subline,
    required this.steps,
    required this.inputs,
  });

  final int index;
  final String title;
  final String decision;
  final AiTone tone;
  final String subline;
  final List<AiStep> steps;
  final List<AiInput> inputs;
}

class AiInput {
  const AiInput(this.label, this.value, this.fraction, this.note);
  final String label;
  final String value;

  /// 0–1 สำหรับแถบ (null = ไม่แสดงแถบ)
  final double? fraction;
  final String note;
}

double? _d(Object? v) => v is num ? v.toDouble() : null;
int? _i(Object? v) => v is num ? v.round() : null;

String _dur(int seconds, bool thai) {
  final m = (seconds / 60).ceil();
  return thai ? '$m นาที' : '$m min';
}

/// มุมมองของแปลงหนึ่ง (เฉพาะแปลงที่เปิดใช้)
AiPlotView? explainPlot(Map<String, dynamic> ai, Map<String, dynamic> p, {required bool thai}) {
  String t(String th, String en) => thai ? th : en;
  if (p['enabled'] != true) return null;
  final idx = _i(p['i']) ?? 0;
  final crop = cropName(p['crop'] as String?, thai: thai);
  final ch = _i(p['channel']) ?? 1;
  final act = p['act'] == true;
  final action = '${p['action'] ?? 'off'}';
  final dep = _d(p['depletion']);
  final pBase = _d(p['pBase']);
  final pAdj = _d(p['pAdj']);
  final minutes = _d(p['minutes']) ?? 0;
  final waterL = _d(p['waterL']) ?? 0;
  final remain = _i(p['remainS']) ?? 0;
  final conf = _i(p['confidence']) ?? 0;
  final env = (ai['env'] as Map?)?.cast<String, dynamic>() ?? const <String, dynamic>{};
  final temp = _d(env['temp']);
  final hum = _d(env['hum']);
  final soil = _d(env['soil']);
  final rain = _i(ai['rainProb']) ?? -1;
  String pct(double? v) => v == null ? '-' : '${(v * 100).round()}%';

  final (String decision, AiTone tone) = switch (action) {
    'ok' => (t('ดินชื้นพอ ยังไม่ต้องรด', 'Soil is moist enough'), AiTone.good),
    'water' => (t('ควรรดน้ำตอนนี้', 'Time to water'), AiTone.wait),
    'watering' => (t('กำลังรดน้ำ', 'Watering now'), AiTone.active),
    'hold_rain' => (t('งดรดน้ำรอบนี้', 'Skipping this watering'), AiTone.wait),
    'hold_night' => (t('รอรดตอนเช้า', 'Waiting until morning'), AiTone.wait),
    'soak' => (t('เพิ่งรด รอให้น้ำซึม', 'Just watered, letting it soak'), AiTone.good),
    'check_pump' => (t('รดแล้วดินไม่ชื้นขึ้น · หยุดไว้ก่อน', 'Watered but soil stays dry · paused'), AiTone.problem),
    'water_low' => (t('น้ำในถังไม่พอ · หยุดไว้ก่อน', 'Tank is low · paused'), AiTone.problem),
    'no_sensor' => (t('อ่านความชื้นดินไม่ได้', 'Cannot read soil moisture'), AiTone.problem),
    'lock_emergency' => (t('หยุดไว้ · หยุดฉุกเฉินอยู่', 'Paused · emergency stop'), AiTone.problem),
    'lock_manual' => p['relayOn'] == true
        ? (t('กำลังรดตามที่คุณสั่ง', 'Watering as you asked'), AiTone.active)
        : (t('คุณเพิ่งปิดเอง · AI รอสักครู่', 'You just switched it off · AI waits a moment'), AiTone.neutral),
    'lock_busy' => (t('หยุดไว้ · ช่องนี้ถูกตารางเวลาใช้อยู่', 'Paused · channel used by a schedule'), AiTone.neutral),
    _ => (t('ปิดอยู่', 'Off'), AiTone.neutral),
  };

  final subline = switch (action) {
    'watering' => t('เหลืออีก ${_dur(remain, true)} · ${waterL.round()} ลิตรต่อรอบ', '${_dur(remain, false)} left · ${waterL.round()} L per run'),
    'soak' => t('ตรวจใหม่ใน ${_dur(remain, true)}', 'Checks again in ${_dur(remain, false)}'),
    'water' => t('แนะนำรด ${minutes.toStringAsFixed(0)} นาที (~${waterL.round()} ลิตร) · มั่นใจ $conf%',
        'Water ${minutes.toStringAsFixed(0)} min (~${waterL.round()} L) · $conf% sure'),
    'ok' || 'hold_rain' || 'hold_night' => t('มั่นใจ $conf% · ถ้ารดตอนนี้ใช้ ${minutes.toStringAsFixed(0)} นาที',
        '$conf% sure · a run now would take ${minutes.toStringAsFixed(0)} min'),
    'lock_manual' => t('AI จะกลับมาดูแลเองภายใน 5 นาที', 'The AI takes over again within 5 minutes'),
    'check_pump' => t('ตรวจว่าปั๊มออกน้ำ ถังมีน้ำ และหัวเซ็นเซอร์อยู่ในดิน AI จะลองใหม่ใน 6 ชั่วโมง หรือกดบันทึกแปลงอีกครั้งเพื่อลองทันที',
        'Check the pump, tank and soil probe. The AI retries in 6 hours, or save the plot again to retry now.'),
    'water_low' => t('เติมน้ำในถัง แล้ว AI จะรดต่อเอง', 'Refill the tank and the AI continues by itself'),
    'no_sensor' => t('ยังไม่ได้ต่อเซนเซอร์ความชื้นดิน', 'No soil moisture sensor connected yet'),
    _ => t('ช่อง $ch', 'Channel $ch'),
  };

  final steps = <AiStep>[];
  if (pBase != null) {
    steps.add(AiStep(t('$crop ควรรดเมื่อใช้น้ำไป ${pct(pBase)}', '$crop needs water at ${pct(pBase)} used'),
        t('ค่าของพืชตามหลัก FAO-56', 'Crop value from FAO-56'), AiTone.good));
  }
  if (pAdj != null && pBase != null && dep != null) {
    final reached = dep >= pAdj;
    final weather = pAdj < pBase - 0.005
        ? t('ร้อน ${temp?.toStringAsFixed(0) ?? '-'}° จึงรดเร็วขึ้นเป็น ${pct(pAdj)}', 'Hot ${temp?.toStringAsFixed(0) ?? '-'}°, so water earlier at ${pct(pAdj)}')
        : pAdj > pBase + 0.005
            ? t('อากาศไม่ร้อน จึงรอได้ถึง ${pct(pAdj)}', 'Mild weather, can wait until ${pct(pAdj)}')
            : t('อากาศปกติ ใช้จุด ${pct(pAdj)}', 'Normal weather, threshold ${pct(pAdj)}');
    steps.add(AiStep(weather,
        t('ตอนนี้ใช้ไป ${pct(dep)} · ${reached ? 'ถึงจุดต้องรดแล้ว' : 'ยังไม่ถึงจุดต้องรด'}', 'Used ${pct(dep)} · ${reached ? 'threshold reached' : 'not there yet'}'),
        reached ? AiTone.wait : AiTone.good));
  }
  final last = switch (action) {
    'hold_rain' => AiStep(t('ฝน $rain% ใน 3 ชม. → รอฝนก่อน', 'Rain $rain% within 3 h → wait for it'),
        t('ประหยัดน้ำ ถ้าแห้งมากจะรดทันที', 'Saves water; waters at once if very dry'), AiTone.wait),
    'hold_night' => AiStep(t('ตอนนี้กลางคืน → รอถึงเช้า', 'It is night → wait for morning'),
        t('รดกลางคืนใบเปียกนาน เสี่ยงโรค', 'Wet leaves overnight raise disease risk'), AiTone.wait),
    'water' => AiStep(t('แนะนำให้รด ${minutes.toStringAsFixed(0)} นาที', 'Recommend ${minutes.toStringAsFixed(0)} min of water'),
        t('โหมดแนะนำ: AI ยังไม่สั่งปั๊มเอง', 'Suggest mode: AI does not run the pump'), AiTone.wait),
    'watering' => AiStep(t('สั่งปั๊มช่อง $ch แล้ว', 'Pump on channel $ch is running'),
        t('หยุดเองเมื่อครบเวลา หรือดินชื้นพอ', 'Stops on time or when soil is wet'), AiTone.active),
    'soak' => AiStep(t('พักให้น้ำซึม 30 นาที', 'Letting water soak for 30 min'),
        t('กันรดซ้ำก่อนเซ็นเซอร์เห็นผล', 'Avoids watering again too soon'), AiTone.good),
    'ok' => AiStep(t('ยังไม่ต้องรด', 'No watering needed'),
        rain < 0 ? t('ยังไม่มีพยากรณ์ฝน (ต้องต่อเน็ต)', 'No rain forecast yet (needs internet)') : t('โอกาสฝน 3 ชม. ข้างหน้า $rain%', 'Rain in next 3 h: $rain%'),
        AiTone.good),
    _ => null,
  };
  if (last != null) steps.add(last);

  final inputs = <AiInput>[
    AiInput(t('ความชื้นดิน', 'Soil moisture'), soil == null ? '-' : '${soil.round()} %', soil == null ? null : soil / 100,
        t('เซ็นเซอร์ดิน', 'Soil sensor')),
    AiInput(t('น้ำที่พืชใช้ไปแล้ว', 'Water used by plants'), pct(dep), dep,
        pAdj == null ? '' : t('จุดต้องรด ${pct(pAdj)}', 'Threshold ${pct(pAdj)}')),
    AiInput(t('อากาศ', 'Air'),
        temp == null ? '-' : '${temp.toStringAsFixed(1)}°${hum == null ? '' : t(' · ชื้น ${hum.round()}%', ' · ${hum.round()}% RH')}',
        temp == null ? null : ((temp - 20) / 20).clamp(0.0, 1.0),
        t('ร้อนและแห้ง = พืชใช้น้ำเร็ว', 'Hot and dry = faster water use')),
    AiInput(t('โอกาสฝน 3 ชม. ข้างหน้า', 'Rain chance next 3 h'), rain < 0 ? t('ยังไม่มี', 'n/a') : '$rain %',
        rain < 0 ? null : rain / 100, t('พยากรณ์ Open-Meteo', 'Open-Meteo forecast')),
  ];

  return AiPlotView(
    index: idx,
    title: t('แปลง ${idx + 1} · $crop', 'Plot ${idx + 1} · $crop') + (act ? '' : t(' (แนะนำอย่างเดียว)', ' (suggest only)')),
    decision: decision,
    tone: tone,
    subline: subline,
    steps: steps,
    inputs: inputs,
  );
}

List<AiPlotView> explainAll(Map<String, dynamic> ai, {required bool thai}) {
  final plots = (ai['plots'] as List?) ?? const <Object?>[];
  final out = <AiPlotView>[];
  for (final p in plots) {
    if (p is! Map) continue;
    final v = explainPlot(ai, p.cast<String, dynamic>(), thai: thai);
    if (v != null) out.add(v);
  }
  return out;
}

/// ประโยคเดียวสำหรับการ์ด AI บนหน้าหลัก: เรื่องที่สำคัญที่สุดก่อน
String aiHeadline(Map<String, dynamic>? ai, {required bool thai}) {
  String t(String th, String en) => thai ? th : en;
  if (ai == null) return t('กำลังถาม AI ในกล่อง…', 'Asking the box AI…');
  final views = explainAll(ai, thai: thai);
  if (views.isEmpty) {
    return t('ยังไม่มีแปลงที่ให้ AI ดูแล เพิ่มแปลงเพื่อเริ่ม', 'No plots for the AI yet. Add one to start.');
  }
  const order = [AiTone.problem, AiTone.active, AiTone.wait, AiTone.neutral, AiTone.good];
  views.sort((a, b) => order.indexOf(a.tone).compareTo(order.indexOf(b.tone)));
  final v = views.first;
  final crop = v.title.split('·').last.split('(').first.trim();
  return '$crop: ${v.decision} · ${v.steps.isNotEmpty ? v.steps.last.title : v.subline}';
}
