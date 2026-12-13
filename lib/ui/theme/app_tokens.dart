import 'package:material_ui/material_ui.dart';

/// Spacing on a 4-point grid. Use these instead of raw numbers.
abstract final class AppSpace {
  static const xs = 4.0;
  static const sm = 8.0;
  static const md = 12.0;
  static const lg = 16.0;
  static const xl = 20.0;
  static const xxl = 24.0;
  static const xxxl = 32.0;

  /// Horizontal padding of every screen.
  static const screen = EdgeInsets.symmetric(horizontal: lg);
}

/// Corner radii.
abstract final class AppRadius {
  static const chip = 8.0;
  static const md = 12.0;
  static const lg = 16.0;
  static const xl = 20.0;
  static const sheet = 24.0;

  static final card = BorderRadius.circular(lg);
  static final hero = BorderRadius.circular(xl);
  static final control = BorderRadius.circular(14);
}

/// Animation timing: short and purposeful (low-end phones included).
abstract final class AppMotion {
  static const fast = Duration(milliseconds: 150);
  static const normal = Duration(milliseconds: 220);
  static const slow = Duration(milliseconds: 300);
  static const curve = Curves.easeOutCubic;
}
