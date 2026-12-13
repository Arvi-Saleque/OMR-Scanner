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

/// Stickers as a PDF.
///
/// [single]: one sticker on a 99 x 38 mm page, to put into a document the
/// teacher prints themselves (an answer script's cover page, say).
/// Otherwise A4 pages of 14, placed like 2 x 7 label sheets, with light cut
/// lines for plain paper.
///
/// [examCode]: a Shifat's Tale exam's CQ strip code; null for plain stickers.
Future<Uint8List> buildStickerPdf({
  int? examCode,
  String title = '',
  int pages = 1,
  bool single = false,
  required pw.Font regular,
  required pw.Font bold,
  TextRasterizer? rasterize,
}) async {
  final mm = PdfPageFormat.mm;
  final labels = StickerLayout.labels(title: title);
  final rendered = <TextLabel, RasterText?>{};
  if (rasterize != null) {
    for (final l in labels) {
      rendered[l] = await rasterize(l);
    }
  }
  final bits = StickerLayout.stripFor(examCode);

  List<pw.Widget> sticker(Pt o, double pageH) {
    final children = <pw.Widget>[
      pw.Positioned.fill(
        child: pw.CustomPaint(
          painter: (PdfGraphics g, PdfPoint size) {
            double px(double x) => (o.x + x) * mm;
            double py(double y) => (pageH - o.y - y) * mm;
            void fill(RectMm r) => g.drawRect(px(r.x), py(r.y + r.h), r.w * mm, r.h * mm);

            g.setFillColor(_ink);
            for (final r in StickerLayout.markerRects) {
              fill(r);
            }
            final s = StickerLayout.strip;
            for (var i = 0; i < bits.length; i++) {
              if (bits[i] == 0) continue;
              final c = s.center(i);
              fill(RectMm(c.x - s.cell / 2, c.y - s.cell / 2, s.cell, s.cell));
            }
            g.fillPath();

            g
              ..setStrokeColor(_box)
              ..setLineWidth(StickerLayout.boxLine * mm);
            for (final r in [...StickerLayout.roll, ...StickerLayout.marks]) {
              g
                ..drawRRect(px(r.x), py(r.y + r.h), r.w * mm, r.h * mm, 0.8 * mm, 0.8 * mm)
                ..strokePath();
            }
            final (x1, y, x2) = StickerLayout.signLine;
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
      pageFormat: const PdfPageFormat(StickerLayout.w * PdfPageFormat.mm, StickerLayout.h * PdfPageFormat.mm),
      margin: pw.EdgeInsets.zero,
      build: (_) => pw.Stack(children: sticker(const Pt(0, 0), StickerLayout.h)),
    ));
    return doc.save();
  }

  // Light cut lines along the label edges (on label paper they fall on the
  // die cuts and do not show).
  final cutLines = pw.Positioned.fill(
    child: pw.CustomPaint(
      painter: (PdfGraphics g, PdfPoint size) {
        double py(double y) => (StickerSheet.pageH - y) * mm;
        g
          ..setStrokeColor(_cut)
          ..setLineWidth(0.15 * mm)
          ..setLineDashPattern([2 * mm, 2 * mm]);
        for (var r = 0; r <= StickerSheet.rows; r++) {
          final y = StickerSheet.top + r * StickerSheet.rowPitch;
          g
            ..moveTo(0, py(y))
            ..lineTo(StickerSheet.pageW * mm, py(y))
            ..strokePath();
        }
        for (var c = 0; c < StickerSheet.cols; c++) {
          for (final x in [StickerSheet.left + c * StickerSheet.colPitch, StickerSheet.left + c * StickerSheet.colPitch + 99.1]) {
            g
              ..moveTo(x * mm, py(StickerSheet.top))
              ..lineTo(x * mm, py(StickerSheet.top + StickerSheet.rows * StickerSheet.rowPitch))
              ..strokePath();
          }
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
        for (var k = 0; k < StickerSheet.perPage; k++) ...sticker(StickerSheet.origin(k), StickerSheet.pageH),
      ]),
    ));
  }
  return doc.save();
}
