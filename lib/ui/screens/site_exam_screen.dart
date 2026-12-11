import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';

import '../../core/sheet_config.dart';
import '../../models/exam.dart';
import '../../models/site_exam.dart';
import '../../services/scan_service.dart';
import '../../services/site_state.dart';
import 'review_screen.dart';
import 'scan_screen.dart';

/// One exam from the Shifat's Tale website: scan its OMR sheets and see what
/// the website did with each one. Full results are on the website.
class SiteExamScreen extends StatelessWidget {
  final String examId;
  const SiteExamScreen({super.key, required this.examId});

  SiteExam? get _exam {
    for (final e in SiteState.instance.exams) {
      if (e.id == examId) return e;
    }
    return null;
  }

  static String _fmt(double s) {
    final sign = s < 0 ? '-' : '';
    final a = s.abs();
    return sign + (a == a.roundToDouble() ? toBanglaNumber(a.round()) : a.toStringAsFixed(2));
  }

  static String? _scoreText(SiteExam exam, int? setIndex, List<int?> answers) {
    final g = exam.grade(setIndex, answers);
    if (g == null) return null;
    return 'নম্বর: ${_fmt(g.score)} / ${_fmt(g.maxScore)}   '
        '(সঠিক ${toBanglaNumber(g.correct)}, ভুল ${toBanglaNumber(g.wrong)})';
  }

  Future<bool?> _onPhoto(BuildContext context, SiteExam exam, Exam scanExam, Uint8List jpeg) async {
    final reading = await scanPhoto(jpeg, scanExam.config);
    if (!context.mounted) return null;
    return Navigator.push<bool>(
      context,
      MaterialPageRoute(
        builder: (_) => ReviewScreen(
          exam: scanExam,
          reading: reading,
          scoreText: (set, answers) => _scoreText(exam, set, answers),
          onSave: (r) {
            final state = SiteState.instance;
            final earlier = state.scansOf(exam).any((s) => s.roll == r.roll);
            state.submit(SiteScan(
              clientScanId: SiteState.newScanId(),
              examId: exam.id,
              roll: r.roll,
              setIndex: exam.setCount > 1 ? r.setIndex : null,
              answers: r.answers,
              reviewedCount: r.reviewedCount,
              scannedAt: r.scannedAt,
            ));
            return earlier ? 'রোল ${r.roll} আগেও স্ক্যান হয়েছিল, নতুনটা ওয়েবসাইটে যাবে' : null;
          },
        ),
      ),
    );
  }

  void _openCamera(BuildContext context, SiteExam exam) {
    final scanExam = exam.toScanExam();
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => ScanScreen(onPhoto: (ctx, jpeg) => _onPhoto(ctx, exam, scanExam, jpeg)),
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
            body: const Padding(
              padding: EdgeInsets.all(32),
              child: Text('এই পরীক্ষাটা ওয়েবসাইটে আর OMR-এর জন্য নেই।', textAlign: TextAlign.center),
            ),
          );
        }
        final canScan = exam.scanningOpen && exam.readable;
        final scans = state.scansOf(exam);
        final refused = scans.where((s) => s.state == SiteScanState.refused).length;
        return Scaffold(
          appBar: AppBar(title: Text(exam.name)),
          floatingActionButton: canScan
              ? FloatingActionButton.extended(
                  onPressed: () => _openCamera(context, exam),
                  icon: const Icon(Icons.document_scanner_outlined),
                  label: const Text('খাতা স্ক্যান'),
                )
              : null,
          body: ListView(
            padding: const EdgeInsets.only(bottom: 96),
            children: [
              ListTile(
                title: Text([
                  if (exam.batchName.isNotEmpty) 'ব্যাচ: ${exam.batchName}',
                  if (exam.subject.isNotEmpty) 'বিষয়: ${exam.subject}',
                  'প্রশ্ন: ${toBanglaNumber(exam.questionCount)}',
                ].join('   ')),
                subtitle: Text([
                  'শিট কোড: ${exam.sheetCode}',
                  'রোল: ${toBanglaNumber(exam.rollDigits)} অঙ্ক',
                  if (exam.setCount > 1) 'সেট: ${banglaOptions.take(exam.setCount).join(', ')}',
                  'প্রতি প্রশ্নে ${_fmt(exam.marksPerQuestion)}'
                      '${exam.negativeMarks > 0 ? ', ভুলে -${_fmt(exam.negativeMarks)}' : ''}',
                ].join(' • ')),
              ),
              if (!exam.readable)
                const _Note('এই শিট এই অ্যাপের সংস্করণে পড়া যায় না। অ্যাপের নতুন APK নিন।')
              else if (!exam.scanningOpen)
                const _Note('ওয়েবসাইটে এই পরীক্ষার স্ক্যান বন্ধ। "OMR sheet" পাতায় চালু করে এখানে হালনাগাদ করুন।'),
              if (refused > 0)
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  child: OutlinedButton.icon(
                    onPressed: state.retryRefused,
                    icon: const Icon(Icons.cloud_upload_outlined),
                    label: Text('${toBanglaNumber(refused)}টা ওয়েবসাইট নেয়নি, আবার পাঠান'),
                  ),
                ),
              const Divider(height: 24),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: Text('এই ফোনে স্ক্যান (${toBanglaNumber(scans.length)})',
                    style: Theme.of(context).textTheme.titleMedium),
              ),
              if (scans.isEmpty)
                const _Note('এখনো কোনো খাতা স্ক্যান হয়নি। রোল মিললে নম্বর সাথে সাথে ওয়েবসাইটের রেজাল্টে যাবে, '
                    'না মিললে ওয়েবসাইটের OMR Scanner পাতায় ছাত্র বেছে দিতে হবে।'),
              for (final s in scans) _ScanTile(exam, s),
            ],
          ),
        );
      },
    );
  }
}

class _ScanTile extends StatelessWidget {
  final SiteExam exam;
  final SiteScan scan;
  const _ScanTile(this.exam, this.scan);

  @override
  Widget build(BuildContext context) {
    final g = exam.grade(scan.setIndex, scan.answers);
    final score = scan.score ?? g?.score;
    final max = scan.maxScore ?? g?.maxScore;
    final (IconData icon, Color color) = switch (scan.state) {
      SiteScanState.pending => (Icons.cloud_upload_outlined, Colors.orange),
      SiteScanState.refused => (Icons.error_outline, Colors.red),
      SiteScanState.sent => scan.status == 'APPLIED'
          ? (Icons.cloud_done_outlined, Colors.green)
          : (Icons.help_outline, Colors.deepOrange),
    };
    return ListTile(
      leading: Icon(icon, color: color),
      title: Text([
        'রোল ${scan.roll}',
        if (exam.setCount > 1 && scan.setIndex != null && scan.setIndex! < banglaOptions.length)
          'সেট ${banglaOptions[scan.setIndex!]}',
        if (score != null && max != null) '${SiteExamScreen._fmt(score)} / ${SiteExamScreen._fmt(max)}',
      ].join(' • ')),
      subtitle: Text(scan.statusText),
      onLongPress: scan.state == SiteScanState.sent ? null : () => _delete(context),
    );
  }

  Future<void> _delete(BuildContext context) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text('রোল ${scan.roll} এর স্ক্যান মুছবেন?'),
        content: const Text('এটা এখনো ওয়েবসাইটে যায়নি। মুছলে আর যাবে না।'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('না')),
          TextButton(onPressed: () => Navigator.pop(c, true), child: const Text('মুছুন')),
        ],
      ),
    );
    if (ok == true) SiteState.instance.deleteScan(scan);
  }
}

class _Note extends StatelessWidget {
  final String text;
  const _Note(this.text);
  @override
  Widget build(BuildContext context) =>
      Padding(padding: const EdgeInsets.fromLTRB(16, 8, 16, 8), child: Text(text));
}
