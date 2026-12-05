import 'package:flutter/material.dart';

import '../core/theme/sf_colors.dart';

/// ชุดวิดเจ็ตสำหรับหน้าที่ต้องใช้ง่าย (ตัวใหญ่ ปุ่มใหญ่ มีแอนิเมชันเบา ๆ)
/// ถ้าเครื่องปิดแอนิเมชัน (การช่วยเหลือการเข้าถึง) จะแสดงภาพนิ่ง

bool _noMotion(BuildContext context) =>
    MediaQuery.maybeDisableAnimationsOf(context) ?? false;

/// ภาพประกอบวงกลม + ไอคอน ที่ "หายใจ" และมีวงคลื่นกระจายออก
class FriendlyPulse extends StatefulWidget {
  const FriendlyPulse({
    super.key,
    required this.icon,
    this.color = SFColors.primary,
    this.size = 150,
    this.ripple = true,
  });

  final IconData icon;
  final Color color;
  final double size;
  final bool ripple;

  @override
  State<FriendlyPulse> createState() => _FriendlyPulseState();
}

class _FriendlyPulseState extends State<FriendlyPulse>
    with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1800),
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_noMotion(context)) {
      _c.stop();
    } else if (!_c.isAnimating) {
      _c.repeat();
    }
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final s = widget.size;
    return SizedBox(
      width: s * 1.35,
      height: s * 1.35,
      child: AnimatedBuilder(
        animation: _c,
        builder: (context, _) {
          final t = _c.value;
          final breathe = 1 + 0.05 * (t < .5 ? t * 2 : (1 - t) * 2);
          return Stack(
            alignment: Alignment.center,
            children: [
              if (widget.ripple)
                Container(
                  width: s * (1 + .35 * t),
                  height: s * (1 + .35 * t),
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: widget.color.withValues(alpha: .18 * (1 - t)),
                  ),
                ),
              Transform.scale(
                scale: breathe,
                child: Container(
                  width: s,
                  height: s,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: widget.color.withValues(alpha: .13),
                  ),
                  child: Icon(widget.icon, size: s * .48, color: widget.color),
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}

/// เครื่องหมายถูกที่เด้งขึ้นครั้งเดียว
class SuccessBurst extends StatelessWidget {
  const SuccessBurst({super.key, this.size = 150});
  final double size;

  @override
  Widget build(BuildContext context) {
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: _noMotion(context) ? 1 : 0, end: 1),
      duration: const Duration(milliseconds: 700),
      curve: Curves.elasticOut,
      builder: (context, v, _) => Transform.scale(
        scale: v,
        child: Container(
          width: size,
          height: size,
          decoration: const BoxDecoration(
            shape: BoxShape.circle,
            color: SFColors.primary,
          ),
          child: Icon(
            Icons.check_rounded,
            size: size * .6,
            color: Colors.white,
          ),
        ),
      ),
    );
  }
}

/// ปุ่มหลักขนาดใหญ่ (สูง 60) กดง่าย
class BigButton extends StatelessWidget {
  const BigButton({
    super.key,
    required this.label,
    required this.onPressed,
    this.icon,
    this.busy = false,
    this.outlined = false,
  });

  final String label;
  final VoidCallback? onPressed;
  final IconData? icon;
  final bool busy;
  final bool outlined;

  @override
  Widget build(BuildContext context) {
    final child = busy
        ? const SizedBox(
            width: 26,
            height: 26,
            child: CircularProgressIndicator(strokeWidth: 3),
          )
        : Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (icon != null) ...[Icon(icon, size: 26), const SizedBox(width: 10)],
              Flexible(
                child: Text(
                  label,
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                    fontSize: 19,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
            ],
          );
    final style = ButtonStyle(
      minimumSize: const WidgetStatePropertyAll(Size.fromHeight(60)),
      shape: WidgetStatePropertyAll(
        RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
      ),
    );
    return outlined
        ? OutlinedButton(
            onPressed: busy ? null : onPressed,
            style: style,
            child: child,
          )
        : FilledButton(
            onPressed: busy ? null : onPressed,
            style: style,
            child: child,
          );
  }
}

/// จุดบอกขั้นตอน (ขั้นปัจจุบันยืดยาว)
class StepDots extends StatelessWidget {
  const StepDots({super.key, required this.count, required this.current});
  final int count;
  final int current;

  @override
  Widget build(BuildContext context) {
    final off = Theme.of(context).colorScheme.outlineVariant;
    return Row(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        for (var i = 0; i < count; i++)
          AnimatedContainer(
            duration: const Duration(milliseconds: 300),
            curve: Curves.easeOutCubic,
            margin: const EdgeInsets.symmetric(horizontal: 4),
            width: i == current ? 30 : 11,
            height: 11,
            decoration: BoxDecoration(
              color: i <= current ? SFColors.primary : off,
              borderRadius: BorderRadius.circular(6),
            ),
          ),
      ],
    );
  }
}

/// กล่องข้อความแจ้ง (สีตามความหมาย) ตัวอักษรใหญ่อ่านง่าย
class FriendlyNotice extends StatelessWidget {
  const FriendlyNotice({
    super.key,
    required this.text,
    this.error = false,
    this.icon,
  });
  final String text;
  final bool error;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    final color = error ? const Color(0xFFC62828) : const Color(0xFF1B5E20);
    final bg = error ? const Color(0xFFFFEBEE) : const Color(0xFFE8F5E9);
    return AnimatedSize(
      duration: const Duration(milliseconds: 250),
      child: Container(
        width: double.infinity,
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: bg,
          borderRadius: BorderRadius.circular(14),
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(
              icon ??
                  (error
                      ? Icons.error_outline_rounded
                      : Icons.check_circle_outline_rounded),
              color: color,
              size: 26,
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                text,
                style: TextStyle(
                  color: color,
                  fontSize: 16.5,
                  height: 1.45,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// ช่องกรอกตัวใหญ่
class BigField extends StatelessWidget {
  const BigField({
    super.key,
    required this.controller,
    required this.label,
    this.icon,
    this.obscure = false,
    this.onToggleObscure,
    this.keyboardType,
    this.textInputAction,
    this.onSubmitted,
    this.autofillHints,
  });

  final TextEditingController controller;
  final String label;
  final IconData? icon;
  final bool obscure;
  final VoidCallback? onToggleObscure;
  final TextInputType? keyboardType;
  final TextInputAction? textInputAction;
  final ValueChanged<String>? onSubmitted;
  final Iterable<String>? autofillHints;

  @override
  Widget build(BuildContext context) {
    return TextField(
      controller: controller,
      obscureText: obscure,
      keyboardType: keyboardType,
      textInputAction: textInputAction,
      onSubmitted: onSubmitted,
      autofillHints: autofillHints,
      style: const TextStyle(fontSize: 19),
      decoration: InputDecoration(
        labelText: label,
        labelStyle: const TextStyle(fontSize: 17),
        prefixIcon: icon == null ? null : Icon(icon, size: 26),
        suffixIcon: onToggleObscure == null
            ? null
            : IconButton(
                iconSize: 26,
                onPressed: onToggleObscure,
                icon: Icon(
                  obscure
                      ? Icons.visibility_rounded
                      : Icons.visibility_off_rounded,
                ),
              ),
        contentPadding: const EdgeInsets.symmetric(
          horizontal: 16,
          vertical: 20,
        ),
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(16)),
      ),
    );
  }
}
