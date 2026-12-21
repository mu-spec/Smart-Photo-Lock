import 'package:flutter/material.dart';

import '../ds_context.dart';
import '../ds_palette.dart';
import '../ds_radii.dart';

/// Pastel icon container used for feature rows and quick-access tiles.
///
/// Pass a semantic label only when the icon conveys information not already
/// stated by adjacent text. Otherwise the icon remains decorative to screen
/// readers.
enum DsIconTone { mint, blue, lavender, amber, brand }

class DsIconBadge extends StatelessWidget {
  const DsIconBadge({
    super.key,
    required this.icon,
    this.tone = DsIconTone.mint,
    this.size = 40,
    this.iconSize = 20,
    this.semanticLabel,
  });

  final IconData icon;
  final DsIconTone tone;
  final double size;
  final double iconSize;
  final String? semanticLabel;

  @override
  Widget build(BuildContext context) {
    final DsPalette palette = context.dsColors;
    final Color background = switch (tone) {
      DsIconTone.mint => palette.mint,
      DsIconTone.blue => palette.paleBlue,
      DsIconTone.lavender => palette.lavender,
      DsIconTone.amber => palette.softAmber,
      DsIconTone.brand => palette.primary.withValues(alpha: 0.12),
    };
    final Color foreground =
        tone == DsIconTone.brand ? palette.primary : _toneColor(palette);
    final Widget badge = SizedBox.square(
      dimension: size,
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: background,
          borderRadius: BorderRadius.circular(DsRadii.md),
        ),
        child: Center(
          child: Icon(icon, size: iconSize, color: foreground),
        ),
      ),
    );

    return semanticLabel == null
        ? ExcludeSemantics(child: badge)
        : Semantics(label: semanticLabel, child: badge);
  }

  Color _toneColor(DsPalette palette) => switch (tone) {
        DsIconTone.mint => palette.primary,
        DsIconTone.blue => palette.info,
        DsIconTone.lavender => palette.lavenderForeground,
        DsIconTone.amber => palette.warning,
        DsIconTone.brand => palette.primary,
      };
}
