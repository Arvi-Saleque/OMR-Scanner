import 'dart:typed_data';

import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import '../models/exam.dart';
import 'grading.dart';
import 'sheet_config.dart';
import 'sheet_layout.dart';
import 'sheet_pdf.dart';
import 'xlsx_writer.dart';

String _answerText(int? a) =>
    a == null ? '-' : (a == invalidAnswer ? '×' : banglaOptions[a]);

String _setText(Exam e, int? s) => e.config.setCount == 0 ? '' : (s == null ? '?' : banglaOptions[s]);

/// Excel workbook: one row per student with score and every answer, plus a
/// sheet with the answer keys.
Uint8List buildResultXlsx(Exam exam) {
  final c = exam.config;
  final n = c.questionCount;
  final header = <Object?>[
    'ক্রম', 'রোল', if (c.setCount > 0) 'সেট', if (c.subjectCodeDigits > 0) 'বিষয় কোড',
    'প্রাপ্ত নম্বর', 'পূর্ণমান', 'সঠিক', 'ভুল', 'খালি', 'বাতিল',
    for (var q = 1; q <= n; q++) 'প্রশ্ন $q',
  ];
  final rows = <List<Object?>>[header];
  var i = 0;
  for (final r in exam.sortedResults) {
    final g = exam.gradeOf(r);
    rows.add([
      ++i,
      r.roll,
      if (c.setCount > 0) _setText(exam, r.setIndex),
      if (c.subjectCodeDigits > 0) r.subjectCode,
      g?.score ?? '',
      g?.maxScore ?? '',
      g?.count(AnswerOutcome.correct) ?? '',
      g?.count(AnswerOutcome.wrong) ?? '',
      g?.count(AnswerOutcome.blank) ?? '',
      g?.count(AnswerOutcome.invalid) ?? '',
      for (var q = 0; q < n; q++) q < r.answers.length ? _answerText(r.answers[q]) : '',
    ]);
  }
  final fixed = header.length - n;
  final results = XlsxSheet('ফলাফল', rows, columnWidths: [
    6, 12, if (c.setCount > 0) 6, if (c.subjectCodeDigits > 0) 10, 12, 9, 7, 7, 7, 7,
    for (var q = 0; q < n; q++) 8,
  ]);
  assert(results.columnWidths.length == fixed + n);

  final sets = exam.setCount;
  final keyRows = <List<Object?>>[
    ['প্রশ্ন', for (var s = 0; s < sets; s++) c.setCount == 0 ? 'উত্তর' : 'সেট ${banglaOptions[s]}'],
    for (var q = 0; q < n; q++)
      [
        q + 1,
        for (var s = 0; s < sets; s++)
          exam.keys[s] == null ? '' : exam.keys[s]!.correct[q].map((o) => banglaOptions[o]).join(','),
      ],
  ];
  return buildXlsx([results, XlsxSheet('সঠিক উত্তর', keyRows)]);
}

/// Printable result list (A4) sorted by roll.
Future<Uint8List> buildResultPdf(
  Exam exam, {
  required pw.Font regular,
  required pw.Font bold,
  TextRasterizer? rasterize,
}) async {
  final c = exam.config;
  final mm = PdfPageFormat.mm;
  final results = exam.sortedResults;
  final grades = [for (final r in results) exam.gradeOf(r)];
  final scores = grades.whereType<GradeResult>().map((g) => g.score).toList();
  String num(double v) => v == v.roundToDouble()
      ? toBanglaNumber(v.round())
      : v.toStringAsFixed(1).split('').map((ch) {
          final d = int.tryParse(ch);
          return d == null ? ch : banglaDigits[d];
        }).join();

  // Bengali words need shaping, so they are rasterised once (see sheet_pdf).
  final cache = <String, RasterText?>{};
  Future<void> prep(String t, double size, bool b) async {
    final k = '$t|$size|$b';
    if (rasterize != null && !cache.containsKey(k)) {
      cache[k] = await rasterize(TextLabel(t, const Pt(0, 0), size, bold: b));
    }
  }

  pw.Widget text(String t, double size, {bool b = false}) {
    final r = cache['$t|$size|$b'];
    if (r != null) {
      return pw.Image(pw.MemoryImage(r.png), width: r.widthMm * mm, height: r.heightMm * mm);
    }
    return pw.Text(t, style: pw.TextStyle(font: b ? bold : regular, fontSize: size * mm));
  }

  final title = c.institution;
  final sub = [c.examTitle, if (c.subject.isNotEmpty) 'বিষয়: ${c.subject}', if (c.className.isNotEmpty) 'শ্রেণি: ${c.className}']
      .where((s) => s.isNotEmpty)
      .join('   ');
  final summary = scores.isEmpty
      ? 'পরীক্ষার্থী: ${toBanglaNumber(results.length)}'
      : 'পরীক্ষার্থী: ${toBanglaNumber(results.length)}   গড়: ${num(scores.reduce((a, b) => a + b) / scores.length)}'
          '   সর্বোচ্চ: ${num(scores.reduce((a, b) => a > b ? a : b))}   পূর্ণমান: ${toBanglaNumber(c.questionCount)}';
  final heads = ['ক্রম', 'রোল', if (c.setCount > 0) 'সেট', 'নম্বর', 'সঠিক', 'ভুল', 'খালি/বাতিল'];
  for (final t in [title, sub, summary, 'ফলাফল তালিকা']) {
    if (t.isNotEmpty) await prep(t, t == title ? 5.0 : 3.4, t == title);
  }
  for (final h in heads) {
    await prep(h, 3.2, true);
  }
  await prep('উত্তর সেট করা হয়নি', 3.0, false);

  pw.Widget cell(pw.Widget w) =>
      pw.Padding(padding: pw.EdgeInsets.symmetric(vertical: 1.2 * mm, horizontal: 2 * mm), child: w);

  final table = pw.Table(
    border: pw.TableBorder.all(color: PdfColors.grey600, width: 0.5),
    columnWidths: {0: const pw.FixedColumnWidth(36), 1: const pw.FlexColumnWidth(1.6)},
    defaultVerticalAlignment: pw.TableCellVerticalAlignment.middle,
    children: [
      pw.TableRow(
        decoration: const pw.BoxDecoration(color: PdfColor.fromInt(0xFFF6D5E0)),
        children: [for (final h in heads) cell(pw.Center(child: text(h, 3.2, b: true)))],
      ),
      for (var i = 0; i < results.length; i++)
        pw.TableRow(children: [
          cell(pw.Center(child: text(toBanglaNumber(i + 1), 3.2))),
          cell(pw.Center(child: text(results[i].roll.split('').map((d) => int.tryParse(d) == null ? d : banglaDigits[int.parse(d)]).join(), 3.2, b: true))),
          if (c.setCount > 0) cell(pw.Center(child: text(_setText(exam, results[i].setIndex), 3.2))),
          if (grades[i] == null)
            cell(text('উত্তর সেট করা হয়নি', 3.0))
          else
            cell(pw.Center(child: text(num(grades[i]!.score), 3.4, b: true))),
          cell(pw.Center(child: text(grades[i] == null ? '' : toBanglaNumber(grades[i]!.count(AnswerOutcome.correct)), 3.2))),
          cell(pw.Center(child: text(grades[i] == null ? '' : toBanglaNumber(grades[i]!.count(AnswerOutcome.wrong)), 3.2))),
          cell(pw.Center(
              child: text(
                  grades[i] == null
                      ? ''
                      : toBanglaNumber(grades[i]!.count(AnswerOutcome.blank) + grades[i]!.count(AnswerOutcome.invalid)),
                  3.2))),
        ]),
    ],
  );

  final doc = pw.Document(title: '${c.examTitle} ফলাফল');
  doc.addPage(pw.MultiPage(
    pageFormat: PdfPageFormat.a4,
    margin: pw.EdgeInsets.all(14 * mm),
    header: (ctx) => ctx.pageNumber > 1
        ? pw.SizedBox()
        : pw.Container(width: double.infinity, child: pw.Column(children: [
            if (title.isNotEmpty) text(title, 5.0, b: true),
            if (sub.isNotEmpty) pw.SizedBox(height: 1.5 * mm),
            if (sub.isNotEmpty) text(sub, 3.4),
            pw.SizedBox(height: 1.5 * mm),
            text(summary, 3.4),
            pw.SizedBox(height: 5 * mm),
          ])),
    build: (_) => [table],
  ));
  return doc.save();
}
