import 'package:flutter/material.dart';

import '../core/localization/app_localizations.dart';
import '../models/output_device.dart';
import 'farm_status_text.dart';

/// การ์ดสถานะประโยคเดียว (บนสุดของหน้าหลัก)
class HomeStatusCard extends StatelessWidget {
  const HomeStatusCard({super.key, required this.status, required this.chips});

  final FarmStatusText status;
  final List<Widget> chips;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = switch (status.tone) {
      2 => (theme.colorScheme.errorContainer, theme.colorScheme.onErrorContainer, Icons.error_rounded),
      1 => (const Color(0xFFFFF1DD), const Color(0xFF7A4300), Icons.wb_sunny_rounded),
      _ => (theme.colorScheme.primaryContainer, theme.colorScheme.onPrimaryContainer, Icons.eco_rounded),
    };
    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(color: colors.$1, borderRadius: BorderRadius.circular(26)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: <Widget>[
        Row(children: <Widget>[
          Icon(colors.$3, color: colors.$2, size: 30),
          const SizedBox(width: 12),
          Expanded(
            child: Text(status.headline,
                style: theme.textTheme.headlineSmall?.copyWith(color: colors.$2, fontWeight: FontWeight.w800)),
          ),
        ]),
        const SizedBox(height: 8),
        Text(status.detail, style: theme.textTheme.titleMedium?.copyWith(color: colors.$2)),
        if (chips.isNotEmpty) ...<Widget>[
          const SizedBox(height: 14),
          Wrap(spacing: 8, runSpacing: 8, children: chips),
        ],
      ]),
    );
  }
}

/// ค่าเซ็นเซอร์แบบย่อ (ซ่อนเองถ้าไม่มีค่า)
class HomeValueChip extends StatelessWidget {
  const HomeValueChip({super.key, required this.icon, required this.label});

  final IconData icon;
  final String label;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        color: theme.colorScheme.surface.withValues(alpha: .7),
        borderRadius: BorderRadius.circular(40),
      ),
      child: Row(mainAxisSize: MainAxisSize.min, children: <Widget>[
        Icon(icon, size: 18),
        const SizedBox(width: 6),
        Text(label, style: theme.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w700)),
      ]),
    );
  }
}

/// ปุ่มอุปกรณ์ใหญ่: แตะครั้งเดียวเปิด/ปิด
class HomeDeviceTile extends StatelessWidget {
  const HomeDeviceTile({
    super.key,
    required this.device,
    required this.autoLabel,
    required this.busy,
    required this.onTap,
    required this.onLongPress,
  });

  final OutputDevice device;

  /// ข้อความโหมดอัตโนมัติ เช่น "ทำงานเอง" (null = กดเอง)
  final String? autoLabel;
  final bool busy;
  final VoidCallback onTap;
  final VoidCallback onLongPress;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final on = device.isOn;
    final bg = on ? theme.colorScheme.primary : theme.colorScheme.surfaceContainerHighest;
    final fg = on ? theme.colorScheme.onPrimary : theme.colorScheme.onSurface;
    return Semantics(
      button: true,
      toggled: on,
      label: device.name,
      child: InkWell(
        borderRadius: BorderRadius.circular(24),
        onTap: busy ? null : onTap,
        onLongPress: onLongPress,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 200),
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(24)),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: <Widget>[
            Row(children: <Widget>[
              Icon(device.icon, size: 34, color: fg),
              const Spacer(),
              if (busy)
                SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2.5, color: fg))
              else
                Text(on ? context.l10n.text('เปิด', 'ON') : context.l10n.text('ปิด', 'OFF'),
                    style: theme.textTheme.titleMedium?.copyWith(color: fg, fontWeight: FontWeight.w900)),
            ]),
            const Spacer(),
            Text(device.name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.titleMedium?.copyWith(color: fg, fontWeight: FontWeight.w800)),
            Text(autoLabel ?? context.l10n.text('กดเพื่อ${on ? 'ปิด' : 'เปิด'}', 'Tap to turn ${on ? 'off' : 'on'}'),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.bodyMedium?.copyWith(color: fg.withValues(alpha: .85))),
          ]),
        ),
      ),
    );
  }
}

class HomeAddTile extends StatelessWidget {
  const HomeAddTile({super.key, required this.onTap});

  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return InkWell(
      key: const Key('home-add-device'),
      borderRadius: BorderRadius.circular(24),
      onTap: onTap,
      child: Ink(
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(24),
          border: Border.all(color: theme.colorScheme.outlineVariant, width: 2),
        ),
        child: Column(mainAxisAlignment: MainAxisAlignment.center, children: <Widget>[
          Icon(Icons.add_rounded, size: 38, color: theme.colorScheme.primary),
          const SizedBox(height: 6),
          Text(context.l10n.text('เพิ่มอุปกรณ์', 'Add device'),
              style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w800)),
        ]),
      ),
    );
  }
}
