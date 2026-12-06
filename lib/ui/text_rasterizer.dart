import 'dart:ui' as ui;

import 'package:flutter/painting.dart';

import '../core/sheet_layout.dart';
import '../core/sheet_pdf.dart';

const banglaFontFamily = 'NotoSansBengali';

/// Renders a sheet label with Flutter's text engine (which shapes Bengali
/// conjuncts and vowel signs correctly) into a high-resolution PNG for the PDF.
Future<RasterText?> rasterizeLabel(TextLabel label, {double dpi = 600}) async {
  final pxPerMm = dpi / 25.4;
  final tp = TextPainter(
    text: TextSpan(
      text: label.text,
      style: TextStyle(
        fontFamily: banglaFontFamily,
        fontSize: label.sizeMm * pxPerMm,
        fontWeight: label.bold ? FontWeight.w700 : FontWeight.w400,
        color: const Color(0xFF111111),
      ),
    ),
    textDirection: TextDirection.ltr,
    maxLines: 1,
  )..layout();
  final w = tp.width.ceil(), h = tp.height.ceil();
  if (w == 0 || h == 0) return null;
  final recorder = ui.PictureRecorder();
  tp.paint(Canvas(recorder), Offset.zero);
  final image = await recorder.endRecording().toImage(w, h);
  final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
  image.dispose();
  tp.dispose();
  if (bytes == null) return null;
  return RasterText(bytes.buffer.asUint8List(), w / pxPerMm, h / pxPerMm);
}
