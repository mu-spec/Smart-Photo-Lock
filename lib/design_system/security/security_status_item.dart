import 'package:flutter/material.dart';

import '../ds_context.dart';
import '../ds_palette.dart';
import '../ds_radii.dart';
import '../ds_spacing.dart';
import '../ds_tone.dart';
import '../widgets/ds_icon_badge.dart';
import 'security_level.dart';
import 'security_status_pill.dart';

/// A single protection row: tinted icon, title/subtitle, and a status pill.
///
/// Used on the Security tab for PIN, intruder selfie, stealth mode, ...
class SecurityStatusItem extends StatelessWidget {
  const SecurityStatusItem({
    super.key,
    required this.icon,
    required this.title,
    required this.level,
    this.subtitle,
    this.statusLabel,
    this.onTap,
    this.iconTone,
    this.compact = false,
  });

  final IconData icon;
  final String title;
  final String? subtitle;
  final SecurityLevel level;

  /// Overrides the pill label (defaults to [SecurityLevel.label]).
  final String? statusLabel;

  /// Optional tap action (e.g. opening the unlock screen from a status row).
  final VoidCallback? onTap;

  /// Optional pastel icon treatment for feature-grouped settings. When null,
  /// the existing level-tinted treatment is retained.
  final DsIconTone? iconTone;

  /// Tighter layout for dense but still comfortably tappable permission lists.
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final DsPalette palette = context.dsColors;
    final ThemeData theme = Theme.of(context);
    final Color toneColor = level.tone.colorOf(palette);
    final double badgeSize = compact ? 36 : 40;
    final Widget iconBadge = iconTone == null
        ? Container(
            width: badgeSize,
            height: badgeSize,
            decoration: BoxDecoration(
              color: toneColor.withValues(alpha: 0.12),
              borderRadius: BorderRadius.circular(DsRadii.md),
            ),
            child: Icon(icon, size: 20, color: toneColor),
          )
        : DsIconBadge(
            icon: icon,
            tone: iconTone!,
            size: badgeSize,
            iconSize: compact ? 18 : 20,
          );

    final Widget content = ConstrainedBox(
      constraints: const BoxConstraints(minHeight: 48),
      child: Padding(
        padding: EdgeInsets.symmetric(
          horizontal: compact ? DsSpacing.md : DsSpacing.lg,
          vertical: compact ? DsSpacing.xs : DsSpacing.sm + 2,
        ),
        child: Row(
          children: <Widget>[
            iconBadge,
            SizedBox(width: compact ? DsSpacing.sm : DsSpacing.md),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Text(
                    title,
                    style: theme.textTheme.titleSmall?.copyWith(
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  if (subtitle != null) ...<Widget>[
                    const SizedBox(height: 2),
                    Text(
                      subtitle!,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: palette.textSecondary,
                      ),
                    ),
                  ],
                ],
              ),
            ),
            const SizedBox(width: DsSpacing.sm),
            SecurityStatusPill(level: level, label: statusLabel),
          ],
        ),
      ),
    );

    final VoidCallback? onTap = this.onTap;
    if (onTap == null) {
      return content;
    }
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(DsRadii.md),
      child: content,
    );
  }
}
