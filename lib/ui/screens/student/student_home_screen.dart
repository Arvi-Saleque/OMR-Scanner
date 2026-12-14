import 'package:material_ui/material_ui.dart';

import '../../../app_build.dart';
import '../../../core/sheet_config.dart';
import '../../../models/self_exam.dart';
import '../../../services/student_state.dart';
import '../../theme/app_tokens.dart';
import '../../widgets/kit.dart';
import 'self_exam_qr_screen.dart';
import 'self_exam_screen.dart';
import 'student_login_screen.dart';

/// Student mode's home: sign in, then the self exams the batch was given.
class StudentHomeScreen extends StatelessWidget {
  const StudentHomeScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final state = StudentState.instance;
    return ListenableBuilder(
      listenable: state,
      builder: (context, _) => Scaffold(
        appBar: AppBar(
          title: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              const Text('সেলফ পরীক্ষা'),
              Text(
                state.signedIn && (state.name ?? '').isNotEmpty
                    ? '${state.name}${(state.code ?? '').isNotEmpty ? ' • ${state.code}' : ''}'
                    : 'ছাত্র মোড • বিল্ড $appBuild',
                style: const TextStyle(fontSize: 12),
              ),
            ],
          ),
          actions: [
            PopupMenuButton<String>(
              tooltip: 'আরও',
              onSelected: (v) {
                if (v == 'teacher') {
                  state.setStudentMode(false);
                } else {
                  _signOut(context);
                }
              },
              itemBuilder: (_) => [
                const PopupMenuItem(value: 'teacher', child: Text('শিক্ষক মোডে যাও')),
                if (state.signedIn) const PopupMenuItem(value: 'logout', child: Text('লগআউট')),
              ],
            ),
          ],
        ),
        floatingActionButton: state.signedIn
            ? FloatingActionButton.extended(
                onPressed: () => openFromQr(context),
                icon: const Icon(Icons.qr_code_scanner),
                label: const Text('শিটের QR স্ক্যান'),
              )
            : null,
        body: state.signedIn ? const _ExamList() : const StudentLoginView(),
      ),
    );
  }

  Future<void> _signOut(BuildContext context) async {
    final waiting = StudentState.instance.pending.length;
    final ok = await confirmAction(
      context,
      title: 'লগআউট করবে?',
      body: waiting > 0
          ? '${toBanglaNumber(waiting)}টা শিট এখনো ওয়েবসাইটে যায়নি। লগআউট করলে এগুলো এই ফোন থেকে মুছে যাবে।'
          : 'আগের ফলাফল ওয়েবসাইটে থেকে যাবে। আবার লগইন করলে সব দেখা যাবে।',
      confirm: 'লগআউট',
      danger: waiting > 0,
    );
    if (ok) await StudentState.instance.signOut();
  }
}

/// Reads a sheet's QR and opens its exam; says why when it can't.
Future<void> openFromQr(BuildContext context) async {
  final raw = await Navigator.push<String>(context, MaterialPageRoute(builder: (_) => const SelfExamQrScreen()));
  final qr = parseSelfExamQr(raw);
  if (qr == null || !context.mounted) return;
  final state = StudentState.instance;
  if (Uri.parse(qr.site).host != Uri.parse(state.siteUrl!).host) {
    showSnack(context, 'এই শিট অন্য ওয়েবসাইটের (${Uri.parse(qr.site).host})। সেখানের অ্যাকাউন্টে লগইন করো।');
    return;
  }
  if (state.examById(qr.id) == null) {
    try {
      await state.fetchExam(qr.id);
    } on StudentException catch (e) {
      if (context.mounted) showSnack(context, e.message);
      return;
    }
  }
  if (!context.mounted) return;
  Navigator.push(context, MaterialPageRoute(builder: (_) => SelfExamScreen(examId: qr.id)));
}

class _ExamList extends StatelessWidget {
  const _ExamList();

  @override
  Widget build(BuildContext context) {
    final state = StudentState.instance;
    final t = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    return RefreshIndicator(
      onRefresh: state.refresh,
      child: ListView(
        padding: const EdgeInsets.fromLTRB(AppSpace.lg, AppSpace.md, AppSpace.lg, 96),
        children: [
          if (state.syncing)
            const Padding(padding: EdgeInsets.only(bottom: AppSpace.md), child: LinearProgressIndicator()),
          if (state.syncError != null)
            Padding(
              padding: const EdgeInsets.only(bottom: AppSpace.md),
              child: Text(state.syncError!, style: t.bodyMedium?.copyWith(color: scheme.error)),
            ),
          if (state.pending.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(bottom: AppSpace.md),
              child: OutlinedButton.icon(
                onPressed: state.refresh,
                icon: const Icon(Icons.cloud_upload_outlined),
                label: Text('${toBanglaNumber(state.pending.length)}টা শিট পাঠানো বাকি, আবার চেষ্টা করো'),
              ),
            ),
          if (state.exams.isEmpty && !state.syncing)
            const SizedBox(
              height: 360,
              child: EmptyState(
                icon: Icons.assignment_outlined,
                title: 'এখনো কোনো সেলফ পরীক্ষা নেই',
                body: 'স্যার তোমার ব্যাচে সেলফ পরীক্ষা দিলে এখানে আসবে। নিচে টেনে হালনাগাদ করো, '
                    'বা শিটের QR স্ক্যান করো।',
              ),
            ),
          for (final e in state.exams) ...[
            _ExamCard(e),
            const SizedBox(height: AppSpace.md),
          ],
        ],
      ),
    );
  }
}

class _ExamCard extends StatelessWidget {
  final SelfExam exam;
  const _ExamCard(this.exam);

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    final waiting = StudentState.instance.pendingOf(exam.id).length;
    return KitCard(
      onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => SelfExamScreen(examId: exam.id))),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(children: [
            Expanded(child: Text(exam.title, style: t.titleMedium)),
            if (!exam.open)
              const StatusChip('শেষ', tone: ChipTone.warning)
            else if (exam.best != null)
              StatusChip('সেরা ${bnScore(exam.best!)}', tone: ChipTone.success, icon: Icons.emoji_events_outlined),
          ]),
          const SizedBox(height: AppSpace.xs),
          Text(
            [
              if (exam.subject.isNotEmpty) exam.subject,
              '${toBanglaNumber(exam.questionCount)} প্রশ্ন',
              if (exam.durationMinutes != null) '${toBanglaNumber(exam.durationMinutes!)} মিনিট',
              exam.attempts.isEmpty ? 'এখনো দাওনি' : '${toBanglaNumber(exam.attempts.length)} বার দিয়েছ',
              if (waiting > 0) '${toBanglaNumber(waiting)}টা পাঠানো বাকি',
            ].join(' • '),
            style: t.bodyMedium?.copyWith(color: scheme.onSurfaceVariant),
          ),
        ],
      ),
    );
  }
}
