import 'dart:typed_data';

import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:qr/qr.dart';

import 'sheet_layout.dart';

/// Text pre-rendered to a PNG by a shaping-capable engine (Flutter's text
/// layout). The `pdf` package does not shape Bengali conjuncts, so in the app
/// every label containing them is rasterised; plain glyphs (digits, ক খ গ ঘ)
/// are drawn as vector text.
class RasterText {
  final Uint8List png;
  final double widthMm;
  final double heightMm;
  const RasterText(this.png, this.widthMm, this.heightMm);
}

typedef TextRasterizer = Future<RasterText?> Function(TextLabel label);

const _ink = PdfColor.fromInt(0xFF111111);

/// Header/frames are printed in a red tint (like board sheets); bubble
/// contents in light grey so they barely register as ink when scanned.
const _frameColor = PdfColor.fromInt(0xFFD6336C);
const _bubbleText = PdfColor.fromInt(0xFFC4C4C4);

Future<Uint8List> buildSheetPdf(
  SheetLayout layout, {
  required pw.Font regular,
  required pw.Font bold,
  TextRasterizer? rasterize,
}) async {
  final mm = PdfPageFormat.mm;
  final doc = pw.Document(title: layout.config.examTitle);

  final rendered = <TextLabel, RasterText?>{};
  if (rasterize != null) {
    for (final l in layout.labels) {
      if (l.text.isNotEmpty) rendered[l] = await rasterize(l);
    }
  }

  final qr = QrImage(QrCode.fromData(
    data: layout.config.toQrPayload(),
    errorCorrectLevel: QrErrorCorrectLevel.M,
  ));

  pw.Widget text(String t, double sizeMm, {bool isBold = false, PdfColor color = _ink}) =>
      pw.Text(t,
          style: pw.TextStyle(
              font: isBold ? bold : regular, fontSize: sizeMm * mm, color: color));

  pw.Widget at(double x, double y, double w, double h, pw.Widget child) =>
      pw.Positioned(
          left: x * mm,
          top: y * mm,
          child: pw.SizedBox(width: w * mm, height: h * mm, child: child));

  final children = <pw.Widget>[
    // Vector shapes: markers, timing marks, frames, bubbles, QR.
    pw.Positioned.fill(
      child: pw.CustomPaint(
        painter: (PdfGraphics g, PdfPoint size) {
          double py(double y) => (SheetLayout.pageH - y) * mm;
          void fillRect(RectMm r, PdfColor c) {
            g
              ..setFillColor(c)
              ..drawRect(r.x * mm, py(r.y + r.h), r.w * mm, r.h * mm)
              ..fillPath();
          }

          for (final r in layout.markers) {
            fillRect(r, _ink);
          }
          for (final r in layout.timingMarks) {
            fillRect(r, _ink);
          }
          g
            ..setStrokeColor(_frameColor)
            ..setLineWidth(0.35 * mm);
          for (final r in layout.frames) {
            g
              ..drawRRect(r.x * mm, py(r.y + r.h), r.w * mm, r.h * mm, 1.5 * mm, 1.5 * mm)
              ..strokePath();
          }
          // Name / class writing lines.
          g.setLineWidth(0.2 * mm);
          for (final l in [(52.0, 36.5, 164.0), (34.0, 42.0, 92.0), (110.0, 42.0, 164.0)]) {
            g
              ..moveTo(l.$1 * mm, py(l.$2 + 1))
              ..lineTo(l.$3 * mm, py(l.$2 + 1))
              ..strokePath();
          }

          g
            ..setStrokeColor(_ink)
            ..setLineWidth(0.25 * mm);
          for (final grp in layout.groups) {
            for (final b in grp.bubbles) {
              g
                ..drawEllipse(b.center.x * mm, py(b.center.y),
                    SheetLayout.bubbleRadius * mm, SheetLayout.bubbleRadius * mm)
                ..strokePath();
            }
          }

          final q = layout.qrRect;
          final cell = q.w / qr.moduleCount;
          g.setFillColor(_ink);
          for (var yy = 0; yy < qr.moduleCount; yy++) {
            for (var xx = 0; xx < qr.moduleCount; xx++) {
              if (qr.isDark(yy, xx)) {
                g.drawRect((q.x + xx * cell) * mm, py(q.y + (yy + 1) * cell),
                    cell * mm + 0.05, cell * mm + 0.05);
              }
            }
          }
          g.fillPath();
        },
      ),
    ),
  ];

  // Light labels inside the bubbles.
  const bubbleFont = 2.4;
  for (final grp in layout.groups) {
    for (final b in grp.bubbles) {
      children.add(at(b.center.x - 2, b.center.y - bubbleFont * 0.75, 4, bubbleFont * 1.5,
          pw.Center(child: text(b.label, bubbleFont, color: _bubbleText))));
    }
  }

  for (final l in layout.labels) {
    if (l.text.isEmpty) continue;
    final r = rendered[l];
    final h = l.sizeMm * 1.6;
    final left = switch (l.align) {
      TextAlignMm.left => l.anchor.x,
      TextAlignMm.center => l.anchor.x - l.width / 2,
      TextAlignMm.right => l.anchor.x - l.width,
    };
    final pw.Widget content;
    if (r != null) {
      content = pw.Image(pw.MemoryImage(r.png),
          width: r.widthMm * mm, height: r.heightMm * mm);
    } else {
      content = text(l.text, l.sizeMm, isBold: l.bold);
    }
    children.add(at(
      left,
      l.anchor.y - h / 2,
      l.width,
      h,
      pw.Align(
        alignment: switch (l.align) {
          TextAlignMm.left => pw.Alignment.centerLeft,
          TextAlignMm.center => pw.Alignment.center,
          TextAlignMm.right => pw.Alignment.centerRight,
        },
        child: content,
      ),
    ));
  }

  doc.addPage(pw.Page(
    pageFormat: PdfPageFormat.a4,
    margin: pw.EdgeInsets.zero,
    build: (_) => pw.Stack(children: children),
  ));
  return doc.save();
}
