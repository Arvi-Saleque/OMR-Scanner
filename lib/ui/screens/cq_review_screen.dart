import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';

import '../../core/cq/cq_strip_scanner.dart';
import '../../core/cq/cq_values.dart';
import '../../core/paper/paper_scanner.dart' show normalizeRoll;
import '../../core/scan/gray_image.dart';
import '../../core/sticker/sticker_values.dart';
import '../../models/site_cq_exam.dart';
import '../../services/scan_service.dart';
import '../theme/app_tokens.dart';
import '../theme/status_colors.dart';
import '../widgets/digit_pad.dart';
import '../widgets/kit.dart';

/// Shows what was read from a CQ bubble strip, row by row next to the photo
/// of each row (the handwritten digit is in the photo too, to compare).
/// Rows the app is not sure of are red; a tap on any row sets it. Nothing is
/// sent until every problem is fixed.
///
/// Returns true (to the camera) when the scan was kept.
class CqReviewScreen extends StatefulWidget {
  final SiteCqExam exam;
  final CqStripReading reading;
  final Set<String> takenRolls;

  /// Keeps the result; returns the line to show once it is kept.
  final String Function(CqResult result, int editedRows) onSave;

  const CqReviewScreen({
    super.key,
    required this.exam,
    required this.reading,
    required this.takenRolls,
    required this.onSave,
  });

  @override
  State<CqReviewScreen> createState() => _CqReviewScreenState();
}

const _places = ['শতক', 'দশক', 'একক'];

class _CqReviewScreenState extends State<CqReviewScreen> {
  late final List<StickerCell> _roll = [for (final q in widget.reading.roll) cqCell(q)];
  late final List<StickerCell> _marks = [for (final q in widget.reading.marks) cqCell(q)];
  late HalfCell _half = HalfCell(widget.reading.half);
  late final Future<_Pictures> _pictures = _Pictures.load(widget.reading);
  bool _again = false;

  CqResult get _result => checkCq(_roll, _marks, _half,
      fullMarks: widget.exam.cqFullMarks, takenRolls: widget.takenRolls, allowDuplicate: _again);

  bool get _duplicate {
    final roll = checkCq(_roll, _marks, _half, allowDuplicate: true).roll;
    return !_again && roll != null && widget.takenRolls.contains(normalizeRoll(roll));
  }

  Future<void> _edit(List<StickerCell> cells, int i, ui.Image? picture, String label) async {
    final picked = await showModalBottomSheet<DigitPick>(
      context: context,
      builder: (_) => DigitPad(
        picture: picture,
        label: label,
        current: cells[i].digit,
        emptyLabel: 'কিছু ভরাট নেই',
        pictureHeight: 64,
      ),
    );
    if (picked == null) return;
    setState(() => cells[i] = cells[i].setByTeacher(picked.digit));
  }

  void _save() {
    final r = _result;
    if (!r.ok) return;
    final edited = [..._roll, ..._marks].where((c) => c.edited).length + (_half.edited ? 1 : 0);
    final line = widget.onSave(r, edited);
    showSnack(context, line, success: true);
    Navigator.pop(context, true);
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    final s = StatusColors.of(context);
    final r = _result;
    return Scaffold(
      appBar: AppBar(title: const Text('CQ স্ট্রিপ মিলিয়ে নিন')),
      bottomNavigationBar: StickyActionBar(children: [
        OutlinedButton.icon(
          onPressed: () => Navigator.pop(context, false),
          icon: const Icon(Icons.replay),
          label: const Text('আবার তুলুন'),
        ),
        FilledButton.icon(
          onPressed: r.ok ? _save : null,
          icon: const Icon(Icons.cloud_upload_outlined),
          label: const Text('পাঠান'),
        ),
      ]),
      body: FutureBuilder<_Pictures>(
        future: _pictures,
        builder: (context, snap) {
          final pics = snap.data;
          return ListView(
            padding: const EdgeInsets.all(AppSpace.lg),
            children: [
              _Summary(result: r, rollDigits: widget.exam.rollDigits),
              const SizedBox(height: AppSpace.lg),
              Text('রোল', style: t.titleMedium),
              const SizedBox(height: AppSpace.sm),
              for (var i = 0; i < _roll.length; i++)
                _RowTile(
                  cell: _roll[i],
                  picture: pics?.roll[i],
                  label: 'রোলের ${i + 1} নম্বর অঙ্ক',
                  onTap: () => _edit(_roll, i, pics?.roll[i], 'রোলের ${i + 1} নম্বর অঙ্ক'),
                ),
              const SizedBox(height: AppSpace.lg),
              Text('প্রাপ্ত নম্বর', style: t.titleMedium),
              const SizedBox(height: AppSpace.sm),
              for (var i = 0; i < 3; i++)
                _RowTile(
                  cell: _marks[i],
                  picture: pics?.marks[i],
                  label: _places[i],
                  blankText: '0',
                  onTap: () => _edit(_marks, i, pics?.marks[i], 'নম্বরের ${_places[i]}'),
                ),
              _HalfTile(
                half: _half,
                picture: pics?.half,
                onChanged: (v) => setState(() => _half = HalfCell(v, edited: true)),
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
                      if (_duplicate)
                        Align(
                          alignment: AlignmentDirectional.centerStart,
                          child: TextButton(
                            onPressed: () => setState(() => _again = true),
                            child: const Text('তবুও পাঠান, নতুনটা ধরা হবে'),
                          ),
                        ),
                    ],
                  ),
                ),
              const SizedBox(height: AppSpace.md),
              Text(
                'প্রতি সারিতে ছবির পাশে অ্যাপ যা পড়েছে তা লেখা। লাল সারি অ্যাপ নিশ্চিত নয়। '
                'যেকোনো সারিতে চাপ দিয়ে ঠিক অঙ্ক বসানো যায়।',
                style: t.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
              ),
              if (pics != null) ...[
                const SizedBox(height: AppSpace.lg),
                ClipRRect(
                  borderRadius: BorderRadius.circular(AppRadius.md),
                  child: AspectRatio(
                    aspectRatio: pics.strip.width / pics.strip.height,
                    child: RawImage(image: pics.strip, fit: BoxFit.contain),
                  ),
                ),
              ],
            ],
          );
        },
      ),
    );
  }
}

class _Pictures {
  final ui.Image strip, half;
  final List<ui.Image> roll, marks;
  _Pictures(this.strip, this.half, this.roll, this.marks);

  static Future<_Pictures> load(CqStripReading r) async {
    Future<List<ui.Image>> all(List<GrayImage> g) => Future.wait(g.map(grayToUiImage));
    return _Pictures(
        await grayToUiImage(r.strip), await grayToUiImage(r.halfImage), await all(r.rollImages), await all(r.marksImages));
  }
}

class _Summary extends StatelessWidget {
  final CqResult result;
  final int rollDigits;
  const _Summary({required this.result, required this.rollDigits});

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    Widget figure(String label, String value) => Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [Text(label, style: t.bodySmall), Text(value, style: t.headlineSmall)],
        );
    return Row(
      children: [
        Expanded(child: figure('রোল', result.roll ?? '—')),
        const SizedBox(width: AppSpace.md),
        Expanded(child: figure('নম্বর', result.marks == null ? '—' : formatMarks(result.marks!))),
        const SizedBox(width: AppSpace.md),
        result.ok
            ? const StatusChip('ঠিক আছে', tone: ChipTone.success, icon: Icons.check)
            : const StatusChip('দেখে নিন', tone: ChipTone.urgent, icon: Icons.priority_high),
      ],
    );
  }
}

/// One row: its photo (handwriting box and ten bubbles) and what was read.
class _RowTile extends StatelessWidget {
  final StickerCell cell;
  final ui.Image? picture;
  final String label;
  final String blankText;
  final VoidCallback onTap;
  const _RowTile({
    required this.cell,
    required this.picture,
    required this.label,
    required this.onTap,
    this.blankText = '–',
  });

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
    final text = cell.unsure ? '?' : (cell.digit?.toString() ?? blankText);
    return Padding(
      padding: const EdgeInsets.only(bottom: AppSpace.sm),
      child: Semantics(
        button: true,
        label: '$label: ${cell.digit ?? 'ভরাট নেই'}${cell.unsure ? ', নিশ্চিত নয়' : ''}',
        child: Material(
          color: s.card,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(AppRadius.chip),
            side: BorderSide(color: border, width: cell.unsure ? 2 : 1),
          ),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: onTap,
            child: SizedBox(
              height: 48,
              child: Row(
                children: [
                  Expanded(
                    child: picture == null
                        ? ColoredBox(color: s.sunken)
                        : RawImage(image: picture, fit: BoxFit.contain, alignment: Alignment.centerLeft),
                  ),
                  Container(
                    width: 56,
                    color: chipBg,
                    alignment: Alignment.center,
                    child: Text(text, style: t.titleLarge?.copyWith(color: chipFg)),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _HalfTile extends StatelessWidget {
  final HalfCell half;
  final ui.Image? picture;
  final ValueChanged<bool> onChanged;
  const _HalfTile({required this.half, required this.picture, required this.onChanged});

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    final s = StatusColors.of(context);
    return Container(
      decoration: BoxDecoration(
        color: s.card,
        borderRadius: BorderRadius.circular(AppRadius.chip),
        border: Border.all(color: half.unsure ? scheme.error : scheme.outlineVariant, width: half.unsure ? 2 : 1),
      ),
      padding: const EdgeInsets.symmetric(horizontal: AppSpace.md, vertical: AppSpace.sm),
      child: Row(
        children: [
          SizedBox(
            width: 44,
            height: 44,
            child: picture == null ? ColoredBox(color: s.sunken) : RawImage(image: picture, fit: BoxFit.contain),
          ),
          const SizedBox(width: AppSpace.md),
          Expanded(child: Text('অর্ধেক নম্বর', style: t.bodyLarge)),
          SegmentedButton<bool>(
            segments: const [
              ButtonSegment(value: false, label: Text('না')),
              ButtonSegment(value: true, label: Text('হ্যাঁ')),
            ],
            emptySelectionAllowed: true,
            selected: half.filled == null ? {} : {half.filled!},
            onSelectionChanged: (v) {
              if (v.isNotEmpty) onChanged(v.first);
            },
          ),
        ],
      ),
    );
  }
}
