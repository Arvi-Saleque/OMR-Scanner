import 'package:material_ui/material_ui.dart';

import '../../core/sheet_config.dart';
import '../../models/online_exam.dart';
import '../../services/online_state.dart';
import 'login_screen.dart';
import 'online_exam_screen.dart';

/// Home tab for question papers made on the Effy Tech website.
class OnlineExamsView extends StatelessWidget {
  const OnlineExamsView({super.key});

  @override
  Widget build(BuildContext context) {
    final state = OnlineState.instance;
    return ListenableBuilder(
      listenable: state,
      builder: (context, _) {
        if (!cloudConfigured) {
          return const _Message('এই অ্যাপে অনলাইন সংযোগ সেট করা নেই। নতুন APK নিন।');
        }
        if (!state.signedIn) {
          return Center(
            child: Padding(
              padding: const EdgeInsets.all(32),
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                const Icon(Icons.cloud_outlined, size: 48),
                const SizedBox(height: 12),
                const Text(
                  'ওয়েবসাইটে বানানো প্রশ্নপত্র স্ক্যান করতে শিক্ষক অ্যাকাউন্ট দিয়ে লগইন করুন।',
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 16),
                FilledButton.icon(
                  onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const LoginScreen())),
                  icon: const Icon(Icons.login),
                  label: const Text('লগইন'),
                ),
              ]),
            ),
          );
        }
        return RefreshIndicator(
          onRefresh: state.refresh,
          child: ListView(
            padding: const EdgeInsets.only(bottom: 32),
            children: [
              ListTile(
                leading: const Icon(Icons.person_outline),
                title: Text(state.teacherName ?? ''),
                subtitle: Text(state.syncing
                    ? 'হালনাগাদ হচ্ছে...'
                    : state.syncError ??
                        (state.pendingCount > 0
                            ? 'আপলোড বাকি: ${toBanglaNumber(state.pendingCount)}টা খাতা'
                            : 'সব খাতা আপলোড হয়েছে')),
                trailing: IconButton(
                  tooltip: 'হালনাগাদ',
                  onPressed: state.syncing ? null : state.refresh,
                  icon: const Icon(Icons.sync),
                ),
              ),
              const Divider(height: 1),
              if (state.exams.isEmpty)
                const _Message('কোনো পরীক্ষা নেই। ওয়েবসাইটে সেট বানিয়ে "সংরক্ষণ করো ও PDF নাও" চাপুন, তারপর এখানে টেনে হালনাগাদ করুন।'),
              for (final e in state.exams) _ExamTile(e),
            ],
          ),
        );
      },
    );
  }
}

class _ExamTile extends StatelessWidget {
  final OnlineExam exam;
  const _ExamTile(this.exam);

  @override
  Widget build(BuildContext context) {
    final mine = OnlineState.instance.resultsOf(exam).length;
    return ListTile(
      leading: CircleAvatar(child: Text('${exam.code}', style: const TextStyle(fontSize: 12))),
      title: Text(exam.title),
      subtitle: Text([
        if (exam.subject.isNotEmpty) exam.subject,
        if (exam.className.isNotEmpty) exam.className,
        '${toBanglaNumber(exam.questionCount)} প্রশ্ন',
        if (mine > 0) 'এই ফোনে ${toBanglaNumber(mine)}টা স্ক্যান',
        if (!exam.open) 'স্ক্যান বন্ধ',
      ].join(' • ')),
      trailing: const Icon(Icons.chevron_right),
      onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => OnlineExamScreen(exam: exam))),
    );
  }
}

class _Message extends StatelessWidget {
  final String text;
  const _Message(this.text);
  @override
  Widget build(BuildContext context) =>
      Padding(padding: const EdgeInsets.all(32), child: Text(text, textAlign: TextAlign.center));
}
