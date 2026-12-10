import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';

import '../../core/sheet_config.dart';
import '../../models/online_exam.dart';
import '../../core/paper/paper_scanner.dart' show PaperReading;
import '../../core/scan/omr_scanner.dart' show ScanException;
import '../../services/doc_scanner.dart';
import '../../services/online_state.dart';
import '../../services/scan_service.dart';
import 'paper_review_screen.dart';
import 'scan_screen.dart';

/// One exam from the website: scan its question papers and see what this
/// phone has scanned and uploaded. Full results are on the website.
class OnlineExamScreen extends StatelessWidget {
  final OnlineExam exam;
  const OnlineExamScreen({super.key, required this.exam});

  Future<bool?> _onPhoto(BuildContext context, Uint8List jpeg) async {
    final reading = await scanPaperPhoto(jpeg, exam, await digitModel());
    if (!context.mounted) return null;
    return Navigator.push<bool>(
      context,
      MaterialPageRoute(builder: (_) => PaperReviewScreen(exam: exam, reading: reading)),
    );
  }

  void _openCamera(BuildContext context) =>
      Navigator.push(context, MaterialPageRoute(builder: (_) => ScanScreen(onPhoto: _onPhoto)));

  /// Scans with the document scanner (live, or photos from the gallery),
  /// one paper or many, then shows each paper's result in turn. The next
  /// paper is read while the teacher checks the one before.
  Future<void> _scan(BuildContext context) async {
    final pages = await scanDocuments();
    if (!context.mounted) return;
    if (pages == null) {
      _toast(context, 'Google স্ক্যানার চালু হয়নি, অ্যাপের ক্যামেরা খোলা হলো');
      _openCamera(context);
      return;
    }
    if (pages.isEmpty) return;
    final digits = await digitModel();
    final readings = <Future<PaperReading>>[];
    Future<void> previous = Future.value();
    for (final page in pages) {
      // one after another: one photo in memory at a time
      final reading = previous.then((_) => scanPaperPhoto(page, exam, digits));
      readings.add(reading);
      previous = reading.then((_) {}, onError: (Object _) {});
    }
    final n = pages.length;
    var saved = 0;
    final failed = <int>[];
    for (var i = 0; i < n; i++) {
      if (!context.mounted) return;
      final PaperReading reading;
      try {
        reading = await _waitFor(context, readings[i], n == 1 ? '' : ' (${toBanglaNumber(i + 1)}/${toBanglaNumber(n)})');
      } on ScanException catch (e) {
        failed.add(i + 1);
        if (context.mounted) _toast(context, n == 1 ? e.message : '${toBanglaNumber(i + 1)} নম্বর খাতা: ${e.message}');
        continue;
      } catch (_) {
        failed.add(i + 1);
        if (context.mounted) _toast(context, '${toBanglaNumber(i + 1)} নম্বর খাতা পড়া যায়নি, আবার স্ক্যান করুন।');
        continue;
      }
      if (!context.mounted) return;
      final ok = await Navigator.push<bool>(
        context,
        MaterialPageRoute(builder: (_) => PaperReviewScreen(exam: exam, reading: reading)),
      );
      if (ok == true) saved++;
    }
    if (n > 1 && context.mounted) {
      _toast(
          context,
          '${toBanglaNumber(n)}টা খাতার ${toBanglaNumber(saved)}টা সেভ হলো'
          '${failed.isEmpty ? '' : '; পড়া যায়নি: ${failed.map(toBanglaNumber).join(', ')} নম্বর'}');
    }
  }

  /// Waits for a reading, showing a spinner while it is not ready yet.
  static Future<PaperReading> _waitFor(BuildContext context, Future<PaperReading> reading, String which) async {
    var done = false;
    reading.then((_) => done = true, onError: (Object _) => done = true);
    await Future<void>.delayed(const Duration(milliseconds: 50));
    if (done || !context.mounted) return reading;
    final nav = Navigator.of(context, rootNavigator: true);
    showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (_) => PopScope(
        canPop: false,
        child: AlertDialog(
          content: Row(children: [
            const CircularProgressIndicator(),
            const SizedBox(width: 20),
            Expanded(child: Text('খাতা পড়া হচ্ছে$which...')),
          ]),
        ),
      ),
    );
    try {
      return await reading;
    } finally {
      nav.pop();
    }
  }

  static void _toast(BuildContext context, String m) =>
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(m)));

  @override
  Widget build(BuildContext context) {
    final state = OnlineState.instance;
    final canScan = exam.open && exam.sets.isNotEmpty;
    return Scaffold(
      appBar: AppBar(
        title: Text(exam.title),
        actions: [
          if (canScan)
            PopupMenuButton<String>(
              onSelected: (_) => _openCamera(context),
              itemBuilder: (_) => const [
                PopupMenuItem(value: 'camera', child: Text('অ্যাপের নিজের ক্যামেরায় স্ক্যান')),
              ],
            ),
        ],
      ),
      floatingActionButton: canScan
          ? FloatingActionButton.extended(
              onPressed: () => _scan(context),
              icon: const Icon(Icons.document_scanner_outlined),
              label: const Text('খাতা স্ক্যান'),
            )
          : null,
      body: ListenableBuilder(
        listenable: state,
        builder: (context, _) {
          final results = state.resultsOf(exam);
          final failed = results.where((r) => r.state == UploadState.failed).length;
          return ListView(
            padding: const EdgeInsets.only(bottom: 96),
            children: [
              ListTile(
                title: Text([
                  if (exam.subject.isNotEmpty) 'বিষয়: ${exam.subject}',
                  if (exam.className.isNotEmpty) 'শ্রেণি: ${exam.className}',
                  'প্রশ্ন: ${toBanglaNumber(exam.questionCount)}',
                ].join('   ')),
                subtitle: Text('পরীক্ষা কোড: ${exam.code} • সেট: ${exam.sets.map((s) => s.label).join(', ')}'),
              ),
              if (!exam.open)
                const _Note('ওয়েবসাইটে এই পরীক্ষার স্ক্যান বন্ধ করা আছে। আবার চালু করলে এখানে হালনাগাদ করুন।'),
              if (failed > 0)
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  child: OutlinedButton.icon(
                    onPressed: state.retryFailed,
                    icon: const Icon(Icons.cloud_upload_outlined),
                    label: Text('${toBanglaNumber(failed)}টা আপলোড হয়নি, আবার চেষ্টা করুন'),
                  ),
                ),
              const Divider(height: 24),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: Text('এই ফোনে স্ক্যান (${toBanglaNumber(results.length)})',
                    style: Theme.of(context).textTheme.titleMedium),
              ),
              if (results.isEmpty)
                const _Note('এখনো কোনো খাতা স্ক্যান হয়নি। নিচের বোতাম চেপে শুরু করুন। পুরো রেজাল্ট ওয়েবসাইটে দেখা যাবে।'),
              for (final r in results) _ResultTile(exam, r),
            ],
          );
        },
      ),
    );
  }
}

class _ResultTile extends StatelessWidget {
  final OnlineExam exam;
  final PaperResult r;
  const _ResultTile(this.exam, this.r);

  @override
  Widget build(BuildContext context) {
    final set = exam.set(r.setIndex);
    final s = set == null ? null : scorePaper(r.answers, set.key);
    final (icon, color, text) = switch (r.state) {
      UploadState.uploaded => (Icons.cloud_done_outlined, Colors.green, 'আপলোড হয়েছে'),
      UploadState.pending => (Icons.cloud_upload_outlined, Colors.orange, 'আপলোড বাকি'),
      UploadState.failed => (Icons.error_outline, Colors.red, r.error ?? 'আপলোড হয়নি'),
    };
    return ListTile(
      title: Text('রোল ${r.roll} • সেট ${set?.label ?? r.setIndex + 1}'),
      subtitle: Text(text, style: TextStyle(color: color)),
      leading: Icon(icon, color: color),
      trailing: s == null
          ? null
          : Text('${toBanglaNumber(s.correct)}/${toBanglaNumber(s.total)}',
              style: Theme.of(context).textTheme.titleMedium),
      onLongPress: r.state == UploadState.uploaded
          ? null
          : () async {
              final ok = await showDialog<bool>(
                context: context,
                builder: (c) => AlertDialog(
                  title: Text('রোল ${r.roll} মুছবেন?'),
                  content: const Text('এই খাতা এখনো আপলোড হয়নি। মুছলে আবার স্ক্যান করতে হবে।'),
                  actions: [
                    TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('না')),
                    TextButton(onPressed: () => Navigator.pop(c, true), child: const Text('মুছুন')),
                  ],
                ),
              );
              if (ok == true) OnlineState.instance.deleteResult(r);
            },
    );
  }
}

class _Note extends StatelessWidget {
  final String text;
  const _Note(this.text);
  @override
  Widget build(BuildContext context) =>
      Padding(padding: const EdgeInsets.fromLTRB(16, 8, 16, 8), child: Text(text));
}
