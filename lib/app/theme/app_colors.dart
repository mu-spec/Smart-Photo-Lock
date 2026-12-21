import 'package:flutter/material.dart';

/// Raw brand and semantic colors for Smart App Lock.
///
/// Screen code should use semantic design-system roles. These constants are
/// kept here as the single source of truth for the underlying brand hues.
abstract final class AppColors {
  // Dark theme surfaces (a quiet green-neutral charcoal, not pure black).
  static const Color navy900 = Color(0xFF101A19);
  static const Color navy800 = Color(0xFF172321);
  static const Color navy700 = Color(0xFF202E2B);
  static const Color navy600 = Color(0xFF293A36);

  // Brand teal. The lighter accent is used against dark surfaces for contrast.
  static const Color brandTeal = Color(0xFF087F70);
  static const Color brandTealDark = Color(0xFF06675E);
  static const Color accent = Color(0xFF55CDB5);
  static const Color accentDim = Color(0xFF39AF99);

  // Dark-theme text.
  static const Color textPrimary = Color(0xFFF2F6F5);
  static const Color textSecondary = Color(0xFFADBBB7);

  // Semantic states; always paired with labels/icons, never color alone.
  static const Color success = Color(0xFF42C795);
  static const Color danger = Color(0xFFF07878);
  static const Color warning = Color(0xFFF0B64D);
  static const Color info = Color(0xFF7EB6E8);
}
