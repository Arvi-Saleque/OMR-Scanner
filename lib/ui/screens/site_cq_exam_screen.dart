import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';

import '../../core/paper/digit_reader.dart';
import '../../core/paper/paper_scanner.dart' show normalizeRoll;
import '../../core/scan/omr_scanner.dart' show ScanException;
import '../../core/sheet_config.dart' show toBanglaNumber;
import '../../core/sticker/sticker_layout.dart';
import '../../core/sticker/sticker_values.dart' show formatStickerMarks;
import '../../models/site_cq_exam.dart';
import '../../models/site_exam.dart' show SiteScanState;
import '../../services/scan_service.dart';
import '../../services/site_state.dart';
import '../../services/sticker_printer.dart';
import '../theme/app_tokens.dart';
import '../theme/status_colors.dart';
import '../widgets/kit.dart';
import 'cq_review_screen.dart';
import 'scan_screen.dart';
import 'sticker_review_screen.dart';

/// One CQ exam from the Shifat's Tale website: scan its answer scripts (the
/// website's bubble strip, or a handwritten roll/marks sticker) and see what
/// the website did with each one.
class SiteCqExamScreen extends StatelessWidget {
  final String examId;
  const SiteCqExamScreen({super.key, required this.examId});

  SiteCqExam? get _exam {
    for (final e in SiteState.instance.cqExams) {
      if (e.id == examId) return e;
    }
    return null;
  }

  static Set<String> _taken(SiteCqExam exam) =>
      {for (final s in SiteState.instance.cqScansOf(exam)) normalizeRoll(s.roll)};

  Future<bool?> _onPhoto(BuildContext context, SiteCqExam exam, DigitModel digits, Uint8List jpeg) async {
    final photo = await scanCqPhoto(jpeg, exam.layout, digits);
    if (!context.mounted) return null;
    final state = SiteState.instance;
    final strip = photo.strip;
    if (strip != null) {
      if (strip.code.examCode != exam.stripCode || strip.code.setIndex != 0) {
        throw const ScanException('এই স্ট্রিপটা অন্য পরীক্ষার। ঠিক পরীক্ষা খুলে স্ক্যান করুন।');
      }
      return Navigator.push<bool>(
        context,
        MaterialPageRoute(
          builder: (_) => CqReviewScreen(
            exam: exam,
            reading: strip,
            takenRolls: _taken(exam),
            onSave: (r, edited) {
              state.submitCq(SiteCqScan(
                clientScanId: SiteState.newScanId(),
                examId: exam.id,
                stripCode: exam.stripCode,
                roll: r.roll!,
                marks: r.marks!,
                reviewedCount: edited,
                scannedAt: DateTime.now(),
                source: CqSource.strip,
              ));
              return 'রোল ${r.roll}: ${formatMarks(r.marks!)} নম্বর ওয়েবসাইটে যাচ্ছে';
            },
          ),
        ),
      );
    }
    final sticker = photo.sticker!;
    final code = sticker.code;
    final ours = sticker.plain || isStickerOfExam(code, exam.stripCode);
    if (!ours) {
      throw const ScanException('এই স্টিকারটা অন্য পরীক্ষার। ঠিক পরীক্ষা খুলে স্ক্যান করুন।');
    }
    return Navigator.push<bool>(
      context,
      MaterialPageRoute(
        builder: (_) => StickerReviewScreen(
          reading: sticker,
          fullMarks: exam.cqFullMarks > 0 ? exam.cqFullMarks : null,
          takenRolls: _taken(exam),
          maxRollDigits: exam.rollDigits,
          replaceLabel: 'তবুও পাঠান, নতুনটা ধরা হবে',
          onSave: (r, edited, _) async {
            state.submitCq(SiteCqScan(
              clientScanId: SiteState.newScanId(),
              examId: exam.id,
              stripCode: sticker.plain ? null : exam.stripCode,
              roll: r.roll!,
              marks: r.marks!.toDouble(),
              reviewedCount: edited,
              scannedAt: DateTime.now(),
              source: CqSource.sticker,
            ));
            return 'রোল ${r.roll}: ${formatStickerMarks(r.marks!)} নম্বর ওয়েবসাইটে যাচ্ছে';
          },
        ),
      ),
    );
  }

  Future<void> _scan(BuildContext context, SiteCqExam exam) async {
    final digits = await digitModel();
    if (!context.mounted) return;
    await Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => ScanScreen(
          title: exam.name,
          hint: 'CQ স্ট্রিপ বা নম্বরের স্টিকার ফ্রেমের প্রায় পুরো চওড়া জুড়ে রাখুন, চার কোণার কালো চিহ্ন যেন দেখা যায়',
          onPhoto: (ctx, jpeg) => _onPhoto(ctx, exam, digits, jpeg),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final state = SiteState.instance;
    return ListenableBuilder(
      listenable: state,
      builder: (context, _) {
        final exam = _exam;
        if (exam == null) {
          return Scaffold(
            appBar: AppBar(),
            body: const EmptyState(
              icon: Icons.cloud_off_outlined,
              title: 'এই পরীক্ষাটা ওয়েবসাইটে আর CQ স্ক্যানের জন্য নেই',
            ),
          );
        }
        final t = Theme.of(context).textTheme;
        final s = StatusColors.of(context);
        final canScan = exam.scanningOpen && exam.readable;
        final scans = state.cqScansOf(exam);
        final refused = scans.where((x) => x.state == SiteScanState.refused).length;
        return Scaffold(
          appBar: AppBar(
            title: Text(exam.name),
            actions: [
              PopupMenuButton<String>(
                onSelected: (v) => switch (v) {
                  'print' => printStickers(title: exam.name, examCode: exam.stripCode, rollDigits: exam.rollDigits),
                  _ => shareSingleSticker(title: exam.name, examCode: exam.stripCode, rollDigits: exam.rollDigits),
                },
                itemBuilder: (_) => const [
                  PopupMenuItem(value: 'print', child: Text('এই পরীক্ষার স্টিকার প্রিন্ট (A4-এ ১৪টা)')),
                  PopupMenuItem(value: 'single', child: Text('একটা স্টিকারের PDF পাঠান')),
                ],
              ),
            ],
          ),
          bottomNavigationBar: canScan
              ? StickyActionBar(children: [
                  FilledButton.icon(
                    onPressed: () => _scan(context, exam),
                    icon: const Icon(Icons.document_scanner_outlined),
                    label: const Text('খাতা স্ক্যান'),
                  ),
                ])
              : null,
          body: ListView(
            padding: const EdgeInsets.all(AppSpace.lg),
            children: [
              KitCard(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      [
                        if (exam.batchName.isNotEmpty) exam.batchName,
                        if (exam.subject != null && exam.subject!.isNotEmpty) exam.subject!,
                      ].join(' • '),
                      style: t.bodyMedium,
                    ),
                    const SizedBox(height: AppSpace.xs),
                    Text(
                      'CQ পূর্ণমান ${formatMarks(exam.cqFullMarks)} • রোল ${exam.rollDigits} অঙ্ক • স্ট্রিপ কোড ${exam.stripCode}',
                      style: t.bodySmall,
                    ),
                  ],
                ),
              ),
              if (!exam.readable) ...[
                const SizedBox(height: AppSpace.md),
                KitCard(
                  color: s.warningContainer,
                  child: Text('এই স্ট্রিপ এই অ্যাপের সংস্করণে পড়া যায় না। অ্যাপের নতুন APK নিন।',
                      style: t.bodyMedium?.copyWith(color: s.onWarningContainer)),
                ),
              ] else if (!exam.scanningOpen) ...[
                const SizedBox(height: AppSpace.md),
                KitCard(
                  color: s.warningContainer,
                  child: Text('ওয়েবসাইটে এই পরীক্ষার CQ স্ক্যান বন্ধ। পরীক্ষার OMR পাতায় চালু করে এখানে টেনে হালনাগাদ করুন।',
                      style: t.bodyMedium?.copyWith(color: s.onWarningContainer)),
                ),
              ],
              if (refused > 0) ...[
                const SizedBox(height: AppSpace.md),
                OutlinedButton.icon(
                  onPressed: state.retryRefused,
                  icon: const Icon(Icons.cloud_upload_outlined),
                  label: Text('${toBanglaNumber(refused)}টা ওয়েবসাইট নেয়নি, আবার পাঠান'),
                ),
              ],
              const SizedBox(height: AppSpace.xl),
              Text('এই ফোনে স্ক্যান (${scans.length})', style: t.titleMedium),
              const SizedBox(height: AppSpace.sm),
              if (scans.isEmpty)
                Text(
                  'ওয়েবসাইটের CQ স্ট্রিপ বা এই পরীক্ষার নম্বরের স্টিকার, দুটোই স্ক্যান করা যায়। রোল মিললে নম্বর '
                  'সাথে সাথে রেজাল্টে যাবে, না মিললে ওয়েবসাইটে ছাত্র বেছে দিতে হবে।',
                  style: t.bodyMedium,
                ),
              for (final x in scans) _ScanTile(scan: x),
            ],
          ),
        );
      },
    );
  }
}

class _ScanTile extends StatelessWidget {
  final SiteCqScan scan;
  const _ScanTile({required this.scan});

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final (String label, ChipTone tone) = switch (scan.state) {
      SiteScanState.pending => ('পাঠানো বাকি', ChipTone.warning),
      SiteScanState.refused => ('নেয়নি', ChipTone.urgent),
      SiteScanState.sent => scan.status == 'APPLIED' ? ('রেজাল্টে', ChipTone.success) : ('দেখে নিন', ChipTone.urgent),
    };
    return Padding(
      padding: const EdgeInsets.only(bottom: AppSpace.sm),
      child: KitCard(
        padding: const EdgeInsets.symmetric(horizontal: AppSpace.lg, vertical: AppSpace.md),
        onTap: scan.state == SiteScanState.sent ? null : () => _delete(context),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('রোল ${scan.roll} • ${formatMarks(scan.marks)} নম্বর', style: t.titleSmall),
                  const SizedBox(height: 2),
                  Text(
                    [
                      scan.source == CqSource.sticker ? 'স্টিকার' : 'স্ট্রিপ',
                      if (scan.state != SiteScanState.pending) scan.statusText,
                    ].join(' • '),
                    style: t.bodySmall,
                  ),
                ],
              ),
            ),
            const SizedBox(width: AppSpace.sm),
            StatusChip(label, tone: tone),
          ],
        ),
      ),
    );
  }

  Future<void> _delete(BuildContext context) async {
    final ok = await confirmAction(context,
        title: 'রোল ${scan.roll} এর স্ক্যান মুছবেন?',
        body: 'এটা এখনো ওয়েবসাইটে যায়নি। মুছলে আর যাবে না।',
        confirm: 'মুছে ফেলুন',
        danger: true);
    if (ok) SiteState.instance.deleteCqScan(scan);
  }
}
