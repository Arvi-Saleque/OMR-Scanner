import 'dart:io';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

import '../../core/hand_export.dart';
import '../../core/paper/paper_scanner.dart' show normalizeRoll;
import '../../core/sheet_config.dart' show toBanglaNumber;
import '../../core/sticker/sticker_values.dart' show formatStickerMarks;
import '../../models/hand_exam.dart';
import '../../services/hand_state.dart';
import '../../services/scan_service.dart';
import '../../services/sticker_printer.dart';
import '../theme/app_tokens.dart';
import '../theme/status_colors.dart';
import '../widgets/kit.dart';
import 'scan_screen.dart';
import 'sticker_review_screen.dart';

/// One handwritten-marks exam: the stickers scanned so far, scanning more,
/// the Excel file and printing stickers.
class HandExamScreen extends StatelessWidget {
  final HandExam exam;
  const HandExamScreen({super.key, required this.exam});

  Future<void> _scan(BuildContext context) async {
    final model = await digitModel();
    if (!context.mounted) return;
    await Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => ScanScreen(
          title: exam.title,
          hint: 'স্টিকারটা ফ্রেমের প্রায় পুরো চওড়া জুড়ে রাখুন, চার কোণার কালো চিহ্ন যেন দেখা যায়',
          onPhoto: (ctx, jpeg) async {
            final reading = await scanStickerPhoto(jpeg, model);
            if (!ctx.mounted) return false;
            return Navigator.push<bool>(
                ctx, MaterialPageRoute(builder: (_) => StickerReviewScreen.forHand(exam, reading)));
          },
        ),
      ),
    );
  }

  Future<void> _excel(BuildContext context) async {
    if (exam.records.isEmpty) {
      showSnack(context, 'এখনো কোনো খাতা স্ক্যান হয়নি।');
      return;
    }
    final dir = await getTemporaryDirectory();
    final f = File('${dir.path}/${handFileName(exam)}.xlsx');
    await f.writeAsBytes(buildHandXlsx(exam), flush: true);
    await SharePlus.instance.share(ShareParams(files: [XFile(f.path)], subject: '${exam.title} নম্বর'));
  }

  Future<void> _menu(BuildContext context, String v) async {
    switch (v) {
      case 'print':
        await printStickers(title: exam.title);
      case 'single':
        await shareSingleSticker(title: exam.title);
      case 'delete':
        final ok = await confirmAction(context,
            title: 'পরীক্ষাটা মুছবেন?',
            body: '${toBanglaNumber(exam.records.length)}টা খাতার নম্বর এই ফোন থেকে মুছে যাবে। '
                'দরকার হলে আগে Excel ফাইলটা রেখে দিন।',
            confirm: 'মুছে ফেলুন',
            danger: true);
        if (ok && context.mounted) {
          HandState.instance.deleteExam(exam);
          Navigator.pop(context);
        }
    }
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: HandState.instance,
      builder: (context, _) {
        final records = [...exam.records]..sort((a, b) => compareRolls(a.roll, b.roll));
        final counts = <String, int>{};
        for (final r in records) {
          counts[r.roll] = (counts[r.roll] ?? 0) + 1;
        }
        return Scaffold(
          appBar: AppBar(
            title: Text(exam.title),
            actions: [
              PopupMenuButton<String>(
                onSelected: (v) => _menu(context, v),
                itemBuilder: (_) => const [
                  PopupMenuItem(value: 'print', child: Text('স্টিকার প্রিন্ট (A4-এ ১৪টা)')),
                  PopupMenuItem(value: 'single', child: Text('একটা স্টিকারের PDF পাঠান')),
                  PopupMenuItem(value: 'delete', child: Text('পরীক্ষা মুছুন')),
                ],
              ),
            ],
          ),
          bottomNavigationBar: StickyActionBar(children: [
            OutlinedButton.icon(
              onPressed: () => _excel(context),
              icon: const Icon(Icons.table_view_outlined),
              label: const Text('Excel'),
            ),
            FilledButton.icon(
              onPressed: () => _scan(context),
              icon: const Icon(Icons.document_scanner_outlined),
              label: const Text('স্ক্যান করুন'),
            ),
          ]),
          body: records.isEmpty
              ? EmptyState(
                  icon: Icons.sticky_note_2_outlined,
                  title: 'এখনো কোনো খাতা স্ক্যান হয়নি',
                  body: '১. উপরের মেনু থেকে স্টিকার প্রিন্ট করে খাতায় লাগান।\n'
                      '২. ছাত্র ইংরেজি অঙ্কে রোল লিখবে, এক ঘরে একটা অঙ্ক।\n'
                      '৩. খাতা দেখে নিচের ঘরে নম্বর লিখুন, তারপর স্ক্যান করুন।',
                  action: OutlinedButton.icon(
                    onPressed: () => printStickers(title: exam.title),
                    icon: const Icon(Icons.print_outlined),
                    label: const Text('স্টিকার প্রিন্ট করুন'),
                  ),
                )
              : ListView(
                  padding: const EdgeInsets.all(AppSpace.lg),
                  children: [
                    _Totals(exam: exam, duplicates: counts.values.where((c) => c > 1).length),
                    const SizedBox(height: AppSpace.lg),
                    for (final r in records) ...[
                      _RecordTile(
                        record: r,
                        duplicate: (counts[r.roll] ?? 0) > 1,
                        over: exam.fullMarks != null && r.marks > exam.fullMarks!,
                        onTap: () => showModalBottomSheet<void>(
                          context: context,
                          isScrollControlled: true,
                          builder: (_) => _EditRecordSheet(exam: exam, record: r),
                        ),
                      ),
                      const SizedBox(height: AppSpace.sm),
                    ],
                  ],
                ),
        );
      },
    );
  }
}

class _Totals extends StatelessWidget {
  final HandExam exam;
  final int duplicates;
  const _Totals({required this.exam, required this.duplicates});

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final n = exam.records.length;
    final avg = n == 0 ? 0 : exam.records.fold<num>(0, (s, r) => s + r.marks) / n;
    Widget figure(String label, String value) => Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(label, style: t.bodySmall),
            Text(value, style: t.headlineSmall),
          ]),
        );
    return KitCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(children: [
            figure('খাতা', '$n'),
            figure('গড় নম্বর', avg.toStringAsFixed(1)),
            if (exam.fullMarks != null) figure('পূর্ণমান', '${exam.fullMarks}'),
          ]),
          if (duplicates > 0) ...[
            const SizedBox(height: AppSpace.md),
            StatusChip('${toBanglaNumber(duplicates)}টা রোল একাধিকবার আছে', tone: ChipTone.warning, icon: Icons.warning_amber),
          ],
        ],
      ),
    );
  }
}

class _RecordTile extends StatelessWidget {
  final HandRecord record;
  final bool duplicate, over;
  final VoidCallback onTap;
  const _RecordTile({required this.record, required this.duplicate, required this.over, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    return KitCard(
      onTap: onTap,
      padding: const EdgeInsets.symmetric(horizontal: AppSpace.lg, vertical: AppSpace.md),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('রোল ${record.roll}', style: t.titleMedium),
                if (duplicate || over || record.editedCells > 0) ...[
                  const SizedBox(height: AppSpace.xs),
                  Wrap(spacing: AppSpace.xs, runSpacing: AppSpace.xs, children: [
                    if (duplicate) const StatusChip('একই রোল আবার', tone: ChipTone.warning),
                    if (over) const StatusChip('পূর্ণমানের বেশি', tone: ChipTone.urgent),
                    if (record.editedCells > 0) const StatusChip('হাতে ঠিক করা', tone: ChipTone.info),
                  ]),
                ],
              ],
            ),
          ),
          Text(formatStickerMarks(record.marks), style: t.headlineSmall),
        ],
      ),
    );
  }
}

/// Fix a saved record by hand, or delete it. Shows the kept sticker picture.
class _EditRecordSheet extends StatefulWidget {
  final HandExam exam;
  final HandRecord record;
  const _EditRecordSheet({required this.exam, required this.record});
  @override
  State<_EditRecordSheet> createState() => _EditRecordSheetState();
}

class _EditRecordSheetState extends State<_EditRecordSheet> {
  late final _roll = TextEditingController(text: widget.record.roll);
  late final _marks = TextEditingController(text: formatStickerMarks(widget.record.marks));
  final _form = GlobalKey<FormState>();

  @override
  void dispose() {
    _roll.dispose();
    _marks.dispose();
    super.dispose();
  }

  void _save() {
    if (!_form.currentState!.validate()) return;
    HandState.instance.updateRecord(widget.record, roll: normalizeRoll(_roll.text.trim()), marks: num.parse(_marks.text.trim()));
    Navigator.pop(context);
  }

  Future<void> _delete() async {
    final ok = await confirmAction(context,
        title: 'রোল ${widget.record.roll} মুছবেন?',
        body: 'এই খাতার নম্বর তালিকা থেকে সরে যাবে।',
        confirm: 'মুছে ফেলুন',
        danger: true);
    if (!ok || !mounted) return;
    HandState.instance.deleteRecord(widget.exam, widget.record);
    Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    final s = StatusColors.of(context);
    final path = widget.record.imagePath;
    final full = widget.exam.fullMarks;
    return Padding(
      padding: EdgeInsets.fromLTRB(
          AppSpace.lg, 0, AppSpace.lg, AppSpace.lg + MediaQuery.viewInsetsOf(context).bottom),
      child: Form(
        key: _form,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('খাতার নম্বর ঠিক করুন', style: t.titleLarge),
            const SizedBox(height: AppSpace.md),
            if (path != null)
              FutureBuilder<Uint8List>(
                future: File(path).readAsBytes(),
                builder: (_, snap) => ClipRRect(
                  borderRadius: BorderRadius.circular(AppRadius.md),
                  child: AspectRatio(
                    aspectRatio: 99 / 38,
                    child: snap.hasData
                        ? Image.memory(snap.data!, fit: BoxFit.contain)
                        : ColoredBox(color: s.sunken),
                  ),
                ),
              ),
            const SizedBox(height: AppSpace.lg),
            Row(children: [
              Expanded(
                child: TextFormField(
                  controller: _roll,
                  keyboardType: TextInputType.number,
                  inputFormatters: [FilteringTextInputFormatter.digitsOnly, LengthLimitingTextInputFormatter(6)],
                  decoration: const InputDecoration(labelText: 'রোল'),
                  validator: (v) => (v ?? '').trim().isEmpty ? 'রোল দিন' : null,
                ),
              ),
              const SizedBox(width: AppSpace.md),
              Expanded(
                child: TextFormField(
                  controller: _marks,
                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                  inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[0-9.]')), LengthLimitingTextInputFormatter(5)],
                  decoration: InputDecoration(labelText: 'নম্বর', helperText: full == null ? null : 'পূর্ণমান $full'),
                  validator: (v) {
                    final m = num.tryParse((v ?? '').trim());
                    if (m == null || m < 0 || (m * 2) != (m * 2).roundToDouble()) {
                      return 'নম্বর দিন (যেমন 12 বা 12.5)';
                    }
                    if (full != null && m > full) return 'পূর্ণমানের বেশি';
                    return null;
                  },
                ),
              ),
            ]),
            const SizedBox(height: AppSpace.xl),
            Row(children: [
              Expanded(
                child: OutlinedButton.icon(
                  style: OutlinedButton.styleFrom(foregroundColor: scheme.error),
                  onPressed: _delete,
                  icon: const Icon(Icons.delete_outline),
                  label: const Text('মুছুন'),
                ),
              ),
              const SizedBox(width: AppSpace.md),
              Expanded(child: FilledButton(onPressed: _save, child: const Text('রাখুন'))),
            ]),
          ],
        ),
      ),
    );
  }
}

