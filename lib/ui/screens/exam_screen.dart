import 'package:material_ui/material_ui.dart';

import '../../core/grading.dart';
import '../../core/sheet_config.dart';
import '../../models/exam.dart';
import '../../services/app_state.dart';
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
      appBar: AppBar(title: Text(c.examTitle)),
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
            for (final r in exam.results) _ResultTile(exam: exam, record: r),
          ],
        ),
      ),
    );
  }
}

class _ResultTile extends StatelessWidget {
  final Exam exam;
  final ScanRecord record;
  const _ResultTile({required this.exam, required this.record});

  @override
  Widget build(BuildContext context) {
    final g = record.grade;
    final set = record.setIndex == null ? '' : '  সেট ${banglaOptions[record.setIndex!]}';
    return ListTile(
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
