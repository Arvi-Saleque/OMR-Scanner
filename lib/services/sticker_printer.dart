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
String stickerTitle(String t) => t.length <= 30 ? t : '${t.substring(0, 29)}…';

/// A4 pages of 30 small stickers (plain paper and scissors), through the
/// phone's print dialog (which can also save a PDF). [rollDigits]: how many
/// roll boxes to print (a website exam's roll length).
Future<void> printStickers({String title = '', int? examCode, int? rollDigits, int pages = 1}) async {
  final (regular, bold) = await _fonts();
  await Printing.layoutPdf(
    name: 'roll-marks-stickers',
    onLayout: (_) => buildStickerPdf(
        examCode: examCode,
        title: stickerTitle(title),
        rollDigits: rollDigits,
        pages: pages,
        regular: regular,
        bold: bold,
        rasterize: rasterizeLabel),
  );
}

/// One sticker on its own 62 x 26 mm page, shared as a PDF to put on an
/// answer script's cover page.
Future<void> shareSingleSticker({String title = '', int? examCode, int? rollDigits}) async {
  final (regular, bold) = await _fonts();
  final bytes = await buildStickerPdf(
      examCode: examCode,
      title: stickerTitle(title),
      rollDigits: rollDigits,
      single: true,
      regular: regular,
      bold: bold,
      rasterize: rasterizeLabel);
  final dir = await getTemporaryDirectory();
  final f = File('${dir.path}/roll-marks-sticker.pdf');
  await f.writeAsBytes(bytes, flush: true);
  await SharePlus.instance.share(ShareParams(files: [XFile(f.path)], subject: 'রোল ও নম্বরের স্টিকার'));
}
