import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';

import '../theme/app_tokens.dart';

class DigitPick {
  final int? digit;
  const DigitPick(this.digit);
}

/// 0-9 and "empty", with the box's (or row's) photo large on top.
class DigitPad extends StatelessWidget {
  final ui.Image? picture;
  final String label;
  final int? current;

  /// Words on the "nothing here" key.
  final String emptyLabel;

  /// Height of the photo on top (a CQ row is wide and low).
  final double pictureHeight;
  const DigitPad({
    super.key,
    required this.picture,
    required this.label,
    required this.current,
    this.emptyLabel = 'ঘর ফাঁকা',
    this.pictureHeight = 120,
  });

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    Widget key(String text, DigitPick pick, {bool selected = false}) => SizedBox(
          height: 56,
          child: selected
              ? FilledButton(onPressed: () => Navigator.pop(context, pick), child: Text(text, style: t.titleLarge?.copyWith(color: scheme.onPrimary)))
              : OutlinedButton(onPressed: () => Navigator.pop(context, pick), child: Text(text, style: t.titleLarge)),
        );
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(AppSpace.lg, 0, AppSpace.lg, AppSpace.lg),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(label, style: t.titleMedium),
            const SizedBox(height: AppSpace.md),
            if (picture != null)
              Center(
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(AppRadius.md),
                  child: SizedBox(height: pictureHeight, child: RawImage(image: picture, fit: BoxFit.contain)),
                ),
              ),
            const SizedBox(height: AppSpace.lg),
            GridView.count(
              crossAxisCount: 5,
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              mainAxisSpacing: AppSpace.sm,
              crossAxisSpacing: AppSpace.sm,
              childAspectRatio: 1.3,
              children: [for (var d = 0; d < 10; d++) key('$d', DigitPick(d), selected: current == d)],
            ),
            const SizedBox(height: AppSpace.sm),
            key(emptyLabel, const DigitPick(null), selected: current == null),
          ],
        ),
      ),
    );
  }
}
