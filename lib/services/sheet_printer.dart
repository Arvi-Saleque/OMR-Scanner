import 'package:flutter/services.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';

import '../core/sheet_config.dart';
import '../core/sheet_layout.dart';
import '../core/sheet_pdf.dart';
import '../ui/text_rasterizer.dart';

Future<void> printSheet(SheetConfig config) async {
  final regular = pw.Font.ttf(await rootBundle.load('assets/fonts/NotoSansBengali-Regular.ttf'));
  final bold = pw.Font.ttf(await rootBundle.load('assets/fonts/NotoSansBengali-Bold.ttf'));
  await Printing.layoutPdf(
    name: 'omr-${config.examId}',
    onLayout: (_) => buildSheetPdf(SheetLayout(config),
        regular: regular, bold: bold, rasterize: rasterizeLabel),
  );
}
