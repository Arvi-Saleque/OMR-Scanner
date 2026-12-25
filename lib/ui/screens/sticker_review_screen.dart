import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';

import '../../core/scan/gray_image.dart';
import '../../core/sticker/sticker_scanner.dart';
import '../../core/sticker/sticker_values.dart';
import '../../models/hand_exam.dart';
import '../../services/hand_state.dart';
import '../../services/scan_service.dart';
import '../theme/app_tokens.dart';
import '../theme/status_colors.dart';
import '../widgets/digit_pad.dart';
import '../widgets/kit.dart';

/// Shows what was read from a sticker, box by box next to the photo of each
/// box. Boxes the app is not sure of are red; a tap on any box sets it.
/// Nothing is saved until every problem is fixed.
///
/// Returns true (to the camera) when a record was saved.
class StickerReviewScreen extends StatefulWidget {
  final StickerReading reading;

  /// Marks above this are held back (null: not known).
  final num? fullMarks;

  /// Rolls already scanned for this exam (normalised).
  final Set<String> takenRolls;

  /// A website exam's roll length: a longer roll is held back.
  final int? maxRollDigits;

  /// Words on the button that keeps a second scan of a roll anyway.
  final String replaceLabel;

  /// Keeps the result; returns the line to show once it is kept.
  final Future<String> Function(StickerResult result, int editedCells, bool replace) onSave;

  const StickerReviewScreen({
    super.key,
    required this.reading,
    required this.onSave,
    this.fullMarks,
    this.takenRolls = const {},
    this.maxRollDigits,
    this.replaceLabel = 'আগেরটা মুছে এটা রাখুন',
  });

  /// For a handwritten-marks exam kept on this phone (Excel mode).
  factory StickerReviewScreen.forHand(HandExam exam, StickerReading reading) => StickerReviewScreen(
        reading: reading,
        fullMarks: exam.fullMarks,
        takenRolls: exam.rolls,
        onSave: (r, edited, replace) async {
          await HandState.instance.saveRecord(exam,
              roll: r.roll!, marks: r.marks!, editedCells: edited, sticker: reading.sticker, replace: replace);
          return 'রোল ${r.roll}: ${formatStickerMarks(r.marks!)} নম্বর রাখা হলো';
        },
      );

  @override
  State<StickerReviewScreen> createState() => _StickerReviewScreenState();
}

class _StickerReviewScreenState extends State<StickerReviewScreen> {
  late final List<StickerCell> _roll = [for (final r in widget.reading.roll) StickerCell.fromReading(r)];
  late final List<StickerCell> _marks = [for (final r in widget.reading.marks) StickerCell.fromReading(r)];
  late StickerHalf _half = widget.reading.half == null
      ? StickerHalf.none
      : StickerHalf(ticked: widget.reading.half!.ticked, unsure: widget.reading.half!.unsure);
  late final Future<_Pictures> _pictures = _Pictures.load(widget.reading);
  bool _replace = false;
  bool _saving = false;

  StickerResult get _result => checkSticker(_roll, _marks,
      half: _half,
      fullMarks: widget.fullMarks,
      takenRolls: widget.takenRolls,
      allowDuplicate: _replace,
      maxRollDigits: widget.maxRollDigits);

  bool get _duplicate {
    final roll = checkSticker(_roll, _marks, allowDuplicate: true).roll;
    return roll != null && widget.takenRolls.contains(roll);
  }

  Future<void> _edit(List<StickerCell> cells, int i, ui.Image? picture, String label) async {
    final picked = await showModalBottomSheet<DigitPick>(
      context: context,
      builder: (_) => DigitPad(picture: picture, label: label, current: cells[i].digit),
    );
    if (picked == null) return;
    setState(() => cells[i] = cells[i].setByTeacher(picked.digit));
  }

  Future<void> _save() async {
    final r = _result;
    if (!r.ok || _saving) return;
    setState(() => _saving = true);
    final edited = [..._roll, ..._marks].where((c) => c.edited).length + (_half.edited ? 1 : 0);
    final line = await widget.onSave(r, edited, _replace);
    if (!mounted) return;
    showSnack(context, line, success: true);
    Navigator.pop(context, true);
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    final s = StatusColors.of(context);
    final r = _result;
    final duplicate = _duplicate;
    return Scaffold(
      appBar: AppBar(title: const Text('স্টিকার মিলিয়ে নিন')),
      bottomNavigationBar: StickyActionBar(children: [
        OutlinedButton.icon(
          onPressed: _saving ? null : () => Navigator.pop(context, false),
          icon: const Icon(Icons.replay),
          label: const Text('আবার তুলুন'),
        ),
        FilledButton.icon(
          onPressed: r.ok && !_saving ? _save : null,
          icon: const Icon(Icons.check),
          label: Text(_replace ? 'বদলে রাখুন' : 'রাখুন'),
        ),
      ]),
      body: FutureBuilder<_Pictures>(
        future: _pictures,
        builder: (context, snap) {
          final pics = snap.data;
          return ListView(
            padding: const EdgeInsets.all(AppSpace.lg),
            children: [
              if (pics != null)
                ClipRRect(
                  borderRadius: BorderRadius.circular(AppRadius.md),
                  child: AspectRatio(
                    aspectRatio: pics.sticker.width / pics.sticker.height,
                    child: RawImage(image: pics.sticker, fit: BoxFit.contain),
                  ),
                )
              else
                AspectRatio(
                  aspectRatio: widget.reading.geometry.w / widget.reading.geometry.h,
                  child: DecoratedBox(
                    decoration: BoxDecoration(color: s.sunken, borderRadius: BorderRadius.circular(AppRadius.md)),
                  ),
                ),
              const SizedBox(height: AppSpace.xl),
              _Summary(result: r),
              const SizedBox(height: AppSpace.lg),
              Text('রোল', style: t.titleMedium),
              const SizedBox(height: AppSpace.sm),
              _BoxRow(
                cells: _roll,
                pictures: pics?.roll,
                onTap: (i) => _edit(_roll, i, pics?.roll[i], 'রোলের ${i + 1} নম্বর ঘর'),
              ),
              const SizedBox(height: AppSpace.xl),
              Text('প্রাপ্ত নম্বর', style: t.titleMedium),
              const SizedBox(height: AppSpace.sm),
              _BoxRow(
                cells: _marks,
                pictures: pics?.marks,
                fill: 6,
                half: widget.reading.half == null
                    ? null
                    : _HalfTile(
                        half: _half,
                        picture: pics?.half,
                        onTap: () => setState(() => _half = _half.setByTeacher(!_half.ticked)),
                      ),
                onTap: (i) => _edit(_marks, i, pics?.marks[i], 'নম্বরের ${i + 1} নম্বর ঘর'),
              ),
              const SizedBox(height: AppSpace.xl),
              if (r.problems.isNotEmpty)
                KitCard(
                  color: s.urgentContainer,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      for (final p in r.problems)
                        Padding(
                          padding: const EdgeInsets.only(bottom: AppSpace.xs),
                          child: Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Icon(Icons.error_outline, size: 20, color: s.onUrgentContainer),
                              const SizedBox(width: AppSpace.sm),
                              Expanded(child: Text(p, style: t.bodyMedium?.copyWith(color: s.onUrgentContainer))),
                            ],
                          ),
                        ),
                      if (duplicate && !_replace)
                        Align(
                          alignment: AlignmentDirectional.centerStart,
                          child: TextButton(
                            onPressed: () => setState(() => _replace = true),
                            child: Text(widget.replaceLabel),
                          ),
                        ),
                    ],
                  ),
                )
              else if (_replace)
                KitCard(
                  color: s.warningContainer,
                  child: Text('এই রোলের আগের স্ক্যানটা মুছে এটা রাখা হবে।',
                      style: t.bodyMedium?.copyWith(color: s.onWarningContainer)),
                ),
              const SizedBox(height: AppSpace.md),
              Text('লাল ঘরের অঙ্ক অ্যাপ নিশ্চিত নয়। যেকোনো ঘরে চাপ দিয়ে ঠিক অঙ্ক বসানো যায়।',
                  style: t.bodySmall?.copyWith(color: scheme.onSurfaceVariant)),
            ],
          );
        },
      ),
    );
  }
}

class _Pictures {
  final ui.Image sticker;
  final List<ui.Image> roll, marks;
  final ui.Image? half;
  _Pictures(this.sticker, this.roll, this.marks, this.half);

  static Future<_Pictures> load(StickerReading r) async {
    Future<List<ui.Image>> all(List<GrayImage> g) => Future.wait(g.map(grayToUiImage));
    return _Pictures(await grayToUiImage(r.sticker), await all(r.rollImages), await all(r.marksImages),
        r.halfImage == null ? null : await grayToUiImage(r.halfImage!));
  }
}

/// What was read, in one line, or that it can't be saved yet.
class _Summary extends StatelessWidget {
  final StickerResult result;
  const _Summary({required this.result});

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Expanded(child: _Figure(label: 'রোল', value: result.roll ?? '—')),
        const SizedBox(width: AppSpace.md),
        Expanded(child: _Figure(label: 'নম্বর', value: result.marks == null ? '—' : formatStickerMarks(result.marks!))),
        const SizedBox(width: AppSpace.md),
        result.ok
            ? const StatusChip('ঠিক আছে', tone: ChipTone.success, icon: Icons.check)
            : const StatusChip('দেখে নিন', tone: ChipTone.urgent, icon: Icons.priority_high),
      ],
    );
  }
}

class _Figure extends StatelessWidget {
  final String label, value;
  const _Figure({required this.label, required this.value});

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label, style: t.bodySmall),
        Text(value, style: t.headlineSmall),
      ],
    );
  }
}

/// A row of boxes: the photo of each box over what was read from it.
class _BoxRow extends StatelessWidget {
  final List<StickerCell> cells;
  final List<ui.Image>? pictures;
  final void Function(int) onTap;

  /// Lay the boxes out as if there were this many (keeps marks boxes the same
  /// size as roll boxes).
  final int? fill;

  /// The small sticker's "½" box, right after the digit boxes.
  final Widget? half;
  const _BoxRow({required this.cells, required this.pictures, required this.onTap, this.fill, this.half});

  @override
  Widget build(BuildContext context) {
    final slots = fill ?? cells.length;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (var i = 0; i < slots; i++) ...[
          if (i > 0) const SizedBox(width: AppSpace.xs + 2),
          Expanded(
            child: i < cells.length
                ? _BoxTile(cell: cells[i], picture: pictures?[i], onTap: () => onTap(i), index: i)
                : i == cells.length && half != null
                    ? half!
                    : const SizedBox.shrink(),
          ),
        ],
      ],
    );
  }
}

/// The "½" box: its photo over "½" or "–". A tap turns it on or off.
class _HalfTile extends StatelessWidget {
  final StickerHalf half;
  final ui.Image? picture;
  final VoidCallback onTap;
  const _HalfTile({required this.half, required this.picture, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    final s = StatusColors.of(context);
    final (border, chipBg, chipFg) = half.unsure
        ? (scheme.error, s.urgentContainer, s.onUrgentContainer)
        : half.edited
        ? (scheme.primary, s.infoContainer, s.onInfoContainer)
        : (scheme.outlineVariant, s.sunken, scheme.onSurface);
    return Semantics(
      button: true,
      label: 'আধা নম্বরের ঘর: ${half.ticked ? 'দাগ আছে' : 'ফাঁকা'}${half.unsure ? ', নিশ্চিত নয়' : ''}',
      child: Material(
        color: s.card,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppRadius.chip),
          side: BorderSide(color: border, width: half.unsure ? 2 : 1),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Column(
            children: [
              AspectRatio(
                aspectRatio: 10.4 / 12,
                child: picture == null ? ColoredBox(color: s.sunken) : RawImage(image: picture, fit: BoxFit.contain),
              ),
              Container(
                width: double.infinity,
                color: chipBg,
                padding: const EdgeInsets.symmetric(vertical: AppSpace.xs),
                alignment: Alignment.center,
                // "½" is not in the Bangla font
                child: Text(half.ticked ? '½' : '–',
                    style: t.titleLarge?.copyWith(color: chipFg, fontFamilyFallback: const ['Roboto', 'sans-serif'])),
              ),
            ],
          ),
        ),
      ),
    );
  }
}


class _BoxTile extends StatelessWidget {
  final StickerCell cell;
  final ui.Image? picture;
  final VoidCallback onTap;
  final int index;
  const _BoxTile({required this.cell, required this.picture, required this.onTap, required this.index});

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    final s = StatusColors.of(context);
    final (border, chipBg, chipFg) = cell.unsure
        ? (scheme.error, s.urgentContainer, s.onUrgentContainer)
        : cell.edited
            ? (scheme.primary, s.infoContainer, s.onInfoContainer)
            : (scheme.outlineVariant, s.sunken, scheme.onSurface);
    final text = cell.digit?.toString() ?? '–';
    return Semantics(
      button: true,
      label: '${index + 1} নম্বর ঘর: ${cell.digit ?? 'ফাঁকা'}${cell.unsure ? ', নিশ্চিত নয়' : ''}',
      child: Material(
        color: s.card,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppRadius.chip),
          side: BorderSide(color: border, width: cell.unsure ? 2 : 1),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Column(
            children: [
              AspectRatio(
                aspectRatio: 10.4 / 12,
                child: picture == null
                    ? ColoredBox(color: s.sunken)
                    : RawImage(image: picture, fit: BoxFit.cover),
              ),
              Container(
                width: double.infinity,
                color: chipBg,
                padding: const EdgeInsets.symmetric(vertical: AppSpace.xs),
                alignment: Alignment.center,
                child: Text(text, style: t.titleLarge?.copyWith(color: chipFg)),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

