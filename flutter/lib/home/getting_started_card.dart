import '../core/ui/app_icons.dart';
import 'package:flutter/material.dart';

import '../core/localization/app_localizations.dart';
import '../core/ui/farm_kit.dart';

/// ขั้นตอนเริ่มต้นใช้งาน 1 ขั้น
class StartStep {
  const StartStep({required this.title, required this.hint, required this.done, required this.tab, required this.button});

  final String title;
  final String hint;
  final bool done;
  final int tab; // แท็บที่ต้องไปทำขั้นนี้ (0 หน้าหลัก 1 อุปกรณ์ 2 กราฟ 3 กล้อง 4 ตั้งค่า)
  final String button;
}

/// สร้างรายการขั้นตอนจากสถานะจริงของระบบ (ฟังก์ชันล้วน ทดสอบได้)
List<StartStep> startSteps({
  required bool connected,
  required int devices,
  required bool automated,
  required bool thai,
}) {
  String t(String th, String en) => thai ? th : en;
  return <StartStep>[
    StartStep(
      title: t('ต่อกล่องควบคุมกับแอป', 'Connect the control box'),
      hint: t('เปิดไฟกล่อง แล้วเข้า ตั้งค่า → กล่องควบคุม', 'Power the box, then open Settings → Control box'),
      done: connected,
      tab: 4,
      button: t('ไปหน้าตั้งค่า', 'Open Settings'),
    ),
    StartStep(
      title: t('เพิ่มอุปกรณ์ตัวแรก', 'Add your first device'),
      hint: t('เช่น วาล์วน้ำ ปั๊ม พัดลม แล้วลองกดเปิด-ปิดดู', 'A valve, pump or fan — then try switching it'),
      done: devices > 0,
      tab: 1,
      button: t('ไปหน้าอุปกรณ์', 'Open Devices'),
    ),
    StartStep(
      title: t('ตั้งให้ทำงานเอง (ไม่บังคับ)', 'Let it run by itself (optional)'),
      hint: t('เลือกอุปกรณ์ แล้วเลือก ตามเวลา หรือ AI ช่วย', 'Pick a device, then choose Timer or AI'),
      done: automated,
      tab: 1,
      button: t('เลือกวิธีทำงาน', 'Choose how it runs'),
    ),
  ];
}

/// การ์ดนำทาง: บอกว่าต้องทำอะไรต่อ ขั้นต่อไปมีปุ่มใหญ่ปุ่มเดียว ทำครบแล้วการ์ดหายไปเอง
class GettingStartedCard extends StatelessWidget {
  const GettingStartedCard({super.key, required this.steps, required this.onGo});

  final List<StartStep> steps;
  final ValueChanged<int> onGo;

  @override
  Widget build(BuildContext context) {
    final doneCount = steps.where((s) => s.done).length;
    if (doneCount == steps.length) return const SizedBox.shrink();
    final next = steps.indexWhere((s) => !s.done);
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Panel(
        highlighted: true,
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Row(children: <Widget>[
              Expanded(
                child: Text(
                  context.l10n.text('เริ่มต้นใช้งาน', 'Getting started'),
                  style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800, color: context.titleColor),
                ),
              ),
              Text(
                '$doneCount/${steps.length}',
                style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: kLeaf),
              ),
            ]),
            const SizedBox(height: 8),
            ClipRRect(
              borderRadius: BorderRadius.circular(99),
              child: LinearProgressIndicator(
                value: doneCount / steps.length,
                minHeight: 8,
                backgroundColor: kLeaf.withValues(alpha: .12),
                color: kLeaf,
              ),
            ),
            const SizedBox(height: 12),
            for (final (i, s) in steps.indexed)
              Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: <Widget>[
                  Container(
                    width: 26,
                    height: 26,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: s.done ? kLeaf : (i == next ? kLeaf.withValues(alpha: .14) : context.borderColor),
                    ),
                    child: s.done
                        ? const Icon(AppIcons.check, size: 17, color: Colors.white)
                        : Text('${i + 1}', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w800, color: i == next ? kLeaf : context.mutedColor)),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: <Widget>[
                      Text(
                        s.title,
                        style: TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w800,
                          color: s.done ? context.mutedColor : context.titleColor,
                          decoration: s.done ? TextDecoration.lineThrough : null,
                        ),
                      ),
                      if (i == next)
                        Padding(
                          padding: const EdgeInsets.only(top: 2),
                          child: Text(s.hint, style: TextStyle(fontSize: 13, color: context.mutedColor)),
                        ),
                    ]),
                  ),
                ]),
              ),
            SizedBox(
              height: 52,
              width: double.infinity,
              child: FilledButton(
                key: const Key('start-next'),
                style: FilledButton.styleFrom(
                  backgroundColor: kLeaf,
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                ),
                onPressed: () => onGo(steps[next].tab),
                child: Text(steps[next].button, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800)),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
