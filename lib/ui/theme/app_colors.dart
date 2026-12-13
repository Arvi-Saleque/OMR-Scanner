import 'package:material_ui/material_ui.dart';

/// Raw palette. Only the theme reads these; widgets use the theme.
/// Brand: the app's pink (0xFFD6336C, its colour since phase 1).
abstract final class AppColors {
  /// Logo and decoration only: white text on it may fail contrast.
  static const brand = Color(0xFFD6336C);

  /// Buttons and filled actions: white text passes 4.5:1.
  static const primary = Color(0xFFC2255C);
  static const link = Color(0xFFA61E4D);
  static const linkDark = Color(0xFFFAA2C1);

  /// Dark mode actions: the deep pink is too dim on the dark card (3:1), so
  /// buttons go light pink with dark text (7:1 both ways).
  static const primaryDark = Color(0xFFF783AC);
  static const onPrimaryDark = Color(0xFF3A0A1C);

  static const ink = Color(0xFF0F172A);
  static const inkMuted = Color(0xFF475569);
  static const line = Color(0xFFE2E8F0);
  static const background = Color(0xFFF8FAFC);
  static const card = Color(0xFFFFFFFF);
  static const sunken = Color(0xFFF1F5F9);

  static const inkDark = Color(0xFFF1F5F9);
  static const inkMutedDark = Color(0xFFA3B1C6);
  static const lineDark = Color(0xFF273449);
  static const backgroundDark = Color(0xFF0B1120);
  static const cardDark = Color(0xFF151C2C);
  static const sunkenDark = Color(0xFF1E293B);
}
