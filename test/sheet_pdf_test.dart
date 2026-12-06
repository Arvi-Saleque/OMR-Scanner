import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:omr_scanner/core/sheet_config.dart';
import 'package:omr_scanner/core/sheet_layout.dart';
import 'package:omr_scanner/core/sheet_pdf.dart';
import 'package:omr_scanner/ui/text_rasterizer.dart';
import 'package:pdf/widgets.dart' as pw;

const demoConfig = SheetConfig(
  examId: 'DEMO01',
  institution: 'নমুনা উচ্চ বিদ্যালয়, ঢাকা',
  examTitle: 'অর্ধবার্ষিক পরীক্ষা ২০২৬',
  subject: 'গণিত',
  className: 'দশম',
  questionCount: 40,
);

void main() {
  testWidgets('builds a printable sheet with shaped Bangla text', (tester) async {
    await tester.runAsync(() async {
      final loader = FontLoader(banglaFontFamily)
        ..addFont(_font('Regular'))
        ..addFont(_font('Bold'));
      await loader.load();

      final pdf = await buildSheetPdf(
        SheetLayout(demoConfig),
        regular: pw.Font.ttf(await _font('Regular')),
        bold: pw.Font.ttf(await _font('Bold')),
        rasterize: rasterizeLabel,
      );
      expect(pdf.length, greaterThan(10000));
      final out = Platform.environment['OMR_OUT'];
      if (out != null) File('$out/sheet_shaped.pdf').writeAsBytesSync(pdf);
    });
  });

  test('QR payload round-trips', () {
    final back = SheetConfig.fromQrPayload(demoConfig.toQrPayload())!;
    expect(back.examId, 'DEMO01');
    expect(back.questionCount, 40);
    expect(SheetLayout(back).groups.length, SheetLayout(demoConfig).groups.length);
  });
}

Future<ByteData> _font(String w) async =>
    ByteData.sublistView(await File('assets/fonts/NotoSansBengali-$w.ttf').readAsBytes());
