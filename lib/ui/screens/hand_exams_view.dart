import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/sheet_config.dart' show toBanglaNumber;
import '../../models/hand_exam.dart';
import '../../services/hand_state.dart';
import '../theme/app_tokens.dart';
import '../widgets/kit.dart';
import 'hand_exam_screen.dart';

/// Tab: handwritten roll/marks exams.
class HandExamsView extends StatelessWidget {
  const HandExamsView({super.key});

  @override
  Widget build(BuildContext context) {
    final state = HandState.instance;
    return ListenableBuilder(
      listenable: state,
      builder: (context, _) {
        if (state.exams.isEmpty) {
          return EmptyState(
            icon: Icons.edit_note,
            title: 'হাতে লেখা রোল আর নম্বর স্ক্যান করুন',
            body: 'খাতায় রোল আর নম্বরের স্টিকার লাগান, ছাত্র রোল লিখবে, আপনি নম্বর। '
                'স্ক্যান করলে সব নম্বর এক Excel ফাইলে চলে আসবে। ছাত্রের তালিকা লাগবে না।',
            action: FilledButton.icon(
              onPressed: () => openNewHandExam(context),
              icon: const Icon(Icons.add),
              label: const Text('নতুন পরীক্ষা'),
            ),
          );
        }
        return ListView.separated(
          padding: const EdgeInsets.fromLTRB(AppSpace.lg, AppSpace.lg, AppSpace.lg, 96),
          itemCount: state.exams.length,
          separatorBuilder: (_, _) => const SizedBox(height: AppSpace.md),
          itemBuilder: (context, i) => _ExamCard(exam: state.exams[i]),
        );
      },
    );
  }
}

class _ExamCard extends StatelessWidget {
  final HandExam exam;
  const _ExamCard({required this.exam});

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    return KitCard(
      onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => HandExamScreen(exam: exam))),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(exam.title, style: t.titleMedium),
                const SizedBox(height: AppSpace.xs),
                Text(
                  [
                    '${toBanglaNumber(exam.records.length)}টা খাতা',
                    if (exam.fullMarks != null) 'পূর্ণমান ${toBanglaNumber(exam.fullMarks!)}',
                  ].join(' • '),
                  style: t.bodySmall,
                ),
              ],
            ),
          ),
          Icon(Icons.chevron_right, color: scheme.onSurfaceVariant),
        ],
      ),
    );
  }
}

/// Asks for a name and an optional full mark, then opens the new exam.
Future<void> openNewHandExam(BuildContext context) async {
  final made = await showModalBottomSheet<HandExam>(
    context: context,
    isScrollControlled: true,
    builder: (_) => const _NewExamSheet(),
  );
  if (made != null && context.mounted) {
    Navigator.push(context, MaterialPageRoute(builder: (_) => HandExamScreen(exam: made)));
  }
}

class _NewExamSheet extends StatefulWidget {
  const _NewExamSheet();
  @override
  State<_NewExamSheet> createState() => _NewExamSheetState();
}

class _NewExamSheetState extends State<_NewExamSheet> {
  final _title = TextEditingController();
  final _full = TextEditingController();
  final _form = GlobalKey<FormState>();

  @override
  void dispose() {
    _title.dispose();
    _full.dispose();
    super.dispose();
  }

  void _create() {
    if (!_form.currentState!.validate()) return;
    final full = int.tryParse(_full.text.trim());
    Navigator.pop(context, HandState.instance.createExam(_title.text.trim(), full));
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    return Padding(
      padding: EdgeInsets.fromLTRB(
          AppSpace.lg, 0, AppSpace.lg, AppSpace.lg + MediaQuery.viewInsetsOf(context).bottom),
      child: Form(
        key: _form,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('নতুন পরীক্ষা', style: t.titleLarge),
            const SizedBox(height: AppSpace.lg),
            TextFormField(
              controller: _title,
              autofocus: true,
              textInputAction: TextInputAction.next,
              decoration: const InputDecoration(labelText: 'পরীক্ষার নাম', hintText: 'যেমন: CT-2 পদার্থবিজ্ঞান'),
              validator: (v) => (v ?? '').trim().isEmpty ? 'একটা নাম দিন' : null,
            ),
            const SizedBox(height: AppSpace.md),
            TextFormField(
              controller: _full,
              keyboardType: TextInputType.number,
              inputFormatters: [FilteringTextInputFormatter.digitsOnly, LengthLimitingTextInputFormatter(3)],
              textInputAction: TextInputAction.done,
              onFieldSubmitted: (_) => _create(),
              decoration: const InputDecoration(
                labelText: 'পূর্ণমান (না দিলেও চলবে)',
                helperText: 'দিলে এর বেশি নম্বর রাখার আগে অ্যাপ থামিয়ে দেখাবে।',
              ),
            ),
            const SizedBox(height: AppSpace.xl),
            FilledButton(onPressed: _create, child: const Text('তৈরি করুন')),
          ],
        ),
      ),
    );
  }
}
