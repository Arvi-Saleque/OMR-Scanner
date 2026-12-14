import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';

import '../../../core/sheet_config.dart';
import '../../../models/exam.dart';
import '../../../models/self_exam.dart';
import '../../../services/scan_service.dart';
import '../../../services/student_state.dart';
import '../../theme/app_tokens.dart';
import '../../widgets/kit.dart';
import '../review_screen.dart';
import '../scan_screen.dart';
import 'self_exam_result_screen.dart';

/// One self exam: how it is marked, the scan button, and earlier tries.
class SelfExamScreen extends StatefulWidget {
  final String examId;
  const SelfExamScreen({super.key, required this.examId});
  @override
  State<SelfExamScreen> createState() => _SelfExamScreenState();
}

class _SelfExamScreenState extends State<SelfExamScreen> {
  bool _sending = false;
  bool _opening = false;

  /// The answers the student checked on the review screen, waiting to go.
  List<int?>? _checked;

  Future<bool?> _onPhoto(BuildContext context, SelfExam exam, Exam scanExam, Uint8List jpeg) async {
    final reading = await scanPhoto(jpeg, scanExam.config);
    if (!context.mounted) return null;
    return Navigator.push<bool>(
      context,
      MaterialPageRoute(
        builder: (_) => ReviewScreen(
          exam: scanExam,
          reading: reading,
          askRoll: false,
          saveLabel: 'জমা দাও',
          scoreText: (_, _) => 'জমা দিলে নম্বর আর প্রতিটা প্রশ্নের সঠিক উত্তর দেখাবে।',
          onSave: (r) {
            _checked = r.answers;
            return null;
          },
        ),
      ),
    );
  }

  Future<void> _scan(SelfExam exam) async {
    _checked = null;
    final scanExam = Exam(exam.sheetConfig);
    final saved = await Navigator.push<bool>(
      context,
      MaterialPageRoute(
        builder: (_) => ScanScreen(
          title: exam.title,
          hint: 'শিটের চার কোণার কালো চারকোনা যেন ফ্রেমে আসে',
          closeAfterSave: true,
          onPhoto: (ctx, jpeg) => _onPhoto(ctx, exam, scanExam, jpeg),
        ),
      ),
    );
    final answers = _checked;
    if (saved != true || answers == null || !mounted) return;
    setState(() => _sending = true);
    try {
      final result = await StudentState.instance.submit(exam, answersForApi(answers));
      if (!mounted) return;
      Navigator.push(context, MaterialPageRoute(builder: (_) => SelfExamResultScreen(result: result)));
    } on StudentException catch (e) {
      if (mounted) showSnack(context, e.message);
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  Future<void> _openAttempt(SelfExam exam, SelfAttempt a) async {
    if (_opening) return;
    setState(() => _opening = true);
    try {
      final result = await StudentState.instance.attempt(a.id, exam.title);
      if (!mounted) return;
      Navigator.push(context, MaterialPageRoute(builder: (_) => SelfExamResultScreen(result: result)));
    } on StudentException catch (e) {
      if (mounted) showSnack(context, e.message);
    } finally {
      if (mounted) setState(() => _opening = false);
    }
  }

  Future<void> _removePending(PendingSheet p) async {
    final ok = await confirmAction(
      context,
      title: 'শিটটা মুছবে?',
      body: 'এটা ওয়েবসাইটে যায়নি। মুছলে আর যাবে না, আবার স্ক্যান করতে পারবে।',
      confirm: 'মুছে ফেলো',
      danger: true,
    );
    if (ok) StudentState.instance.removePending(p);
  }

  @override
  Widget build(BuildContext context) {
    final state = StudentState.instance;
    return ListenableBuilder(
      listenable: state,
      builder: (context, _) {
        final exam = state.examById(widget.examId);
        if (exam == null) {
          return Scaffold(
            appBar: AppBar(),
            body: const EmptyState(
              icon: Icons.search_off,
              title: 'এই সেলফ পরীক্ষাটা আর তালিকায় নেই',
              body: 'স্যার হয়তো সরিয়ে দিয়েছেন। আগের ফলাফল ওয়েবসাইটে দেখা যাবে।',
            ),
          );
        }
        final t = Theme.of(context).textTheme;
        final scheme = Theme.of(context).colorScheme;
        final waiting = state.pendingOf(exam.id);
        final String? blocked = !exam.readable
            ? 'এই শিট এই অ্যাপের সংস্করণে পড়া যায় না। অ্যাপের নতুন APK নাও।'
            : !exam.open
                ? 'এই পরীক্ষার সময় শেষ, এখন আর জমা নেয় না।'
                : !exam.attemptsLeft
                    ? 'সব বার দেওয়া হয়ে গেছে (সর্বোচ্চ ${toBanglaNumber(exam.maxAttempts!)} বার)।'
                    : null;
        return Scaffold(
          appBar: AppBar(title: Text(exam.title)),
          bottomNavigationBar: StickyActionBar(children: [
            FilledButton.icon(
              style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(48)),
              onPressed: blocked != null || _sending ? null : () => _scan(exam),
              icon: _sending
                  ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
                  : const Icon(Icons.document_scanner_outlined),
              label: Text(_sending ? 'নম্বর আনছি...' : 'শিট স্ক্যান করে জমা দাও'),
            ),
          ]),
          body: ListView(
            padding: const EdgeInsets.all(AppSpace.lg),
            children: [
              KitCard(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      [
                        if (exam.subject.isNotEmpty) exam.subject,
                        '${toBanglaNumber(exam.questionCount)} প্রশ্ন',
                        if (exam.durationMinutes != null) '${toBanglaNumber(exam.durationMinutes!)} মিনিট',
                      ].join(' • '),
                      style: t.titleMedium,
                    ),
                    const SizedBox(height: AppSpace.xs),
                    Text(
                      'প্রতি প্রশ্নে ${bnScore(exam.marksPerQuestion)}'
                      '${exam.negativeMarks > 0 ? ', ভুলে -${bnScore(exam.negativeMarks)}' : ', ভুলে কাটা নেই'}'
                      '${exam.maxAttempts != null ? ' • সর্বোচ্চ ${toBanglaNumber(exam.maxAttempts!)} বার' : ''}',
                      style: t.bodyMedium?.copyWith(color: scheme.onSurfaceVariant),
                    ),
                    if (exam.senderName.isNotEmpty) ...[
                      const SizedBox(height: AppSpace.xs),
                      Text('দিয়েছেন: ${exam.senderName}', style: t.bodyMedium?.copyWith(color: scheme.onSurfaceVariant)),
                    ],
                    if (exam.note.isNotEmpty) ...[
                      const SizedBox(height: AppSpace.sm),
                      Text(exam.note, style: t.bodyMedium),
                    ],
                  ],
                ),
              ),
              const SizedBox(height: AppSpace.md),
              if (blocked != null)
                Text(blocked, style: t.bodyMedium?.copyWith(color: scheme.error))
              else
                Text(
                  'PDF-এর শেষ পাতার শিটে বৃত্ত পুরো ভরাট করো, রোল লেখা লাগবে না। তারপর নিচের বোতাম চেপে পুরো শিটের ছবি তোলো, '
                  'যাচাই করে "জমা দাও" চাপো।',
                  style: t.bodyMedium?.copyWith(height: 1.5),
                ),
              if (waiting.isNotEmpty) ...[
                const SizedBox(height: AppSpace.xl),
                Text('পাঠানো বাকি', style: t.titleMedium),
                for (final p in waiting)
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: Icon(p.refused == null ? Icons.cloud_upload_outlined : Icons.error_outline,
                        color: p.refused == null ? scheme.primary : scheme.error),
                    title: Text(p.refused ?? 'ইন্টারনেট পেলে যাবে'),
                    subtitle: Text('স্ক্যান: ${_time(p.scannedAt)}'),
                    trailing: IconButton(
                      tooltip: 'মুছে ফেলো',
                      icon: const Icon(Icons.delete_outline),
                      onPressed: () => _removePending(p),
                    ),
                  ),
                if (waiting.any((p) => p.refused == null))
                  OutlinedButton.icon(
                    onPressed: state.refresh,
                    icon: const Icon(Icons.refresh),
                    label: const Text('এখনই পাঠাও'),
                  ),
              ],
              const SizedBox(height: AppSpace.xl),
              Text('আগের জমা (${toBanglaNumber(exam.attempts.length)})', style: t.titleMedium),
              if (exam.attempts.isEmpty)
                Padding(
                  padding: const EdgeInsets.only(top: AppSpace.sm),
                  child: Text('এখনো জমা দাওনি।', style: t.bodyMedium?.copyWith(color: scheme.onSurfaceVariant)),
                ),
              for (final a in exam.attempts)
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: CircleAvatar(child: Text(toBanglaNumber(a.attemptNo))),
                  title: Text('${bnScore(a.score)} / ${bnScore(a.total)}'),
                  subtitle: Text('সঠিক ${toBanglaNumber(a.correct)}, ভুল ${toBanglaNumber(a.wrong)}, '
                      'খালি ${toBanglaNumber(a.blank)}'
                      '${a.submittedAt != null ? ' • ${_time(a.submittedAt!)}' : ''}'),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: _opening ? null : () => _openAttempt(exam, a),
                ),
            ],
          ),
        );
      },
    );
  }

  static String _time(DateTime d) {
    String two(int n) => toBanglaNumber(n).padLeft(2, '০');
    return '${toBanglaNumber(d.day)}/${toBanglaNumber(d.month)} ${two(d.hour)}:${two(d.minute)}';
  }
}
