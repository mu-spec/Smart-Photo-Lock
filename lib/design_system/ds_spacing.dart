import 'package:flutter/material.dart';

/// Shared 4 px spacing scale for screens and components.
abstract final class DsSpacing {
  static const double xxs = 2;
  static const double xs = 4;
  static const double sm = 8;
  static const double md = 12;
  static const double lg = 16;
  static const double xl = 24;
  static const double xxl = 32;
  static const double xxxl = 48;
}

abstract final class DsInsets {
  /// Standard full-screen content inset.
  static const EdgeInsets screen = EdgeInsets.fromLTRB(16, 8, 16, 24);

  /// Compact default card inset for the new, denser visual language.
  static const EdgeInsets card = EdgeInsets.all(DsSpacing.md);

  /// Compact tile/list-card inset.
  static const EdgeInsets cardCompact = EdgeInsets.all(DsSpacing.sm);

  /// Vertical padding for a single list row.
  static const EdgeInsets row = EdgeInsets.symmetric(vertical: DsSpacing.sm);
}
