import 'package:material_ui/material_ui.dart';

import '../../app_build.dart';
import '../../core/sheet_config.dart';
import '../../services/app_state.dart';
import '../../services/hand_state.dart';
import '../../services/online_state.dart';
import '../../services/site_state.dart';
import '../../services/student_state.dart';
import 'exam_form_screen.dart';
import 'exam_screen.dart';
import 'hand_exams_view.dart';
import 'online_exams_view.dart';
import 'site_view.dart';
import 'student/student_home_screen.dart';

/// Three modes: question papers made on the Effy Tech website (online, the
/// student marks on the question paper), the app's own OMR sheets (offline,
/// as before), and OMR sheets printed by the Shifat's Tale website (results
/// go back to that website). A fourth: handwritten marks stickers.
///
/// In student mode ("আমি ছাত্র") the app shows only the student's self
/// exams instead; the teacher's tabs come back with "শিক্ষক মোডে যাও".
class HomeScreen extends StatelessWidget {
  const HomeScreen({super.key});

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: StudentState.instance,
        builder: (context, _) =>
            StudentState.instance.studentMode ? const StudentHomeScreen() : _teacher(context),
      );

  Widget _teacher(BuildContext context) => DefaultTabController(
        length: 4,
        child: Builder(builder: (context) {
          final tabs = DefaultTabController.of(context);
          return ListenableBuilder(
            listenable: Listenable.merge([tabs, OnlineState.instance, SiteState.instance, HandState.instance]),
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
                  TextButton.icon(
                    onPressed: () => StudentState.instance.setStudentMode(true),
                    icon: const Icon(Icons.school_outlined),
                    label: const Text('আমি ছাত্র'),
                  ),
                  if (tabs.index == 0 && OnlineState.instance.signedIn)
                    PopupMenuButton<String>(
                      onSelected: (_) => _signOut(context),
                      itemBuilder: (_) => const [PopupMenuItem(value: 'logout', child: Text('লগআউট'))],
                    ),
                  if (tabs.index == 2 && SiteState.instance.paired)
                    PopupMenuButton<String>(
                      onSelected: (v) => v == 'pair'
                          ? Navigator.push(context, MaterialPageRoute(builder: (_) => const SitePairScreen()))
                          : _unpair(context),
                      itemBuilder: (_) => const [
                        PopupMenuItem(value: 'pair', child: Text('আবার জোড়া লাগান')),
                        PopupMenuItem(value: 'unpair', child: Text('জোড়া খুলে ফেলুন')),
                      ],
                    ),
                ],
                bottom: const TabBar(
                  isScrollable: true,
                  tabAlignment: TabAlignment.start,
                  tabs: [
                    Tab(text: 'প্রশ্নপত্র (অনলাইন)'),
                    Tab(text: 'OMR শিট'),
                    Tab(text: "Shifat's Tale"),
                    Tab(text: 'হাতে লেখা নম্বর'),
                  ],
                ),
              ),
              floatingActionButton: tabs.index == 1
                  ? FloatingActionButton.extended(
                      onPressed: () =>
                          Navigator.push(context, MaterialPageRoute(builder: (_) => const ExamFormScreen())),
                      icon: const Icon(Icons.add),
                      label: const Text('নতুন পরীক্ষা'),
                    )
                  : tabs.index == 3 && HandState.instance.exams.isNotEmpty
                      ? FloatingActionButton.extended(
                          onPressed: () => openNewHandExam(context),
                          icon: const Icon(Icons.add),
                          label: const Text('নতুন পরীক্ষা'),
                        )
                      : null,
              body: const TabBarView(children: [OnlineExamsView(), _SheetExams(), SiteView(), HandExamsView()]),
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

  Future<void> _unpair(BuildContext context) async {
    final pending = SiteState.instance.pendingCount;
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('জোড়া খুলে ফেলবেন?'),
        content: Text(pending > 0
            ? '${toBanglaNumber(pending)}টা খাতা এখনো ওয়েবসাইটে যায়নি। জোড়া খুললে এগুলো এই ফোন থেকে মুছে যাবে।'
            : 'ওয়েবসাইটের পরীক্ষাগুলো এই ফোন থেকে সরে যাবে। নতুন কোড দিয়ে আবার জোড়া লাগানো যাবে।'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('না')),
          TextButton(onPressed: () => Navigator.pop(c, true), child: const Text('জোড়া খুলুন')),
        ],
      ),
    );
    if (ok == true) SiteState.instance.unpair();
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
