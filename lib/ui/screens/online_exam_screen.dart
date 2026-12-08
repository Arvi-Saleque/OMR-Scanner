import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';

import '../../core/sheet_config.dart';
import '../../models/online_exam.dart';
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

  @override
  Widget build(BuildContext context) {
    final state = OnlineState.instance;
    final canScan = exam.open && exam.sets.isNotEmpty;
    return Scaffold(
      appBar: AppBar(title: Text(exam.title)),
      floatingActionButton: canScan
          ? FloatingActionButton.extended(
              onPressed: () => Navigator.push(
                  context, MaterialPageRoute(builder: (_) => ScanScreen(onPhoto: _onPhoto))),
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
