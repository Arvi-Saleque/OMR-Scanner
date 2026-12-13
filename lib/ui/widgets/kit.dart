import 'package:material_ui/material_ui.dart';

import '../theme/app_tokens.dart';
import '../theme/status_colors.dart';

/// Main actions pinned above the system bar, so they stay in reach while the
/// list scrolls (UI kit pattern 1).
class StickyActionBar extends StatelessWidget {
  final List<Widget> children;
  const StickyActionBar({super.key, required this.children});

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: StatusColors.of(context).card,
        border: Border(top: BorderSide(color: scheme.outlineVariant)),
      ),
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(AppSpace.lg, AppSpace.md, AppSpace.lg, AppSpace.md),
          child: Row(
            children: [
              for (var i = 0; i < children.length; i++) ...[
                if (i > 0) const SizedBox(width: AppSpace.md),
                Expanded(child: children[i]),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// Icon, a line on what's missing and what to do, and an optional action.
class EmptyState extends StatelessWidget {
  final IconData icon;
  final String title;
  final String? body;
  final Widget? action;
  const EmptyState({super.key, required this.icon, required this.title, this.body, this.action});

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(AppSpace.xxxl),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 48, color: scheme.primary),
            const SizedBox(height: AppSpace.lg),
            Text(title, style: t.titleMedium, textAlign: TextAlign.center),
            if (body != null) ...[
              const SizedBox(height: AppSpace.sm),
              Text(body!, style: t.bodyMedium?.copyWith(color: scheme.onSurfaceVariant), textAlign: TextAlign.center),
            ],
            if (action != null) ...[const SizedBox(height: AppSpace.xl), action!],
          ],
        ),
      ),
    );
  }
}

enum ChipTone { success, warning, urgent, info }

/// A small coloured label with a meaning (never colour alone: always text).
class StatusChip extends StatelessWidget {
  final String label;
  final ChipTone tone;
  final IconData? icon;
  const StatusChip(this.label, {super.key, required this.tone, this.icon});

  @override
  Widget build(BuildContext context) {
    final s = StatusColors.of(context);
    final (bg, fg) = switch (tone) {
      ChipTone.success => (s.successContainer, s.onSuccessContainer),
      ChipTone.warning => (s.warningContainer, s.onWarningContainer),
      ChipTone.urgent => (s.urgentContainer, s.onUrgentContainer),
      ChipTone.info => (s.infoContainer, s.onInfoContainer),
    };
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: AppSpace.sm, vertical: AppSpace.xs / 2),
      decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(AppRadius.chip)),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null) ...[Icon(icon, size: 16, color: fg), const SizedBox(width: AppSpace.xs)],
          Text(label, style: Theme.of(context).textTheme.bodySmall?.copyWith(color: fg)),
        ],
      ),
    );
  }
}

/// A card with a soft shadow (light) or a raised fill (dark).
class KitCard extends StatelessWidget {
  final Widget child;
  final EdgeInsetsGeometry padding;
  final VoidCallback? onTap;
  final Color? color;
  const KitCard({super.key, required this.child, this.padding = const EdgeInsets.all(AppSpace.lg), this.onTap, this.color});

  @override
  Widget build(BuildContext context) {
    final s = StatusColors.of(context);
    return DecoratedBox(
      decoration: BoxDecoration(borderRadius: AppRadius.card, boxShadow: s.cardShadow),
      child: Material(
        color: color ?? s.card,
        borderRadius: AppRadius.card,
        clipBehavior: Clip.antiAlias,
        child: InkWell(onTap: onTap, child: Padding(padding: padding, child: child)),
      ),
    );
  }
}

/// Asks before something that can't be undone. [danger] colours the
/// confirm button as destructive.
Future<bool> confirmAction(BuildContext context,
    {required String title, required String body, required String confirm, bool danger = false}) async {
  final scheme = Theme.of(context).colorScheme;
  final ok = await showDialog<bool>(
    context: context,
    builder: (c) => AlertDialog(
      title: Text(title),
      content: Text(body),
      actions: [
        TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('না')),
        FilledButton(
          style: danger ? FilledButton.styleFrom(backgroundColor: scheme.error, foregroundColor: scheme.onError) : null,
          onPressed: () => Navigator.pop(c, true),
          child: Text(confirm),
        ),
      ],
    ),
  );
  return ok == true;
}

void showSnack(BuildContext context, String message, {bool success = false}) {
  final s = StatusColors.of(context);
  ScaffoldMessenger.of(context).showSnackBar(SnackBar(
    content: Row(children: [
      if (success) ...[Icon(Icons.check_circle, color: s.successContainer), const SizedBox(width: AppSpace.sm)],
      Expanded(child: Text(message)),
    ]),
  ));
}
