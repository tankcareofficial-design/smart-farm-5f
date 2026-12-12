import 'package:flutter/material.dart';

import '../theme/sf_spacing.dart';
import '../ui/farm_kit.dart';

/// การ์ดมาตรฐานของแอป = Panel ของชุดหน้าตา (ขาว ขอบเขียวจาง เงานุ่ม กดแล้วยุบ)
class SFCard extends StatelessWidget {
  final Widget child;
  final EdgeInsetsGeometry padding;
  final VoidCallback? onTap;
  final bool highlighted;

  const SFCard({
    super.key,
    required this.child,
    this.padding = SFSpacing.cardPadding,
    this.onTap,
    this.highlighted = false,
  });

  @override
  Widget build(BuildContext context) =>
      Panel(padding: padding, onTap: onTap, highlighted: highlighted, child: child);
}
