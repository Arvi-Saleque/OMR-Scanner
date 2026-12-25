import 'dart:typed_data';

import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import '../sheet_layout.dart';
import '../sheet_pdf.dart' show RasterText, TextRasterizer;
import 'sticker_layout.dart';

const _ink = PdfColor.fromInt(0xFF111111);
const _box = PdfColor.fromInt(0xFF000000 | StickerLayout.boxGrey << 16 | StickerLayout.boxGrey << 8 | StickerLayout.boxGrey);
const _faint = PdfColor.fromInt(0xFF9A9A9A);
const _cut = PdfColor.fromInt(0xFFBBBBBB);

/// Stickers as a PDF: the small sticker (layout 2).
///
/// [single]: one sticker on a 62 x 26 mm page, to put into a document the
/// teacher prints themselves (an answer script's cover page, say).
/// Otherwise A4 pages of 30 (3 x 10), with light cut lines round each.
///
/// [examCode]: a Shifat's Tale exam's CQ strip code; null for plain stickers.
/// [rollDigits]: the exam's roll length (the last digits of the student ID);
/// only that many roll boxes are printed. Null: all six.
Future<Uint8List> buildStickerPdf({
  int? examCode,
  String title = '',
  int? rollDigits,
  int pages = 1,
  bool single = false,
  required pw.Font regular,
  required pw.Font bold,
  TextRasterizer? rasterize,
}) async {
  final mm = PdfPageFormat.mm;
  final labels = StickerLayoutV2.labels(title: title, rollDigits: rollDigits);
  final rendered = <TextLabel, RasterText?>{};
  if (rasterize != null) {
    for (final l in labels) {
      rendered[l] = await rasterize(l);
    }
  }
  final bits = StickerLayoutV2.stripFor(examCode);

  List<pw.Widget> sticker(Pt o, double pageH) {
    final children = <pw.Widget>[
      pw.Positioned.fill(
        child: pw.CustomPaint(
          painter: (PdfGraphics g, PdfPoint size) {
            double px(double x) => (o.x + x) * mm;
            double py(double y) => (pageH - o.y - y) * mm;
            void fill(RectMm r) => g.drawRect(px(r.x), py(r.y + r.h), r.w * mm, r.h * mm);

            g.setFillColor(_ink);
            for (final r in StickerLayoutV2.markerRects) {
              fill(r);
            }
            final s = StickerLayoutV2.strip;
            for (var i = 0; i < bits.length; i++) {
              if (bits[i] == 0) continue;
              final c = s.center(i);
              fill(RectMm(c.x - s.cell / 2, c.y - s.cell / 2, s.cell, s.cell));
            }
            g.fillPath();

            g
              ..setStrokeColor(_box)
              ..setLineWidth(StickerLayout.boxLine * mm);
            for (final r in [...StickerLayoutV2.printedRoll(rollDigits ?? StickerLayoutV2.rollPlaces), ...StickerLayoutV2.marks, StickerLayoutV2.half]) {
              g
                ..drawRRect(px(r.x), py(r.y + r.h), r.w * mm, r.h * mm, 0.6 * mm, 0.6 * mm)
                ..strokePath();
            }
            final (x1, y, x2) = StickerLayoutV2.signLine;
            g
              ..setStrokeColor(_faint)
              ..setLineWidth(0.2 * mm)
              ..moveTo(px(x1), py(y))
              ..lineTo(px(x2), py(y))
              ..strokePath();
          },
        ),
      ),
    ];
    for (final l in labels) {
      final r = rendered[l];
      final h = l.sizeMm * 1.6;
      final left = switch (l.align) {
        TextAlignMm.left => l.anchor.x,
        TextAlignMm.center => l.anchor.x - l.width / 2,
        TextAlignMm.right => l.anchor.x - l.width,
      };
      final content = r != null
          ? pw.Image(pw.MemoryImage(r.png), width: r.widthMm * mm, height: r.heightMm * mm)
          : pw.Text(l.text,
              style: pw.TextStyle(font: l.bold ? bold : regular, fontSize: l.sizeMm * mm, color: _ink));
      children.add(pw.Positioned(
        left: (o.x + left) * mm,
        top: (o.y + l.anchor.y - h / 2) * mm,
        child: pw.SizedBox(
          width: l.width * mm,
          height: h * mm,
          child: pw.Align(
            alignment: switch (l.align) {
              TextAlignMm.left => pw.Alignment.centerLeft,
              TextAlignMm.center => pw.Alignment.center,
              TextAlignMm.right => pw.Alignment.centerRight,
            },
            child: content,
          ),
        ),
      ));
    }
    return children;
  }

  final doc = pw.Document(title: title.isEmpty ? 'OMR stickers' : title);
  if (single) {
    doc.addPage(pw.Page(
      pageFormat: const PdfPageFormat(StickerLayoutV2.w * PdfPageFormat.mm, StickerLayoutV2.h * PdfPageFormat.mm),
      margin: pw.EdgeInsets.zero,
      build: (_) => pw.Stack(children: sticker(const Pt(0, 0), StickerLayoutV2.h)),
    ));
    return doc.save();
  }

  // Light dashed cut lines round each sticker.
  final cutLines = pw.Positioned.fill(
    child: pw.CustomPaint(
      painter: (PdfGraphics g, PdfPoint size) {
        double py(double y) => (StickerSheetV2.pageH - y) * mm;
        g
          ..setStrokeColor(_cut)
          ..setLineWidth(0.15 * mm)
          ..setLineDashPattern([1.5 * mm, 1.5 * mm]);
        for (var k = 0; k < StickerSheetV2.perPage; k++) {
          final o = StickerSheetV2.origin(k);
          g
            ..drawRect(o.x * mm, py(o.y + StickerLayoutV2.h), StickerLayoutV2.w * mm, StickerLayoutV2.h * mm)
            ..strokePath();
        }
      },
    ),
  );
  for (var p = 0; p < pages; p++) {
    doc.addPage(pw.Page(
      pageFormat: PdfPageFormat.a4,
      margin: pw.EdgeInsets.zero,
      build: (_) => pw.Stack(children: [
        cutLines,
        for (var k = 0; k < StickerSheetV2.perPage; k++) ...sticker(StickerSheetV2.origin(k), StickerSheetV2.pageH),
      ]),
    ));
  }
  return doc.save();
}
