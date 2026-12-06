import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:omr_scanner/core/grading.dart';
import 'package:omr_scanner/core/result_export.dart';
import 'package:omr_scanner/core/sheet_config.dart';
import 'package:omr_scanner/models/exam.dart';
import 'package:omr_scanner/ui/text_rasterizer.dart';
import 'package:pdf/widgets.dart' as pw;

Exam demoExam() {
  final e = Exam(const SheetConfig(
    examId: 'T1',
    institution: 'নমুনা উচ্চ বিদ্যালয়',
    examTitle: 'অর্ধবার্ষিক পরীক্ষা',
    subject: 'গণিত',
    className: 'দশম',
    questionCount: 10,
    setCount: 2,
  ));
  e.keys[0] = AnswerKey.single([0, 1, 2, 3, 0, 1, 2, 3, 0, 1]);
  e.keys[1] = AnswerKey.single([3, 2, 1, 0, 3, 2, 1, 0, 3, 2]);
  e.results
    ..add(ScanRecord(roll: '000123', subjectCode: '109', setIndex: 0,
        answers: [0, 1, 2, 3, 0, 1, 2, 3, 0, 1], reviewedCount: 0))
    ..add(ScanRecord(roll: '000045', subjectCode: '109', setIndex: 1,
        answers: [3, 2, null, invalidAnswer, 0, 2, 1, 0, 3, 2], reviewedCount: 1));
  return e;
}

void main() {
  test('grades stored answers per set', () {
    final e = demoExam();
    final byRoll = {for (final r in e.results) r.roll: e.gradeOf(r)!};
    expect(byRoll['000123']!.score, 10);
    final g = byRoll['000045']!;
    expect(g.score, 7);
    expect(g.count(AnswerOutcome.blank), 1);
    expect(g.count(AnswerOutcome.invalid), 1);
    expect(g.count(AnswerOutcome.wrong), 1);
    expect(e.sortedResults.first.roll, '000045');
  });

  test('exam survives a JSON round trip', () {
    final e = demoExam()..draftKeys[0] = [0, null, 2];
    final back = Exam.fromJson(jsonDecode(jsonEncode(e.toJson())) as Map<String, dynamic>);
    expect(back.config.examTitle, e.config.examTitle);
    expect(back.keys[1]!.correct[0], {3});
    expect(back.results[1].answers, e.results[1].answers);
    expect(back.draftKeys[0], [0, null, 2]);
    expect(back.gradeOf(back.results[1])!.score, 7);
  });

  testWidgets('writes Excel and PDF result files', (tester) async {
    final out = Platform.environment['OMR_OUT'];
    final e = demoExam();
    final xlsx = buildResultXlsx(e);
    expect(xlsx.sublist(0, 2), [0x50, 0x4B]); // zip
    await tester.runAsync(() async {
      final loader = FontLoader(banglaFontFamily)..addFont(_font('Regular'))..addFont(_font('Bold'));
      await loader.load();
      final pdf = await buildResultPdf(e,
          regular: pw.Font.ttf(await _font('Regular')),
          bold: pw.Font.ttf(await _font('Bold')),
          rasterize: rasterizeLabel);
      expect(pdf.length, greaterThan(1000));
      if (out != null) {
        File('$out/result.xlsx').writeAsBytesSync(xlsx);
        File('$out/result.pdf').writeAsBytesSync(pdf);
      }
    });
  });
}

Future<ByteData> _font(String w) async =>
    ByteData.sublistView(await File('assets/fonts/NotoSansBengali-$w.ttf').readAsBytes());
