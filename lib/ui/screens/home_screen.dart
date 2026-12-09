import 'package:material_ui/material_ui.dart';

import '../../app_build.dart';
import '../../core/sheet_config.dart';
import '../../services/app_state.dart';
import '../../services/online_state.dart';
import 'exam_form_screen.dart';
import 'exam_screen.dart';
import 'online_exams_view.dart';

/// Two modes: question papers made on the Effy Tech website (online, the
/// student marks on the question paper), and the app's own OMR sheets
/// (offline, as before).
class HomeScreen extends StatelessWidget {
  const HomeScreen({super.key});

  @override
  Widget build(BuildContext context) => DefaultTabController(
        length: 2,
        child: Builder(builder: (context) {
          final tabs = DefaultTabController.of(context);
          return ListenableBuilder(
            listenable: Listenable.merge([tabs, OnlineState.instance]),
            builder: (context, _) => Scaffold(
              appBar: AppBar(
                title: const Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text('OMR স্ক্যানার'),
                    Text('বিল্ড $appBuild', style: TextStyle(fontSize: 12)),
                  ],
                ),
                actions: [
                  if (tabs.index == 0 && OnlineState.instance.signedIn)
                    PopupMenuButton<String>(
                      onSelected: (_) => _signOut(context),
                      itemBuilder: (_) => const [PopupMenuItem(value: 'logout', child: Text('লগআউট'))],
                    ),
                ],
                bottom: const TabBar(tabs: [Tab(text: 'প্রশ্নপত্র (অনলাইন)'), Tab(text: 'OMR শিট')]),
              ),
              floatingActionButton: tabs.index == 1
                  ? FloatingActionButton.extended(
                      onPressed: () =>
                          Navigator.push(context, MaterialPageRoute(builder: (_) => const ExamFormScreen())),
                      icon: const Icon(Icons.add),
                      label: const Text('নতুন পরীক্ষা'),
                    )
                  : null,
              body: const TabBarView(children: [OnlineExamsView(), _SheetExams()]),
            ),
          );
        }),
      );

  Future<void> _signOut(BuildContext context) async {
    final pending = OnlineState.instance.pendingCount;
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('লগআউট করবেন?'),
        content: Text(pending > 0
            ? '${toBanglaNumber(pending)}টা খাতা এখনো আপলোড হয়নি। লগআউট করলে এগুলো এই ফোন থেকে মুছে যাবে।'
            : 'আবার লগইন করলে পরীক্ষাগুলো আবার নামানো যাবে।'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('না')),
          TextButton(onPressed: () => Navigator.pop(c, true), child: const Text('লগআউট')),
        ],
      ),
    );
    if (ok == true) await OnlineState.instance.signOut();
  }
}

/// The app's own OMR answer sheets (unchanged).
class _SheetExams extends StatelessWidget {
  const _SheetExams();

  @override
  Widget build(BuildContext context) {
    final state = AppState.instance;
    return ListenableBuilder(
      listenable: state,
      builder: (context, _) {
        if (state.exams.isEmpty) {
          return const Center(
            child: Padding(
              padding: EdgeInsets.all(32),
              child: Text('এখনো কোনো পরীক্ষা নেই।\nনিচের বোতাম চেপে নতুন পরীক্ষা তৈরি করুন।', textAlign: TextAlign.center),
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
                onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => ExamScreen(exam: e))),
              ),
          ],
        );
      },
    );
  }
}
