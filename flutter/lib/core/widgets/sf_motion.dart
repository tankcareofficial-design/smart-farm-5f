import 'package:flutter/material.dart';

/// เลื่อนขึ้น+จางเข้าเมื่อหน้าเปิด (หน่วงเป็นลำดับให้ดูเป็นแอปจริง)
/// เคารพการตั้งค่า "ลดภาพเคลื่อนไหว" ของเครื่อง
class FadeSlideIn extends StatefulWidget {
  const FadeSlideIn({super.key, required this.child, this.delayMs = 0, this.dy = 18});

  final Widget child;
  final int delayMs;
  final double dy;

  @override
  State<FadeSlideIn> createState() => _FadeSlideInState();
}

class _FadeSlideInState extends State<FadeSlideIn> with SingleTickerProviderStateMixin {
  static const int _durMs = 520;
  late final AnimationController _c;
  late final Animation<double> _t;
  bool _started = false;

  @override
  void initState() {
    super.initState();
    final total = _durMs + widget.delayMs;
    _c = AnimationController(vsync: this, duration: Duration(milliseconds: total));
    _t = CurvedAnimation(parent: _c, curve: Interval(widget.delayMs / total, 1, curve: Curves.easeOutCubic));
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) return;
    _started = true;
    if (MediaQuery.maybeOf(context)?.disableAnimations ?? false) {
      _c.value = 1;
    } else {
      _c.forward();
    }
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: _t,
    child: widget.child,
    builder: (context, child) => Opacity(
      opacity: _t.value,
      child: Transform.translate(offset: Offset(0, (1 - _t.value) * widget.dy), child: child),
    ),
  );
}

/// หัวข้อส่วน: แถบสีเขียวเล็กด้านซ้าย + ปุ่มลัดทางขวา (ถ้ามี)
class SFSectionTitle extends StatelessWidget {
  const SFSectionTitle(this.text, {super.key, this.action, this.onAction});

  final String text;
  final String? action;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.fromLTRB(4, 22, 0, 10),
      child: Row(children: <Widget>[
        Container(
          width: 4,
          height: 18,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(4),
            gradient: const LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: <Color>[Color(0xFF76C982), Color(0xFF2E7D32)],
            ),
          ),
        ),
        const SizedBox(width: 9),
        Expanded(
          child: Text(text,
              style: TextStyle(color: cs.onSurface, fontSize: 18, fontWeight: FontWeight.w900, letterSpacing: -.2)),
        ),
        if (action != null) TextButton(onPressed: onAction, child: Text(action!)),
      ]),
    );
  }
}
