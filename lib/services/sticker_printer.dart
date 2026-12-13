import 'dart:io';

import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';
import 'package:share_plus/share_plus.dart';

import '../core/sticker/sticker_pdf.dart';
import '../ui/text_rasterizer.dart';

Future<(pw.Font, pw.Font)> _fonts() async => (
      pw.Font.ttf(await rootBundle.load('assets/fonts/NotoSansBengali-Regular.ttf')),
      pw.Font.ttf(await rootBundle.load('assets/fonts/NotoSansBengali-Bold.ttf')),
    );

/// Short enough for the sticker's title space.
String stickerTitle(String t) => t.length <= 22 ? t : '${t.substring(0, 21)}…';

/// A4 pages of 14 stickers (2 x 7 label sheets, or plain paper and scissors),
/// through the phone's print dialog (which can also save a PDF).
Future<void> printStickers({String title = '', int? examCode, int pages = 1}) async {
  final (regular, bold) = await _fonts();
  await Printing.layoutPdf(
    name: 'roll-marks-stickers',
    onLayout: (_) => buildStickerPdf(
        examCode: examCode, title: stickerTitle(title), pages: pages, regular: regular, bold: bold, rasterize: rasterizeLabel),
  );
}

/// One sticker on its own 99 x 38 mm page, shared as a PDF to put on an
/// answer script's cover page.
Future<void> shareSingleSticker({String title = '', int? examCode}) async {
  final (regular, bold) = await _fonts();
  final bytes = await buildStickerPdf(
      examCode: examCode, title: stickerTitle(title), single: true, regular: regular, bold: bold, rasterize: rasterizeLabel);
  final dir = await getTemporaryDirectory();
  final f = File('${dir.path}/roll-marks-sticker.pdf');
  await f.writeAsBytes(bytes, flush: true);
  await SharePlus.instance.share(ShareParams(files: [XFile(f.path)], subject: 'রোল ও নম্বরের স্টিকার'));
}
