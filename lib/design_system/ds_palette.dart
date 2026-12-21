import 'package:flutter/material.dart';

import '../app/theme/app_colors.dart';

/// Semantic color tokens for the whole app.
///
/// Components and screens consume this palette rather than choosing colors
/// individually. Light and dark themes share the same roles and status
/// meanings while maintaining accessible contrast in each appearance.
class DsPalette {
  const DsPalette({
    required this.brightness,
    required this.background,
    required this.surface,
    required this.surfaceElevated,
    required this.surfaceSubtle,
    required this.border,
    required this.textPrimary,
    required this.textSecondary,
    required this.primary,
    required this.onPrimary,
    required this.success,
    required this.warning,
    required this.danger,
    required this.info,
    required this.onError,
    required this.mint,
    required this.paleBlue,
    required this.lavender,
    required this.softAmber,
    required this.lavenderForeground,
  });

  /// Dark counterpart to the approved white-and-teal light appearance.
  static const DsPalette dark = DsPalette(
    brightness: Brightness.dark,
    background: AppColors.navy900,
    surface: AppColors.navy800,
    surfaceElevated: AppColors.navy700,
    surfaceSubtle: AppColors.navy600,
    border: Color(0xFF354641),
    textPrimary: AppColors.textPrimary,
    textSecondary: AppColors.textSecondary,
    primary: AppColors.accent,
    onPrimary: Color(0xFF08231F),
    success: AppColors.success,
    warning: AppColors.warning,
    danger: AppColors.danger,
    info: AppColors.info,
    onError: Color(0xFF2B1111),
    mint: Color(0xFF203D36),
    paleBlue: Color(0xFF203746),
    lavender: Color(0xFF342C43),
    softAmber: Color(0xFF403624),
    lavenderForeground: Color(0xFFC3B2EA),
  );

  /// White-first light appearance matching the approved references.
  static const DsPalette light = DsPalette(
    brightness: Brightness.light,
    background: Color(0xFFFFFFFF),
    surface: Color(0xFFFFFFFF),
    surfaceElevated: Color(0xFFFAFCFB),
    surfaceSubtle: Color(0xFFF3F8F6),
    border: Color(0xFFE2EAE7),
    textPrimary: Color(0xFF111827),
    textSecondary: Color(0xFF667085),
    primary: AppColors.brandTeal,
    onPrimary: Colors.white,
    success: Color(0xFF16845F),
    warning: Color(0xFFAA6509),
    danger: Color(0xFFC43D45),
    info: Color(0xFF3478B8),
    onError: Colors.white,
    mint: Color(0xFFE7F6F1),
    paleBlue: Color(0xFFEAF2FA),
    lavender: Color(0xFFF1EDFA),
    softAmber: Color(0xFFFFF4DF),
    lavenderForeground: Color(0xFF705A9B),
  );

  final Brightness brightness;

  // Surfaces and outlines.
  final Color background;
  final Color surface;
  final Color surfaceElevated;
  final Color surfaceSubtle;
  final Color border;

  // Text.
  final Color textPrimary;
  final Color textSecondary;

  // Brand action.
  final Color primary;
  final Color onPrimary;

  // State colors; the UI should also communicate state with text/icons.
  final Color success;
  final Color warning;
  final Color danger;
  final Color info;
  final Color onError;

  // Restrained feature-icon container colors.
  final Color mint;
  final Color paleBlue;
  final Color lavender;
  final Color softAmber;
  final Color lavenderForeground;

  /// Material [ColorScheme] derived from these semantic tokens.
  ColorScheme toColorScheme() {
    final ColorScheme base = brightness == Brightness.dark
        ? ColorScheme.dark(
            primary: primary,
            onPrimary: onPrimary,
            secondary: primary,
            onSecondary: onPrimary,
            error: danger,
            onError: onError,
            surface: surface,
            onSurface: textPrimary,
            outline: border,
            surfaceContainerHighest: surfaceElevated,
          )
        : ColorScheme.light(
            primary: primary,
            onPrimary: onPrimary,
            secondary: primary,
            onSecondary: onPrimary,
            error: danger,
            onError: onError,
            surface: surface,
            onSurface: textPrimary,
            outline: border,
            surfaceContainerHighest: surfaceElevated,
          );
    return base.copyWith(
      tertiary: info,
      errorContainer: danger.withValues(alpha: brightness == Brightness.dark ? 0.24 : 0.12),
      surfaceContainerLow: surfaceElevated,
      surfaceContainer: surfaceSubtle,
    );
  }
}
