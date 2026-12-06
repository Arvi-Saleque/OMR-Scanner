import 'package:material_ui/material_ui.dart';

import '../../core/grading.dart';
import '../../core/sheet_config.dart';
import '../../models/exam.dart';
import '../../services/app_state.dart';
import '../../services/export_service.dart';
import '../../services/sheet_printer.dart';
import 'answer_key_screen.dart';
import 'scan_screen.dart';

class ExamScreen extends StatelessWidget {
  final Exam exam;
  const ExamScreen({super.key, required this.exam});

  @override
  Widget build(BuildContext context) {
    final c = exam.config;
    return Scaffold(
      appBar: AppBar(
        title: Text(c.examTitle),
        actions: [
          PopupMenuButton<String>(
            onSelected: (v) => _menu(context, v),
            itemBuilder: (_) => const [
              PopupMenuItem(value: 'xlsx', child: Text('ফলাফল Excel এ')),
              PopupMenuItem(value: 'pdf', child: Text('ফলাফল PDF এ')),
              PopupMenuItem(value: 'delete', child: Text('পরীক্ষা মুছে ফেলুন')),
            ],
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => Navigator.push(
            context, MaterialPageRoute(builder: (_) => ScanScreen(exam: exam))),
        icon: const Icon(Icons.document_scanner_outlined),
        label: const Text('খাতা স্ক্যান'),
      ),
      body: ListenableBuilder(
        listenable: AppState.instance,
        builder: (context, _) => ListView(
          padding: const EdgeInsets.only(bottom: 96),
          children: [
            ListTile(
              title: Text([
                if (c.subject.isNotEmpty) 'বিষয়: ${c.subject}',
                if (c.className.isNotEmpty) 'শ্রেণি: ${c.className}',
                'প্রশ্ন: ${toBanglaNumber(c.questionCount)}',
              ].join('   ')),
              subtitle: Text('পরীক্ষা কোড: ${c.examId}'),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: Row(children: [
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: () => printSheet(c),
                    icon: const Icon(Icons.print_outlined),
                    label: const Text('উত্তরপত্র প্রিন্ট'),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: () => Navigator.push(context,
                        MaterialPageRoute(builder: (_) => AnswerKeyScreen(exam: exam))),
                    icon: Icon(exam.hasAllKeys ? Icons.check_circle : Icons.key_outlined),
                    label: Text(exam.hasAllKeys ? 'উত্তর সেট হয়েছে' : 'সঠিক উত্তর দিন'),
                  ),
                ),
              ]),
            ),
            const Divider(height: 32),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: Text('ফলাফল (${toBanglaNumber(exam.results.length)})',
                  style: Theme.of(context).textTheme.titleMedium),
            ),
            if (exam.results.isEmpty)
              const Padding(
                padding: EdgeInsets.all(24),
                child: Text('এখনো কোনো খাতা স্ক্যান হয়নি।'),
              ),
            if (exam.results.isNotEmpty)
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
                child: Row(children: [
                  Expanded(
                    child: FilledButton.tonalIcon(
                      onPressed: () => _menu(context, 'xlsx'),
                      icon: const Icon(Icons.table_chart_outlined),
                      label: const Text('Excel'),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: FilledButton.tonalIcon(
                      onPressed: () => _menu(context, 'pdf'),
                      icon: const Icon(Icons.picture_as_pdf_outlined),
                      label: const Text('PDF'),
                    ),
                  ),
                ]),
              ),
            for (final r in exam.sortedResults) _ResultTile(exam: exam, record: r),
          ],
        ),
      ),
    );
  }
}

extension on ExamScreen {
  Future<void> _menu(BuildContext context, String v) async {
    final messenger = ScaffoldMessenger.of(context);
    if (v == 'delete') {
      final ok = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('পরীক্ষা মুছে ফেলবেন?'),
          content: Text('এই পরীক্ষার ${toBanglaNumber(exam.results.length)}টি ফলাফলও মুছে যাবে।'),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('না')),
            TextButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('মুছুন')),
          ],
        ),
      );
      if (ok == true && context.mounted) {
        AppState.instance.deleteExam(exam);
        Navigator.pop(context);
      }
      return;
    }
    if (exam.results.isEmpty) {
      messenger.showSnackBar(const SnackBar(content: Text('এখনো কোনো ফলাফল নেই')));
      return;
    }
    try {
      await shareResults(exam, pdf: v == 'pdf');
    } catch (e) {
      messenger.showSnackBar(SnackBar(content: Text('ফাইল বানানো যায়নি: $e')));
    }
  }
}

class _ResultTile extends StatelessWidget {
  final Exam exam;
  final ScanRecord record;
  const _ResultTile({required this.exam, required this.record});

  @override
  Widget build(BuildContext context) {
    final g = exam.gradeOf(record);
    final set = record.setIndex == null ? '' : '  সেট ${banglaOptions[record.setIndex!]}';
    return ListTile(
      onLongPress: () async {
        final ok = await showDialog<bool>(
          context: context,
          builder: (ctx) => AlertDialog(
            title: Text('রোল ${record.roll} এর ফলাফল মুছবেন?'),
            actions: [
              TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('না')),
              TextButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('মুছুন')),
            ],
          ),
        );
        if (ok == true) AppState.instance.deleteResult(exam, record);
      },
      leading: CircleAvatar(
        child: Text(g == null ? '–' : _fmt(g.score), style: const TextStyle(fontSize: 14)),
      ),
      title: Text('রোল ${record.roll}$set'),
      subtitle: Text(g == null
          ? 'উত্তর সেট করা হয়নি'
          : 'সঠিক ${toBanglaNumber(g.count(AnswerOutcome.correct))}  •  '
              'ভুল ${toBanglaNumber(g.count(AnswerOutcome.wrong))}  •  '
              'খালি/বাতিল ${toBanglaNumber(g.count(AnswerOutcome.blank) + g.count(AnswerOutcome.invalid))}'),
    );
  }

  static String _fmt(double s) =>
      s == s.roundToDouble() ? toBanglaNumber(s.round()) : s.toStringAsFixed(1);
}
