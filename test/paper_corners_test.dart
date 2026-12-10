import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:omr_scanner/core/paper/code_strip.dart';
import 'package:omr_scanner/core/paper/paper_layout.dart';
import 'package:omr_scanner/core/paper/paper_scanner.dart';
import 'package:omr_scanner/core/scan/gray_image.dart';
import 'package:omr_scanner/core/sheet_layout.dart';

/// A photo of a question paper (exam 104, set 2) lying on another sheet: the
/// page sits at an offset on a larger grey desk. [extra] adds black squares
/// outside the page (another sheet's corners, in photo mm), [faintCorner]
/// prints that corner square only light grey.
(GrayImage, PaperLayout) photo({List<(double, double)> extra = const [], int? faintCorner}) {
  const px = 6.0, offX = 40.0, offY = 30.0, w = 290.0, h = 360.0;
  final W = (w * px).round(), H = (h * px).round();
  final data = Uint8List(W * H)..fillRange(0, W * H, 120);
  void rect(double x0, double y0, double x1, double y1, int v) {
    for (var y = (y0 * px).round(); y < (y1 * px).round(); y++) {
      for (var x = (x0 * px).round(); x < (x1 * px).round(); x++) {
        if (x >= 0 && y >= 0 && x < W && y < H) data[y * W + x] = v;
      }
    }
  }

  void ring(double cx, double cy, double r) {
    for (var y = ((cy - r - 1) * px).floor(); y <= ((cy + r + 1) * px).ceil(); y++) {
      for (var x = ((cx - r - 1) * px).floor(); x <= ((cx + r + 1) * px).ceil(); x++) {
        final d = math.sqrt(math.pow(x / px - cx, 2) + math.pow(y / px - cy, 2));
        if (d <= r && d >= r - 0.3) data[y * W + x] = 20;
      }
    }
  }

  rect(offX, offY, offX + 210, offY + 297, 235); // the page
  const markers = [Pt(10, 10), Pt(200, 10), Pt(200, 287), Pt(10, 287)];
  for (var i = 0; i < 4; i++) {
    final m = markers[i];
    rect(offX + m.x - 4, offY + m.y - 4, offX + m.x + 4, offY + m.y + 4, i == faintCorner ? 150 : 15);
  }
  const strip = StripLayout(cells: 32, x0: 43, y: 287, pitch: 4, cell: 3);
  final bits = stripBits(104, 1);
  for (var i = 0; i < strip.cells; i++) {
    if (bits[i] == 0) continue;
    final c = strip.center(i);
    rect(offX + c.x - 1.5, offY + c.y - 1.5, offX + c.x + 1.5, offY + c.y + 1.5, 15);
  }
  final questions = <PaperQuestion>[];
  for (var i = 0; i < 30; i++) {
    final x0 = 20 + (i ~/ 10) * 62.0, y0 = 40 + (i % 10) * 22.0;
    final bubbles = <PaperBubble>[];
    for (var j = 0; j < 4; j++) {
      final cx = x0 + (j.isOdd ? 28 : 0), cy = y0 + (j >= 2 ? 7 : 0);
      ring(offX + cx, offY + cy, 1.8);
      rect(offX + cx + 3, offY + cy - 1.2, offX + cx + 20, offY + cy + 1.2, 40); // option text
      bubbles.add(PaperBubble(RectMm(cx - 1.8, cy - 1.8, 3.6, 3.6), 0.2));
    }
    questions.add(PaperQuestion(bubbles));
  }
  for (final (x, y) in extra) {
    rect(x - 4, y - 4, x + 4, y + 4, 15);
  }
  final layout = PaperLayout(
    pageW: 210,
    pageH: 297,
    markerSize: 8,
    markers: markers,
    strip: strip,
    roll: const [RectMm(22, 6, 8, 9), RectMm(31, 6, 8, 9), RectMm(40, 6, 8, 9)],
    questions: questions,
  );
  return (GrayImage(W, H, data), layout);
}

void main() {
  PaperReading read(GrayImage g, PaperLayout layout) =>
      scanPaper(g, (c) => c.examCode == 104 ? layout : null, layout, pxPerMm: 8);

  test('a plain photo reads', () {
    final (g, layout) = photo();
    expect(read(g, layout).code, const StripCode(104, 1));
  });

  test("another sheet's corner square beside the page is not taken for the page's", () {
    // the sheet underneath peeks out right of the page, its square further
    // out than the page's own top-right one
    final (g, layout) = photo(extra: [(275, 20)]);
    final r = read(g, layout);
    expect(r.code, const StripCode(104, 1));
    expect(r.questions.every((q) => q.dx.abs() < 1 && q.dy.abs() < 1), isTrue,
        reason: r.questions.map((q) => '(${q.dx.toStringAsFixed(1)},${q.dy.toStringAsFixed(1)})').join(' '));
  });

  test('a corner square printed faintly is still found', () {
    final (g, layout) = photo(faintCorner: 0);
    final r = read(g, layout);
    expect(r.code, const StripCode(104, 1));
    expect(r.questions.every((q) => q.dx.abs() < 1 && q.dy.abs() < 1), isTrue);
  });
}
