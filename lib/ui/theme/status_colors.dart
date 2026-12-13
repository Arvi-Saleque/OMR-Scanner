import 'package:material_ui/material_ui.dart';

/// Semantic colors with a meaning: success, warning, info, urgent.
/// Each has a soft container and a readable foreground on it (>= 4.5:1).
/// Read with `StatusColors.of(context)`.
@immutable
class StatusColors extends ThemeExtension<StatusColors> {
  const StatusColors({
    required this.success,
    required this.successContainer,
    required this.onSuccessContainer,
    required this.warningContainer,
    required this.onWarningContainer,
    required this.infoContainer,
    required this.onInfoContainer,
    required this.urgentContainer,
    required this.onUrgentContainer,
    required this.card,
    required this.sunken,
    required this.cardShadow,
  });

  /// Filled success actions; white text on it.
  final Color success;
  final Color successContainer;
  final Color onSuccessContainer;
  final Color warningContainer;
  final Color onWarningContainer;
  final Color infoContainer;
  final Color onInfoContainer;
  final Color urgentContainer;
  final Color onUrgentContainer;

  /// Raised card fill and the sunken fill used inside cards / skeletons.
  final Color card;
  final Color sunken;

  /// Soft card shadow (empty in dark mode: depth comes from [card]).
  final List<BoxShadow> cardShadow;

  static const light = StatusColors(
    success: Color(0xFF15803D),
    successContainer: Color(0xFFDCFCE7),
    onSuccessContainer: Color(0xFF14532D),
    warningContainer: Color(0xFFFEF9C3),
    onWarningContainer: Color(0xFF713F12),
    infoContainer: Color(0xFFDBEAFE),
    onInfoContainer: Color(0xFF1E3A8A),
    urgentContainer: Color(0xFFFEE2E2),
    onUrgentContainer: Color(0xFF991B1B),
    card: Color(0xFFFFFFFF),
    sunken: Color(0xFFF1F5F9),
    cardShadow: [
      BoxShadow(color: Color(0x0A0F172A), blurRadius: 2, offset: Offset(0, 1)),
      BoxShadow(color: Color(0x0F0F172A), blurRadius: 20, offset: Offset(0, 6)),
    ],
  );

  static const dark = StatusColors(
    success: Color(0xFF15803D),
    successContainer: Color(0xFF052E16),
    onSuccessContainer: Color(0xFF86EFAC),
    warningContainer: Color(0xFF3B2A05),
    onWarningContainer: Color(0xFFFDE68A),
    infoContainer: Color(0xFF172554),
    onInfoContainer: Color(0xFFBFDBFE),
    urgentContainer: Color(0xFF450A0A),
    onUrgentContainer: Color(0xFFFCA5A5),
    card: Color(0xFF151C2C),
    sunken: Color(0xFF1E293B),
    cardShadow: [],
  );

  static StatusColors of(BuildContext context) =>
      Theme.of(context).extension<StatusColors>() ?? light;

  @override
  StatusColors copyWith() => this;

  @override
  StatusColors lerp(StatusColors? other, double t) =>
      other == null || t < 0.5 ? this : other;
}
