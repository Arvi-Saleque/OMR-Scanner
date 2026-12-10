// A question paper that does not lie flat: its rows sit several mm away from
// where a flat page would put them, even though its corners line up.
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:omr_scanner/core/paper/paper_layout.dart';
import 'package:omr_scanner/core/paper/paper_scanner.dart';
import 'package:omr_scanner/core/scan/bubble_reader.dart' show GroupStatus;
import 'package:omr_scanner/core/scan/gray_image.dart';
import 'package:omr_scanner/core/sheet_layout.dart';

var px = 6.0; // px per mm
const pageW = 210.0, pageH = 297.0;

/// Draws a page: per question a stem line of "text" and a 2x2 block of
/// circled letters (a ring with a blob inside), the answer filled in.
/// [bend] moves everything printed by (dx, dy) mm at a page position.
(GrayImage, PaperLayout) page(
  List<int> answers,
  (double, double) Function(double x, double y) bend, {
  Set<int> faintInside = const {},
  Set<int> borderTick = const {},
  double penDark = 0.85,
  bool masks = false,
  Map<int, String> wrongWay = const {},
  Set<int> slashBeside = const {},
  Set<int> lostRings = const {},
}) {
  final w = (pageW * px).round(), h = (pageH * px).round();
  final flat = Float32List(w * h); // ink 0..1 on the flat page
  final pen = Float32List(w * h);
  void disc(Float32List m, double cx, double cy, double r, double v) {
    for (var y = ((cy - r) * px).floor(); y <= ((cy + r) * px).ceil(); y++) {
      for (var x = ((cx - r) * px).floor(); x <= ((cx + r) * px).ceil(); x++) {
        if (x < 0 || y < 0 || x >= w || y >= h) continue;
        final d = math.sqrt(math.pow(x / px - cx, 2) + math.pow(y / px - cy, 2));
        if (d <= r) m[y * w + x] = math.max(m[y * w + x], v);
      }
    }
  }

  void ring(double cx, double cy, double r) {
    for (var y = ((cy - r - 0.3) * px).floor(); y <= ((cy + r + 0.3) * px).ceil(); y++) {
      for (var x = ((cx - r - 0.3) * px).floor(); x <= ((cx + r + 0.3) * px).ceil(); x++) {
        final d = math.sqrt(math.pow(x / px - cx, 2) + math.pow(y / px - cy, 2));
        if ((d - r).abs() <= 0.15) flat[y * w + x] = 1;
      }
    }
  }

  void bar(double x0, double y0, double x1, double y1) {
    for (var y = (y0 * px).round(); y < (y1 * px).round(); y++) {
      for (var x = (x0 * px).round(); x < (x1 * px).round(); x++) {
        if ((x * 7 + y * 3) % 5 < 3) flat[y * w + x] = 1; // text-like texture
      }
    }
  }

  void line(double x0, double y0, double x1, double y1, double v) {
    const half = 0.18; // a 0.36 mm pen line
    final len = math.sqrt(math.pow(x1 - x0, 2) + math.pow(y1 - y0, 2));
    for (var y = ((math.min(y0, y1) - 1) * px).floor(); y <= ((math.max(y0, y1) + 1) * px).ceil(); y++) {
      for (var x = ((math.min(x0, x1) - 1) * px).floor(); x <= ((math.max(x0, x1) + 1) * px).ceil(); x++) {
        final t = (((x / px - x0) * (x1 - x0) + (y / px - y0) * (y1 - y0)) / (len * len)).clamp(0.0, 1.0);
        final d = math.sqrt(math.pow(x / px - x0 - t * (x1 - x0), 2) + math.pow(y / px - y0 - t * (y1 - y0), 2));
        if (d <= half) pen[y * w + x] = math.max(pen[y * w + x], v);
      }
    }
  }

  void slash(double cx, double cy, double r) => line(cx - 0.9 * r, cy + 0.8 * r, cx + 0.9 * r, cy - 0.8 * r, penDark);

  final questions = <PaperQuestion>[];
  const r = 1.6;
  for (var i = 0; i < answers.length; i++) {
    final col = i ~/ 9, row = i % 9;
    final x0 = 16 + col * 65.0, y0 = 30 + row * 28.0;
    bar(x0, y0, x0 + 55, y0 + 3.2); // stem, two lines
    bar(x0, y0 + 5.5, x0 + 40, y0 + 8.7);
    final centres = [(x0 + 3, y0 + 13.0), (x0 + 30, y0 + 13.0), (x0 + 3, y0 + 19.5), (x0 + 30, y0 + 19.5)];
    final bubbles = <PaperBubble>[];
    for (var j = 0; j < 4; j++) {
      final (cx, cy) = centres[j];
      // the website cut off the right-hand circles (and the text's first letter)
      final lost = lostRings.contains(i) && j.isOdd;
      if (!lost) {
        ring(cx, cy, r);
        disc(flat, cx + 0.2 * (j - 1.5), cy, 0.55, 1); // the printed letter
      }
      bar(cx + 3, cy - 1.4, cx + 18, cy + 1.4); // option text
      final odd = wrongWay[i];
      // with no circle printed, pupils fill a spot a little nearer the text,
      // some touching it
      if (answers[i] == j && odd == null && lost) disc(pen, cx + (i.isEven ? 1.2 : 1.8), cy + 0.9, r * 0.95, penDark);
      if (answers[i] == j && odd == null && !lost) disc(pen, cx, cy, r * 0.85, faintInside.contains(i) ? 0.5 : penDark);
      if (answers[i] == j && odd == 'slash') slash(cx, cy, r);
      if (answers[i] == j && odd == 'cross') {
        line(cx - 0.8 * r, cy - 0.8 * r, cx + 0.8 * r, cy + 0.8 * r, penDark);
        line(cx - 0.8 * r, cy + 0.8 * r, cx + 0.8 * r, cy - 0.8 * r, penDark);
      }
      if (answers[i] == j && odd == 'tick') {
        line(cx - 0.7 * r, cy, cx - 0.15 * r, cy + 0.7 * r, penDark);
        line(cx - 0.15 * r, cy + 0.7 * r, cx + 0.9 * r, cy - 0.9 * r, penDark);
      }
      if (answers[i] == j && odd == 'half') {
        for (var y = ((cy - r) * px).floor(); y <= (cy * px).floor(); y++) {
          for (var x = ((cx - r) * px).floor(); x <= ((cx + r) * px).ceil(); x++) {
            final d = math.sqrt(math.pow(x / px - cx, 2) + math.pow(y / px - cy, 2));
            if (d <= 0.85 * r) pen[y * w + x] = math.max(pen[y * w + x], penDark);
          }
        }
      }
      if (slashBeside.contains(i) && j == (answers[i] + 1) % 4) slash(cx, cy, r);
      if (borderTick.contains(i) && j == (answers[i] + 1) % 4) disc(pen, cx + r * 1.15, cy - r * 0.6, 0.5, 0.85);
      // ink share of the box on the blank page, as the website stores it
      var dark = 0, n = 0;
      for (var y = ((cy - r) * px).round(); y < ((cy + r) * px).round(); y++) {
        for (var x = ((cx - r) * px).round(); x < ((cx + r) * px).round(); x++) {
          n++;
          if (flat[y * w + x] > 0.5) dark++;
        }
      }
      // the printed shape, as the website stores it: 16x16 cells, set where print is
      List<bool>? mask;
      if (masks) {
        const m = PaperBubble.maskSize;
        mask = [
          for (var k = 0; k < m * m; k++)
            () {
              var ink = 0, all = 0;
              final x0 = cx - r + (k % m) * 2 * r / m, y0 = cy - r + (k ~/ m) * 2 * r / m;
              for (var y = (y0 * px).floor(); y < ((y0 + 2 * r / m) * px).ceil(); y++) {
                for (var x = (x0 * px).floor(); x < ((x0 + 2 * r / m) * px).ceil(); x++) {
                  all++;
                  if (flat[y * w + x] > 0.5) ink++;
                }
              }
              return ink > 0.15 * all;
            }(),
        ];
      }
      bubbles.add(PaperBubble(RectMm(cx - r, cy - r, 2 * r, 2 * r), dark / n, mask));
    }
    questions.add(PaperQuestion(bubbles));
  }
  // the corner squares
  for (final (cx, cy) in [(10.0, 10.0), (200.0, 10.0), (200.0, 287.0), (10.0, 287.0)]) {
    for (var y = ((cy - 4) * px).round(); y < ((cy + 4) * px).round(); y++) {
      for (var x = ((cx - 4) * px).round(); x < ((cx + 4) * px).round(); x++) {
        flat[y * w + x] = 1;
      }
    }
  }
  // the photo: print and pen moved by the bend
  final out = Uint8List(w * h);
  for (var y = 0; y < h; y++) {
    for (var x = 0; x < w; x++) {
      final (dx, dy) = bend(x / px, y / px);
      final sx = (x - dx * px).round(), sy = (y - dy * px).round();
      var v = 0.0;
      if (sx >= 0 && sy >= 0 && sx < w && sy < h) v = math.max(flat[sy * w + sx] * 0.85, pen[sy * w + sx]);
      out[y * w + x] = (235 * (1 - v)).round();
    }
  }
  final layout = PaperLayout(
    pageW: pageW,
    pageH: pageH,
    markerSize: 8,
    markers: const [Pt(10, 10), Pt(200, 10), Pt(200, 287), Pt(10, 287)],
    strip: const StripLayout(cells: 32, x0: 43, y: 287, pitch: 4, cell: 3),
    roll: const [RectMm(22, 6, 8, 9), RectMm(31, 6, 8, 9), RectMm(40, 6, 8, 9)],
    questions: questions,
  );
  return (GrayImage(w, h, out), layout);
}

void main() {
  final answers = [for (var i = 0; i < 27; i++) (i * 7 + i ~/ 3) % 4];

  (double, double) bulge(double x, double y) {
    final b = math.sin(y / pageH * math.pi) * (0.6 + 0.4 * math.sin(x / pageW * math.pi));
    return (1.5 * b, -5.5 * b);
  }

  test('flat page', () {
    final (im, layout) = page(answers, (x, y) => (0, 0));
    final q = readPaperBubbles(im, layout, px);
    expect([for (final r in q) r.value], answers);
  });

  test('bulging page: rows found several mm off', () {
    final (im, layout) = page(answers, bulge);
    final q = readPaperBubbles(im, layout, px);
    expect([for (final r in q) r.value], answers);
    final mid = q[4]; // middle of the first column
    expect(mid.dy, lessThan(-3));
  });

  test('page bulging the other way', () {
    final (im, layout) = page(answers, (x, y) {
      final (dx, dy) = bulge(x, y);
      return (-dx, -dy);
    });
    final q = readPaperBubbles(im, layout, px);
    expect([for (final r in q) r.value], answers);
  });

  test('only ink inside the circle counts', () {
    final (im, layout) = page(answers, bulge, borderTick: {2, 11, 20}, faintInside: {5});
    final q = readPaperBubbles(im, layout, px);
    for (final i in [2, 11, 20]) {
      expect(q[i].value, answers[i], reason: 'a tick on the next circle\'s border is not a mark (q${i + 1})');
    }
    expect(q[5].value, isNull, reason: 'a faint fill is shown to the teacher (${q[5].score})');
    expect(q[5].status, isNot(GroupStatus.blank));
  });

  test('a light pen: full fills still count', () {
    final (im, layout) = page(answers, bulge, penDark: 0.42);
    final q = readPaperBubbles(im, layout, px);
    expect([for (final r in q) r.value], answers, reason: '${q.map((r) => r.score[answers[r.index]].toStringAsFixed(2))}');
  });

  group('printed shapes known (new papers)', () {
    // a phone photo of a whole page has about 10 px per mm
    setUp(() => px = 10);
    tearDown(() => px = 6);

    test('full fills count, on a bent page and with a light pen', () {
      for (final dark in [0.85, 0.42]) {
        final (im, layout) = page(answers, bulge, masks: true, penDark: dark);
        final q = readPaperBubbles(im, layout, px, sourcePxPerMm: px);
        expect(
          [for (final r in q) r.value],
          answers,
          reason: 'pen $dark: ${q.map((r) => r.score.map((s) => s.toStringAsFixed(2)).join('/'))}',
        );
        expect(q.every((r) => r.status == GroupStatus.ok), isTrue);
      }
    });

    test('a tick, slash, cross or half fill is never an answer: the question is cancelled', () {
      final odd = {1: 'slash', 4: 'tick', 9: 'cross', 13: 'half', 17: 'slash', 22: 'half'};
      final (im, layout) = page(answers, bulge, masks: true, wrongWay: odd);
      final q = readPaperBubbles(im, layout, px, sourcePxPerMm: px);
      for (final i in odd.keys) {
        expect(q[i].value, isNull, reason: '${odd[i]} on q${i + 1}: ${q[i].score}');
        expect(q[i].status, GroupStatus.uncertain, reason: '${odd[i]} on q${i + 1}: ${q[i].score}');
      }
      for (var i = 0; i < answers.length; i++) {
        if (!odd.containsKey(i)) expect(q[i].value, answers[i], reason: 'q${i + 1}: ${q[i].score}');
      }
    });

    test('a circle that never printed: the fill beside its text counts, the blank one stays blank', () {
      // answers on the right-hand side (খ or ঘ) for the questions that lost their circles
      final lost = {2, 3, 10, 20};
      final want = [for (var i = 0; i < answers.length; i++) lost.contains(i) ? (i.isEven ? 1 : 3) : answers[i]];
      final (im, layout) = page(want, bulge, masks: true, lostRings: lost);
      expect(layout.questions[2].bubbles[1].ringPrinted, isFalse);
      expect(layout.questions[2].bubbles[0].ringPrinted, isTrue);
      final q = readPaperBubbles(im, layout, px, sourcePxPerMm: px);
      for (var i = 0; i < want.length; i++) {
        expect(q[i].value, want[i], reason: 'q${i + 1}: ${q[i].score}');
        expect(q[i].status, GroupStatus.ok, reason: 'q${i + 1}: ${q[i].score}');
      }
    });

    test('only a few questions answered: the fills still count', () {
      // most questions blank: their darkest circle is bare paper, which must
      // not be taken for the pen (it once turned every answer blank)
      final few = [for (var i = 0; i < answers.length; i++) i % 5 == 0 ? answers[i] : -1];
      for (final dark in [0.85, 0.42]) {
        final (im, layout) = page(few, bulge, masks: true, penDark: dark);
        final q = readPaperBubbles(im, layout, px, sourcePxPerMm: px);
        for (var i = 0; i < few.length; i++) {
          expect(q[i].value, few[i] < 0 ? null : few[i], reason: 'pen $dark q${i + 1}: ${q[i].score}');
          expect(q[i].status, few[i] < 0 ? GroupStatus.blank : GroupStatus.ok, reason: 'pen $dark q${i + 1}: ${q[i].score}');
        }
      }
    });

    test('a fill with a slash beside it is cancelled', () {
      final (im, layout) = page(answers, bulge, masks: true, slashBeside: {0, 7, 15, 26});
      final q = readPaperBubbles(im, layout, px, sourcePxPerMm: px);
      for (final i in [0, 7, 15, 26]) {
        expect(q[i].status, GroupStatus.multiple, reason: 'q${i + 1}: ${q[i].score}');
      }
    });
  });
}
