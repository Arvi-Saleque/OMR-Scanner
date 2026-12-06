import 'package:material_ui/material_ui.dart';

import '../../core/sheet_config.dart';
import '../../services/app_state.dart';
import 'exam_form_screen.dart';
import 'exam_screen.dart';

class HomeScreen extends StatelessWidget {
  const HomeScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final state = AppState.instance;
    return Scaffold(
      appBar: AppBar(title: const Text('OMR স্ক্যানার')),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => Navigator.push(
            context, MaterialPageRoute(builder: (_) => const ExamFormScreen())),
        icon: const Icon(Icons.add),
        label: const Text('নতুন পরীক্ষা'),
      ),
      body: ListenableBuilder(
        listenable: state,
        builder: (context, _) {
          if (state.exams.isEmpty) {
            return const Center(
              child: Padding(
                padding: EdgeInsets.all(32),
                child: Text('এখনো কোনো পরীক্ষা নেই।\nনিচের বোতাম চেপে নতুন পরীক্ষা তৈরি করুন।',
                    textAlign: TextAlign.center),
              ),
            );
          }
          return ListView(
            children: [
              for (final e in state.exams)
                ListTile(
                  leading: const Icon(Icons.assignment_outlined),
                  title: Text(e.config.examTitle.isEmpty ? e.config.examId : e.config.examTitle),
                  subtitle: Text([
                    if (e.config.subject.isNotEmpty) e.config.subject,
                    '${toBanglaNumber(e.config.questionCount)} প্রশ্ন',
                    '${toBanglaNumber(e.results.length)} খাতা স্ক্যান',
                  ].join(' • ')),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () => Navigator.push(
                      context, MaterialPageRoute(builder: (_) => ExamScreen(exam: e))),
                ),
            ],
          );
        },
      ),
    );
  }
}
