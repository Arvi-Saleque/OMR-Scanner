// Generates a sample sheet PDF from the command line:
//   dart run tool/make_sheet.dart out.pdf [questions]
import 'dart:io';

import 'package:omr_scanner/core/sheet_config.dart';
import 'package:omr_scanner/core/sheet_layout.dart';
import 'package:omr_scanner/core/sheet_pdf.dart';
import 'package:pdf/widgets.dart' as pw;

Future<void> main(List<String> args) async {
  final out = args.isNotEmpty ? args[0] : 'sheet.pdf';
  final n = args.length > 1 ? int.parse(args[1]) : 40;
  final config = SheetConfig(
    examId: 'DEMO01',
    institution: 'নমুনা উচ্চ বিদ্যালয়, ঢাকা',
    examTitle: 'অর্ধবার্ষিক পরীক্ষা ২০২৬',
    subject: 'গণিত',
    className: 'দশম',
    questionCount: n,
  );
  final pdf = await buildSheetPdf(
    SheetLayout(config),
    regular: pw.Font.ttf(File('assets/fonts/NotoSansBengali-Regular.ttf')
        .readAsBytesSync()
        .buffer
        .asByteData()),
    bold: pw.Font.ttf(File('assets/fonts/NotoSansBengali-Bold.ttf')
        .readAsBytesSync()
        .buffer
        .asByteData()),
  );
  File(out).writeAsBytesSync(pdf);
  stdout.writeln('wrote $out');
}
