import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/sheet_config.dart';
import '../../services/app_state.dart';
import 'exam_screen.dart';

class ExamFormScreen extends StatefulWidget {
  const ExamFormScreen({super.key});
  @override
  State<ExamFormScreen> createState() => _ExamFormScreenState();
}

class _ExamFormScreenState extends State<ExamFormScreen> {
  final _form = GlobalKey<FormState>();
  final _institution = TextEditingController();
  final _title = TextEditingController();
  final _subject = TextEditingController();
  final _class = TextEditingController();
  final _questions = TextEditingController(text: '30');
  int _sets = 4;
  int _rollDigits = 6;
  bool _subjectCode = true;

  @override
  void dispose() {
    for (final c in [_institution, _title, _subject, _class, _questions]) {
      c.dispose();
    }
    super.dispose();
  }

  void _create() {
    if (!_form.currentState!.validate()) return;
    final exam = AppState.instance.createExam(SheetConfig(
      examId: AppState.newExamId(),
      institution: _institution.text.trim(),
      examTitle: _title.text.trim(),
      subject: _subject.text.trim(),
      className: _class.text.trim(),
      questionCount: int.parse(_questions.text),
      rollDigits: _rollDigits,
      subjectCodeDigits: _subjectCode ? 3 : 0,
      setCount: _sets,
    ));
    Navigator.pushReplacement(
        context, MaterialPageRoute(builder: (_) => ExamScreen(exam: exam)));
  }

  @override
  Widget build(BuildContext context) {
    InputDecoration deco(String label) =>
        InputDecoration(labelText: label, border: const OutlineInputBorder());
    const gap = SizedBox(height: 12);
    return Scaffold(
      appBar: AppBar(title: const Text('নতুন পরীক্ষা')),
      body: Form(
        key: _form,
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            TextFormField(controller: _institution, decoration: deco('প্রতিষ্ঠানের নাম')),
            gap,
            TextFormField(
              controller: _title,
              decoration: deco('পরীক্ষার নাম'),
              validator: (v) => (v ?? '').trim().isEmpty ? 'পরীক্ষার নাম লিখুন' : null,
            ),
            gap,
            Row(children: [
              Expanded(child: TextFormField(controller: _subject, decoration: deco('বিষয়'))),
              const SizedBox(width: 12),
              Expanded(child: TextFormField(controller: _class, decoration: deco('শ্রেণি'))),
            ]),
            gap,
            TextFormField(
              controller: _questions,
              decoration: deco('প্রশ্ন সংখ্যা (১-১০০)'),
              keyboardType: TextInputType.number,
              inputFormatters: [FilteringTextInputFormatter.digitsOnly],
              validator: (v) {
                final n = int.tryParse(v ?? '');
                return n == null || n < 1 || n > SheetConfig.maxQuestions
                    ? '১ থেকে ১০০ এর মধ্যে দিন'
                    : null;
              },
            ),
            gap,
            const Text('সেট কোড'),
            const SizedBox(height: 6),
            SegmentedButton<int>(
              segments: const [
                ButtonSegment(value: 0, label: Text('নেই')),
                ButtonSegment(value: 2, label: Text('ক-খ')),
                ButtonSegment(value: 3, label: Text('ক-গ')),
                ButtonSegment(value: 4, label: Text('ক-ঘ')),
              ],
              selected: {_sets},
              onSelectionChanged: (s) => setState(() => _sets = s.first),
            ),
            gap,
            Row(children: [
              const Text('রোল নম্বরের ঘর:'),
              const Spacer(),
              IconButton(
                  onPressed: _rollDigits > 1 ? () => setState(() => _rollDigits--) : null,
                  icon: const Icon(Icons.remove)),
              Text(toBanglaNumber(_rollDigits)),
              IconButton(
                  onPressed: _rollDigits < 8 ? () => setState(() => _rollDigits++) : null,
                  icon: const Icon(Icons.add)),
            ]),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('বিষয় কোড (৩ ঘর)'),
              value: _subjectCode,
              onChanged: (v) => setState(() => _subjectCode = v),
            ),
            gap,
            FilledButton(onPressed: _create, child: const Text('তৈরি করুন')),
          ],
        ),
      ),
    );
  }
}
