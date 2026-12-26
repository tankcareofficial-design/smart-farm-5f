/// ชุดหน้าตาแอป (ยกแบบจาก SipBuddy มาเป็นโทนเขียวของ Smart Farm+)
/// พื้นหลังไล่สี + การ์ดขาวเงานุ่ม + แถบเมนูลอย + เมนูกลุ่มแบบไอคอนสี
library;

import 'app_icons.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

// ───────────────────────── สี ─────────────────────────

const Color kLeaf = Color(0xFF2E7D32);
const Color kLeafBright = Color(0xFF43A047);
const Color kLeafLight = Color(0xFF76C982);
const Color kForest = Color(0xFF143D22);
const Color kMintBg = Color(0xFFEAF6EE);
const Color kSun = Color(0xFFF2A33A);
const Color kWater = Color(0xFF2E8BE6);
const Color kSoil = Color(0xFF9A6B3F);
const Color kBerry = Color(0xFF8E6BE8);
const Color kTeal = Color(0xFF16A394);
const Color kRose = Color(0xFFE5534B);

/// ไล่สีการ์ดหลัก แถบเมนูที่เลือก และปุ่มเด่น
const List<Color> kHeroGradient = <Color>[
  Color(0xFF6FD98A),
  Color(0xFF34A853),
  Color(0xFF1F7A3A),
];

extension FarmColors on BuildContext {
  bool get isDark => Theme.of(this).brightness == Brightness.dark;
  Color get panelColor => isDark ? const Color(0xFF17251C) : Colors.white;
  Color get titleColor => isDark ? Colors.white : kForest;
  Color get mutedColor => isDark ? const Color(0xFFA9C2B0) : const Color(0xFF5E7A66);
  Color get borderColor => isDark ? const Color(0xFF26402E) : const Color(0xFFD9EEDF);
}

// ───────────────────────── การเคลื่อนไหว ─────────────────────────

/// กดแล้วยุบเล็กน้อย (การ์ดและปุ่มที่แตะได้)
class Pressable extends StatefulWidget {
  const Pressable({super.key, required this.child, this.onTap, this.scale = .97});

  final Widget child;
  final VoidCallback? onTap;
  final double scale;

  @override
  State<Pressable> createState() => _PressableState();
}

class _PressableState extends State<Pressable> {
  bool _down = false;

  void _set(bool v) {
    if (_down != v) setState(() => _down = v);
  }

  @override
  Widget build(BuildContext context) {
    if (widget.onTap == null) return widget.child;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTapDown: (_) => _set(true),
      onTapUp: (_) => _set(false),
      onTapCancel: () => _set(false),
      onTap: widget.onTap,
      child: AnimatedScale(
        scale: _down ? widget.scale : 1,
        duration: const Duration(milliseconds: 130),
        curve: Curves.easeOut,
        child: widget.child,
      ),
    );
  }
}

// ───────────────────────── พื้นผิว ─────────────────────────

/// พื้นหลังไล่สีเขียวอ่อนทั้งแอป พร้อมวงสีจาง ๆ สองวง
class AppBackground extends StatelessWidget {
  const AppBackground({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final dark = context.isDark;
    return DecoratedBox(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: dark
              ? const <Color>[Color(0xFF0E1A12), Color(0xFF122218)]
              : const <Color>[Color(0xFFE0F4E6), Color(0xFFF5FBF7)],
        ),
      ),
      child: Stack(children: <Widget>[
        Positioned(
          top: -90,
          right: -70,
          child: _Blob(size: 300, color: kLeafLight.withValues(alpha: dark ? .10 : .24)),
        ),
        Positioned(
          bottom: 140,
          left: -110,
          child: _Blob(size: 300, color: const Color(0xFF7FD6C2).withValues(alpha: dark ? .06 : .16)),
        ),
        Positioned.fill(child: child),
      ]),
    );
  }
}

class _Blob extends StatelessWidget {
  const _Blob({required this.size, required this.color});

  final double size;
  final Color color;

  @override
  Widget build(BuildContext context) => IgnorePointer(
        child: Container(
          width: size,
          height: size,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            gradient: RadialGradient(colors: <Color>[color, color.withValues(alpha: 0)]),
          ),
        ),
      );
}

/// การ์ดขาว ขอบเขียวจาง เงานุ่มโทนเขียว
class Panel extends StatelessWidget {
  const Panel({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(16),
    this.onTap,
    this.highlighted = false,
  });

  final Widget child;
  final EdgeInsetsGeometry padding;
  final VoidCallback? onTap;
  final bool highlighted;

  @override
  Widget build(BuildContext context) {
    return Pressable(
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 200),
        padding: padding,
        decoration: BoxDecoration(
          color: context.panelColor,
          borderRadius: BorderRadius.circular(24),
          border: Border.all(
            color: highlighted ? kLeafLight : context.borderColor,
            width: highlighted ? 1.6 : 1,
          ),
          boxShadow: <BoxShadow>[
            BoxShadow(
              color: (context.isDark ? Colors.black : kLeaf).withValues(alpha: context.isDark ? .18 : .08),
              blurRadius: 24,
              offset: const Offset(0, 10),
            ),
          ],
        ),
        // ให้ ListTile/ปุ่มข้างในวาดแสงกดบนการ์ด ไม่โดนพื้นการ์ดบัง
        child: Material(type: MaterialType.transparency, child: child),
      ),
    );
  }
}

/// การ์ดเด่นไล่สีเขียว
class GlowPanel extends StatelessWidget {
  const GlowPanel({super.key, required this.child, this.padding = const EdgeInsets.all(20), this.onTap});

  final Widget child;
  final EdgeInsetsGeometry padding;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return Pressable(
      onTap: onTap,
      child: Container(
        width: double.infinity,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(28),
          gradient: const LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: kHeroGradient),
          boxShadow: <BoxShadow>[
            BoxShadow(color: kLeaf.withValues(alpha: context.isDark ? .22 : .30), blurRadius: 28, offset: const Offset(0, 12)),
          ],
        ),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(28),
          child: Stack(children: <Widget>[
            Positioned(
              top: -40,
              right: -30,
              child: Container(
                width: 150,
                height: 150,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  gradient: RadialGradient(colors: <Color>[
                    Colors.white.withValues(alpha: .26),
                    Colors.white.withValues(alpha: 0),
                  ]),
                ),
              ),
            ),
            Padding(padding: padding, child: child),
          ]),
        ),
      ),
    );
  }
}

/// หัวข้อกลุ่ม: แถบเขียวสั้นทางซ้าย
class SectionTitle extends StatelessWidget {
  const SectionTitle(this.text, {super.key, this.action, this.onAction});

  final String text;
  final String? action;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(4, 22, 0, 10),
      child: Row(children: <Widget>[
        Container(
          width: 4,
          height: 17,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(4),
            gradient: const LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: <Color>[kLeafLight, kLeaf],
            ),
          ),
        ),
        const SizedBox(width: 9),
        Expanded(
          child: Text(text, style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: context.titleColor)),
        ),
        if (action != null) TextButton(onPressed: onAction, child: Text(action!)),
      ]),
    );
  }
}

/// หัวแท็บ: ไอคอนในกล่องไล่สี + ชื่อ + คำอธิบาย
class PageHeader extends StatelessWidget {
  const PageHeader({super.key, required this.title, this.subtitle, this.icon, this.useLogo = false, this.trailing});

  final String title;
  final String? subtitle;
  final IconData? icon;
  final bool useLogo;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final tile = useLogo
        ? ClipRRect(
            borderRadius: BorderRadius.circular(16),
            child: Image.asset('assets/icon/app_icon.png', width: 54, height: 54, fit: BoxFit.cover),
          )
        : Container(
            width: 54,
            height: 54,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(16),
              gradient: const LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: kHeroGradient),
              boxShadow: <BoxShadow>[BoxShadow(color: kLeaf.withValues(alpha: .28), blurRadius: 14, offset: const Offset(0, 6))],
            ),
            child: Icon(icon ?? AppIcons.leaf, color: Colors.white, size: 28),
          );
    return Row(children: <Widget>[
      tile,
      const SizedBox(width: 14),
      Expanded(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: <Widget>[
          Text(title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: 25, fontWeight: FontWeight.w900, letterSpacing: -.3, color: context.titleColor)),
          if (subtitle != null)
            Text(subtitle!,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: 13.5, color: context.mutedColor)),
        ]),
      ),
      ?trailing,
    ]);
  }
}

// ───────────────────────── เมนูกลุ่ม ─────────────────────────

/// การ์ดขาวที่รวมเมนูหลายแถว
class MenuGroup extends StatelessWidget {
  const MenuGroup({super.key, required this.children});
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => Panel(
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: Column(children: children),
      );
}

/// เมนู 1 แถว: ไอคอนในกล่องสีอ่อน, ชื่อ + คำอธิบาย, ป้ายสถานะ, ลูกศร
class MenuRow extends StatelessWidget {
  const MenuRow({
    super.key,
    required this.icon,
    required this.color,
    required this.title,
    this.onTap,
    this.subtitle,
    this.badge,
    this.badgeOn = false,
    this.last = false,
    this.trailing,
  });

  final IconData icon;
  final Color color;
  final String title;
  final String? subtitle;
  final String? badge;
  final bool badgeOn;
  final bool last;
  final Widget? trailing;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) => Column(children: <Widget>[
        Material(
          color: Colors.transparent,
          child: InkWell(
            borderRadius: BorderRadius.circular(18),
            onTap: onTap,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
              child: Row(children: <Widget>[
                Container(
                  width: 42,
                  height: 42,
                  decoration: BoxDecoration(
                    color: color.withValues(alpha: context.isDark ? .24 : .13),
                    borderRadius: BorderRadius.circular(13),
                  ),
                  child: Icon(icon, color: color, size: 22),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: <Widget>[
                    Text(title, style: TextStyle(color: context.titleColor, fontSize: 15, fontWeight: FontWeight.w800)),
                    if (subtitle != null) ...<Widget>[
                      const SizedBox(height: 2),
                      Text(subtitle!,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(color: context.mutedColor, fontSize: 12.5)),
                    ],
                  ]),
                ),
                if (badge != null)
                  Container(
                    margin: const EdgeInsets.only(right: 6, left: 6),
                    padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
                    decoration: BoxDecoration(
                      color: (badgeOn ? kLeafBright : context.mutedColor).withValues(alpha: .15),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Text(badge!,
                        style: TextStyle(
                            color: badgeOn ? kLeaf : context.mutedColor, fontSize: 12.5, fontWeight: FontWeight.w800)),
                  ),
                trailing ?? Icon(AppIcons.chevronRight, color: context.mutedColor.withValues(alpha: .7)),
              ]),
            ),
          ),
        ),
        if (!last) Divider(height: 1, indent: 70, endIndent: 14, color: context.borderColor),
      ]);
}

/// แถวข้อมูล: ไอคอน + ป้ายเล็ก + ค่าตัวหนา (หน้าเกี่ยวกับ/บัญชี)
class InfoRow extends StatelessWidget {
  const InfoRow({super.key, required this.icon, required this.label, required this.value, this.last = false, this.color});

  final IconData icon;
  final String label;
  final String value;
  final bool last;
  final Color? color;

  @override
  Widget build(BuildContext context) => Column(children: <Widget>[
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 12),
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: <Widget>[
            Icon(icon, color: color ?? kLeaf, size: 22),
            const SizedBox(width: 14),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: <Widget>[
                Text(label, style: TextStyle(color: context.mutedColor, fontSize: 12.5)),
                const SizedBox(height: 2),
                SelectableText(value,
                    style: TextStyle(color: context.titleColor, fontSize: 15, fontWeight: FontWeight.w800)),
              ]),
            ),
          ]),
        ),
        if (!last) Divider(height: 1, color: context.borderColor),
      ]);
}

/// หน้าย่อย: ลูกศรกลับ + ชื่อใหญ่ + เนื้อหาบนพื้นหลังไล่สี
class SubPage extends StatelessWidget {
  const SubPage({super.key, required this.title, required this.children, this.actions});

  final String title;
  final List<Widget> children;
  final List<Widget>? actions;

  @override
  Widget build(BuildContext context) => Scaffold(
        backgroundColor: Colors.transparent,
        body: AppBackground(
          child: SafeArea(
            child: ListView(
              padding: const EdgeInsets.fromLTRB(18, 8, 18, 32),
              children: <Widget>[
                Row(children: <Widget>[
                  IconButton(
                    onPressed: () => Navigator.of(context).maybePop(),
                    icon: Icon(AppIcons.arrowLeft, color: context.titleColor),
                  ),
                  const SizedBox(width: 4),
                  Expanded(
                    child: Text(title,
                        style: TextStyle(color: context.titleColor, fontSize: 22, fontWeight: FontWeight.w900)),
                  ),
                  ...?actions,
                ]),
                const SizedBox(height: 10),
                ...children,
              ],
            ),
          ),
        ),
      );
}

// ───────────────────────── แถบเมนูลอย ─────────────────────────

class NavItem {
  const NavItem(this.icon, this.selectedIcon, this.label);
  final IconData icon;
  final IconData selectedIcon;
  final String label;
}

/// แถบเมนูล่างแบบลอย มีเม็ดไล่สีเลื่อนไปยังแท็บที่เลือก
class FloatingNav extends StatelessWidget {
  const FloatingNav({super.key, required this.index, required this.onTap, required this.items});

  final int index;
  final ValueChanged<int> onTap;
  final List<NavItem> items;

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 4, 14, 10),
        child: Container(
          height: 68,
          decoration: BoxDecoration(
            color: context.panelColor.withValues(alpha: context.isDark ? .96 : .95),
            borderRadius: BorderRadius.circular(28),
            border: Border.all(color: context.borderColor),
            boxShadow: <BoxShadow>[
              BoxShadow(
                color: (context.isDark ? Colors.black : kLeaf).withValues(alpha: context.isDark ? .35 : .15),
                blurRadius: 30,
                offset: const Offset(0, 12),
              ),
            ],
          ),
          child: LayoutBuilder(builder: (context, c) {
            final w = c.maxWidth / items.length;
            return Stack(children: <Widget>[
              AnimatedPositioned(
                duration: const Duration(milliseconds: 380),
                curve: Curves.easeOutBack,
                left: index * w + 5,
                top: 6,
                width: w - 10,
                height: 54,
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(21),
                    gradient: const LinearGradient(
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                      colors: <Color>[Color(0xFF6FD98A), kLeaf],
                    ),
                    boxShadow: <BoxShadow>[
                      BoxShadow(color: kLeaf.withValues(alpha: .36), blurRadius: 14, offset: const Offset(0, 5)),
                    ],
                  ),
                ),
              ),
              Row(children: <Widget>[
                for (var i = 0; i < items.length; i++)
                  Expanded(
                    child: _NavButton(
                      item: items[i],
                      selected: i == index,
                      onTap: () {
                        if (i != index) HapticFeedback.selectionClick();
                        onTap(i);
                      },
                    ),
                  ),
              ]),
            ]);
          }),
        ),
      ),
    );
  }
}

class _NavButton extends StatelessWidget {
  const _NavButton({required this.item, required this.selected, required this.onTap});

  final NavItem item;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final color = selected ? Colors.white : context.mutedColor;
    return Semantics(
      button: true,
      selected: selected,
      label: item.label,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: Column(mainAxisAlignment: MainAxisAlignment.center, children: <Widget>[
          AnimatedScale(
            scale: selected ? 1.12 : 1,
            duration: const Duration(milliseconds: 320),
            curve: Curves.easeOutBack,
            child: Icon(selected ? item.selectedIcon : item.icon, color: color, size: 23),
          ),
          const SizedBox(height: 3),
          AnimatedDefaultTextStyle(
            duration: const Duration(milliseconds: 250),
            style: TextStyle(fontSize: 11, fontWeight: selected ? FontWeight.w800 : FontWeight.w600, color: color),
            child: Text(item.label, maxLines: 1),
          ),
        ]),
      ),
    );
  }
}
