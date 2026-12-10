import 'dart:math' as math;
import 'dart:typed_data';

import '../scan/bubble_reader.dart' show GroupStatus;
import '../scan/gray_image.dart';
import '../scan/homography.dart';
import '../scan/marker_detector.dart';
import '../scan/omr_scanner.dart' show ScanException;
import '../sheet_layout.dart';
import 'code_strip.dart';
import 'digit_reader.dart';
import 'paper_layout.dart';

/// Thresholds for reading pen marks on a question paper. A bubble's score is
/// how much darker the inside of its circle is than the printed letter alone,
/// relative to the room left: (dark - print) / (1 - print), 0..1. Only the
/// inside of the circle counts, as on the OMR sheet: a mark on the border or
/// outside it is not read.
class PaperReadOptions {
  /// Score of a filled bubble.
  final double filled;

  /// Score that needs a human look (a light or partial fill).
  final double partial;

  /// Score of any pen mark (board rule: an answer plus another mark in the
  /// row cancels the question).
  final double stray;

  const PaperReadOptions({this.filled = 0.3, this.partial = 0.15, this.stray = 0.2});
}

class QuestionReading {
  final int index;

  /// Pen score per bubble (ক খ গ ঘ).
  final List<double> score;
  final List<int> marked;
  final List<int> touched;
  final GroupStatus status;
  final int? bestGuess;

  /// Where the row was found, relative to the layout (mm). A page that does
  /// not lie flat moves rows by a few mm even when its corners line up.
  final double dx, dy;

  const QuestionReading(
    this.index,
    this.score,
    this.marked,
    this.touched,
    this.status,
    this.bestGuess, {
    this.dx = 0,
    this.dy = 0,
  });

  QuestionReading at(double dx, double dy) =>
      QuestionReading(index, score, marked, touched, status, bestGuess, dx: dx, dy: dy);

  /// Option index when the reading is unambiguous.
  int? get value => status == GroupStatus.ok ? marked.single : null;

  bool get needsReview => status == GroupStatus.uncertain || status == GroupStatus.multiple;
}

class PaperReading {
  final StripCode code;
  final PaperLayout layout;
  final List<QuestionReading> questions;

  /// The three roll boxes, left to right.
  final List<DigitReading> rollDigits;

  /// The roll boxes at higher resolution, to show the teacher when unsure.
  final GrayImage rollImage;

  /// Straightened page.
  final GrayImage warped;
  final double pxPerMm;

  const PaperReading(this.code, this.layout, this.questions, this.rollDigits, this.rollImage, this.warped, this.pxPerMm);

  /// The roll number when every written box was read with confidence and no
  /// box was skipped in between; otherwise null (the teacher types it).
  String? get roll {
    final written = [for (final d in rollDigits) !d.empty];
    final first = written.indexOf(true), last = written.lastIndexOf(true);
    if (first < 0) return null;
    final digits = rollDigits.sublist(first, last + 1);
    if (digits.any((d) => d.empty || d.value == null)) return null;
    return normalizeRoll(digits.map((d) => d.value).join());
  }

  /// Best guess for the roll even when unsure ('' when nothing is written).
  String get rollGuess => rollDigits.where((d) => !d.empty).map((d) => d.value ?? d.guess).join();

  List<QuestionReading> get needsReview => questions.where((q) => q.needsReview).toList();
}

/// "007" and "7" are the same student.
String normalizeRoll(String digits) {
  final t = digits.replaceFirst(RegExp(r'^0+'), '');
  return t.isEmpty && digits.isNotEmpty ? '0' : t;
}

/// Finds the printed code strip: tries the four ways the page can be turned.
/// Returns the code and the marker order (top-left first) that matched.
(StripCode, List<Pt>)? findStrip(GrayImage photo, List<Pt> found, PaperLayout layout) {
  for (var rot = 0; rot < 4; rot++) {
    final pts = [for (var i = 0; i < 4; i++) found[(i + rot) % 4]];
    final h = Homography.fromPoints(layout.markers, pts);
    final code = decodeStrip(readStripBits(photo, h, layout.strip));
    if (code != null) return (code, pts);
  }
  return null;
}

/// Samples the strip cells through [h] (page mm → photo px).
List<int> readStripBits(GrayImage photo, Homography h, StripLayout s) {
  double mean(double cx, double cy, double half) {
    var sum = 0.0, n = 0;
    for (var dy = -half; dy <= half + 1e-9; dy += half / 2) {
      for (var dx = -half; dx <= half + 1e-9; dx += half / 2) {
        final p = h.map(cx + dx, cy + dy);
        sum += photo.sample(p.x, p.y);
        n++;
      }
    }
    return sum / n;
  }

  final dark = <double>[];
  for (var i = 0; i < s.cells; i++) {
    final c = s.center(i);
    final cell = mean(c.x, c.y, s.cell * 0.25);
    // blank paper just below the strip, for the local brightness
    final paper = math.max(mean(c.x, c.y + s.cell * 0.95, s.cell * 0.2), 1.0);
    dark.add(1 - cell / paper);
  }
  // Threshold between the known guard cells: 1 0 ... 0 1.
  final one = (dark[0] + dark[s.cells - 1]) / 2, zero = (dark[1] + dark[s.cells - 2]) / 2;
  if (one - zero < 0.2) return List.filled(s.cells, 0);
  final t = (one + zero) / 2;
  return [for (final d in dark) d > t ? 1 : 0];
}

/// How well the layout's printed circles sit on dark rings in the photo
/// through [h] (page mm to photo px): ring darker than just outside it.
/// A ring fit at which the corners are taken as right (wrong corners stay
/// under 0.01; right ones on real photos measured 0.018 to 0.09).
const _goodFit = 0.015;

double _ringFit(GrayImage photo, Homography h, PaperLayout layout) {
  var sum = 0.0, n = 0;
  for (final q in layout.questions) {
    for (final b in q.bubbles) {
      if (!b.ringPrinted) continue;
      final r = math.min(b.rect.w, b.rect.h) / 2;
      var on = 0.0, off = 0.0;
      for (var k = 0; k < 12; k++) {
        final c = math.cos(k * math.pi / 6), s = math.sin(k * math.pi / 6);
        final p = h.map(b.rect.cx + c * r * 0.94, b.rect.cy + s * r * 0.94);
        final o = h.map(b.rect.cx + c * r * 1.45, b.rect.cy + s * r * 1.45);
        on += photo.sample(p.x, p.y);
        off += photo.sample(o.x, o.y);
      }
      sum += (off - on) / math.max(off, 1.0);
      n++;
    }
  }
  return n == 0 ? 0 : sum / n;
}

Iterable<(StripCode, List<Pt>)> _stripsFromThree(GrayImage photo, PaperLayout layout) sync* {
  final m = layout.markers;
  for (final (tri, side) in markerTriples(photo)) {
    for (var missing = 0; missing < 4; missing++) {
      // the page's other three corners, clockwise from the one after it
      final known = [for (var k = 1; k <= 3; k++) (missing + k) % 4];
      for (var start = 0; start < 3; start++) {
        final dst = [for (var k = 0; k < 3; k++) tri[(start + k) % 3]];
        final guess = _affineFourth([for (final i in known) m[i]], dst, m[missing]);
        if (guess == null) continue;
        // the photo's perspective puts it up to a few squares off the guess,
        // where it still shows, only faint: try the darkest spots there
        final spots = <(double, Pt)>[];
        final step = side / 3;
        final reach = 4 * side;
        double box(double x, double y) {
          var sum = 0.0;
          for (var v = -0.3; v <= 0.31; v += 0.3) {
            for (var u = -0.3; u <= 0.31; u += 0.3) {
              sum += photo.sample(x + u * side, y + v * side);
            }
          }
          return sum / 9;
        }

        for (var dy = -reach; dy <= reach; dy += step) {
          for (var dx = -reach; dx <= reach; dx += step) {
            final x = guess.x + dx, y = guess.y + dy;
            final v = box(x, y);
            // darker than the paper a square away all round
            final around = [box(x - side, y), box(x + side, y), box(x, y - side), box(x, y + side)].reduce(math.max);
            if (v < 0.8 * around) spots.add((v / around, Pt(x, y)));
          }
        }
        spots.sort((a, b) => a.$1.compareTo(b.$1));
        final tries = [guess];
        for (final (_, p) in spots) {
          if (tries.length >= 6) break;
          if (tries.skip(1).every((q) => (q.x - p.x).abs() > side || (q.y - p.y).abs() > side)) tries.add(p);
        }
        for (final p in tries) {
          final pts = List<Pt>.filled(4, p);
          for (var k = 0; k < 3; k++) {
            pts[known[k]] = dst[k];
          }
          final code = decodeStrip(readStripBits(photo, Homography.fromPoints(m, pts), layout.strip));
          if (code != null) yield (code, pts);
        }
      }
    }
  }
}

/// Where [q] goes under the affine map that takes [src] to [dst] (3 points).
Pt? _affineFourth(List<Pt> src, List<Pt> dst, Pt q) {
  final x1 = src[1].x - src[0].x, y1 = src[1].y - src[0].y;
  final x2 = src[2].x - src[0].x, y2 = src[2].y - src[0].y;
  final det = x1 * y2 - x2 * y1;
  if (det.abs() < 1e-9) return null;
  // q - src0 = a * (src1 - src0) + b * (src2 - src0)
  final qx = q.x - src[0].x, qy = q.y - src[0].y;
  final a = (qx * y2 - x2 * qy) / det, b = (x1 * qy - qx * y1) / det;
  return Pt(
    dst[0].x + a * (dst[1].x - dst[0].x) + b * (dst[2].x - dst[0].x),
    dst[0].y + a * (dst[1].y - dst[0].y) + b * (dst[2].y - dst[0].y),
  );
}

/// Full pipeline for a question paper photo. [layoutFor] gives the layout of
/// the set printed on this paper, or null when the strip names another exam.
PaperReading scanPaper(
  GrayImage photo,
  PaperLayout? Function(StripCode code) layoutFor,
  PaperLayout anyLayout, {
  DigitModel? digits,
  double pxPerMm = 8,
  PaperReadOptions options = const PaperReadOptions(),
}) {
  final found = detectMarkers(photo);
  var strip = found == null ? null : findStrip(photo, found, anyLayout);
  // Another sheet under or beside the page can show its own corner squares,
  // or one of the page's squares is covered, torn or printed too faintly.
  // Then try every four (and every three, the fourth put where the page's
  // shape says): the code strip runs along the bottom edge, so it reads
  // whenever the two bottom corners are right; of those, keep the one whose
  // printed circles sit where the layout puts them. The strip can read
  // through a wrong top corner too, so a strip whose circles hardly line up
  // gets the same search, and keeps its corners unless others fit better.
  double fitOf((StripCode, List<Pt>) s) {
    final layout = layoutFor(s.$1);
    return layout == null ? 0 : _ringFit(photo, Homography.fromPoints(layout.markers, s.$2), layout);
  }

  final initial = strip;
  final firstFit = initial == null || layoutFor(initial.$1) == null ? 0.0 : fitOf(initial);
  if (strip == null || (layoutFor(strip.$1) != null && firstFit < _goodFit)) {
    var best = firstFit;
    void consider((StripCode, List<Pt>)? s) {
      if (s == null) return;
      final layout = layoutFor(s.$1);
      if (layout == null) {
        strip ??= s;
        return;
      }
      final fit = fitOf(s);
      if (fit > best) {
        best = fit;
        strip = s;
      }
    }

    for (final quad in markerQuads(photo).take(80)) {
      consider(findStrip(photo, quad, anyLayout));
    }
    for (final s in _stripsFromThree(photo, anyLayout)) {
      consider(s);
    }
    // a code misread through wrong corners lines up no circles; with
    // nothing better, the first reading stays (the review shows the result)
    if (strip != null && !identical(strip, initial) && layoutFor(strip!.$1) != null && best < 0.01) strip = initial;
  }
  if (strip == null && found == null) {
    throw const ScanException('প্রশ্নপত্রের চার কোণার কালো চিহ্ন পাওয়া যায়নি। পুরো পাতা ফ্রেমে রেখে আবার ছবি তুলুন।');
  }
  if (strip == null) {
    throw const ScanException('নিচের কোড পড়া যায়নি। পাতাটা সমান করে, আলোতে রেখে আবার ছবি তুলুন।');
  }
  final (code, pts) = strip!;
  final layout = layoutFor(code);
  if (layout == null) {
    throw ScanException('এই খাতাটা অন্য পরীক্ষার (কোড ${code.examCode})।');
  }

  final warped = warpSheet(photo, pts, layout.markers, pxPerMm, pageW: layout.pageW, pageH: layout.pageH);
  // the photo's own sharpness: pixels per mm along the page's edges
  double len(Pt a, Pt b) => math.sqrt(math.pow(a.x - b.x, 2) + math.pow(a.y - b.y, 2));
  final m = layout.markers;
  final sourcePxPerMm = (len(pts[0], pts[1]) + len(pts[3], pts[2])) / (len(m[0], m[1]) + len(m[3], m[2]));
  final questions = readPaperBubbles(warped, layout, pxPerMm, options: options, sourcePxPerMm: sourcePxPerMm);

  // Roll boxes straight from the photo at a finer scale (they are small).
  const rollPxPerMm = 12.0;
  final h = Homography.fromPoints(layout.markers, pts);
  final boxes = [for (final r in layout.roll) _sample(photo, h, r, 0.5, rollPxPerMm)];
  final first = layout.roll.first, last = layout.roll.last;
  final all = RectMm(first.x - 1.5, first.y - 1.5, last.x + last.w - first.x + 3, math.max(first.h, last.h) + 3);
  final rollImage = _sample(photo, h, all, 0, rollPxPerMm);
  final rollDigits = [
    for (final b in boxes) digits == null ? const DigitReading(guess: 0, confidence: 0, empty: false) : readDigitBox(b, digits),
  ];
  return PaperReading(code, layout, questions, rollDigits, rollImage, warped, pxPerMm);
}

/// The inside of [r] (shrunk by [insetMm]) from the photo, at [pxPerMm].
GrayImage _sample(GrayImage photo, Homography h, RectMm r, double insetMm, double pxPerMm) {
  final x0 = r.x + insetMm, y0 = r.y + insetMm;
  final w = math.max(4, ((r.w - 2 * insetMm) * pxPerMm).round());
  final hh = math.max(4, ((r.h - 2 * insetMm) * pxPerMm).round());
  final out = Uint8List(w * hh);
  for (var y = 0; y < hh; y++) {
    for (var x = 0; x < w; x++) {
      final p = h.map(x0 + (x + 0.5) / pxPerMm, y0 + (y + 0.5) / pxPerMm);
      out[y * w + x] = photo.sample(p.x, p.y).round();
    }
  }
  return GrayImage(w, hh, out);
}

/// Reads every question's bubbles from a straightened page.
///
/// 1. Finds each row of bubbles near where the layout puts it. The page is
///    straightened from its four corners only, so a page that bulges or
///    curls moves the middle rows by several mm: each row is searched over
///    a wide area for its four printed circles, and the shift chosen must
///    agree with the rows around it (a page bends smoothly), so a row is not
///    taken for the row above or below.
/// 2. Measures the inside of each circle only (as the OMR sheet does) and
///    compares it with what the printed letter alone gives on this photo.
///
/// [sourcePxPerMm] is how many photo pixels one mm of paper had: a small or
/// far page is blurrier, so print spreads further on it.
List<QuestionReading> readPaperBubbles(GrayImage warped, PaperLayout layout, double pxPerMm,
    {PaperReadOptions options = const PaperReadOptions(), double? sourcePxPerMm}) {
  final bg = PaperBackground.of(warped, (6 * pxPerMm).round());
  final dark = darknessMap(warped, bg);
  final w = warped.width, h = warped.height;
  double at(double xMm, double yMm) {
    final x = (xMm * pxPerMm).round(), y = (yMm * pxPerMm).round();
    if (x < 0 || y < 0 || x >= w || y >= h) return 0;
    return dark[y * w + x];
  }

  final qs = layout.questions;
  final n = qs.length;
  if (n == 0) return const [];

  // How well the printed circles sit at a shift: dark on the circle, light
  // just outside it. A pen fill keeps the circle dark, so it does not pull.
  const dirs = 24;
  final cs = [for (var k = 0; k < dirs; k++) math.cos(2 * math.pi * k / dirs)];
  final sn = [for (var k = 0; k < dirs; k++) math.sin(2 * math.pi * k / dirs)];
  // Only circles that came out on the paper can be found (some saved papers
  // lost an option's circle).
  final rings = [
    for (final q in qs)
      () {
        final printed = [
          for (final b in q.bubbles)
            if (b.ringPrinted) b,
        ];
        return printed.isEmpty ? q.bubbles : printed;
      }(),
  ];
  // All four must sit on circles: a shift by one row often lands two of
  // them on the next row's circles and the rest on text, so the weakest
  // counts as much as the average.
  double fit(int qi, double ox, double oy) {
    var s = 0.0, worst = 1e9;
    final bubbles = rings[qi];
    for (final b in bubbles) {
      final cx = b.rect.cx + ox, cy = b.rect.cy + oy, r = math.min(b.rect.w, b.rect.h) / 2;
      var on = 0.0, off = 0.0;
      for (var k = 0; k < dirs; k++) {
        var m = 0.0;
        for (final f in const [0.84, 0.94, 1.04]) {
          m = math.max(m, at(cx + cs[k] * r * f, cy + sn[k] * r * f));
        }
        on += m;
        off += at(cx + cs[k] * r * 1.45, cy + sn[k] * r * 1.45);
      }
      s += (on - off) / dirs;
      worst = math.min(worst, (on - off) / dirs);
    }
    return (s / bubbles.length + worst) / 2;
  }

  // Coarse search per row, keeping its best few places.
  const rx = 4.0, ry = 8.0, step = 0.5;
  final nx = (2 * rx / step).round() + 1, ny = (2 * ry / step).round() + 1;
  final peaks = <List<(double, double, double)>>[];
  for (var qi = 0; qi < n; qi++) {
    final map = Float64List(nx * ny);
    for (var j = 0; j < ny; j++) {
      for (var i = 0; i < nx; i++) {
        map[j * nx + i] = fit(qi, -rx + i * step, -ry + j * step);
      }
    }
    final list = <(double, double, double)>[];
    for (var j = 0; j < ny; j++) {
      for (var i = 0; i < nx; i++) {
        final v = map[j * nx + i];
        var top = true;
        for (var dj = -1; dj <= 1 && top; dj++) {
          for (var di = -1; di <= 1; di++) {
            final ii = i + di, jj = j + dj;
            if ((di != 0 || dj != 0) && ii >= 0 && jj >= 0 && ii < nx && jj < ny && map[jj * nx + ii] > v) {
              top = false;
              break;
            }
          }
        }
        if (top) list.add((-rx + i * step, -ry + j * step, v));
      }
    }
    list.sort((a, b) => b.$3.compareTo(a.$3));
    peaks.add(list.take(10).toList());
  }

  // Each row's shift must agree with its neighbours (and the corners, which
  // the straightening put in place).
  final centre = [
    for (final q in qs)
      (
        q.bubbles.map((b) => b.rect.cx).reduce((a, b) => a + b) / 4,
        q.bubbles.map((b) => b.rect.cy).reduce((a, b) => a + b) / 4,
      ),
  ];
  final ox = List<double>.filled(n, 0), oy = List<double>.filled(n, 0);
  double pick(int i, double px, double py, double pull) {
    var best = -1e9;
    for (final p in peaks[i]) {
      final d2 = (p.$1 - px) * (p.$1 - px) + (p.$2 - py) * (p.$2 - py);
      final v = p.$3 - pull * d2;
      if (v > best) {
        best = v;
        ox[i] = p.$1;
        oy[i] = p.$2;
      }
    }
    return best;
  }

  for (var i = 0; i < n; i++) {
    if (peaks[i].isNotEmpty) pick(i, 0, 0, 0.0001);
  }
  for (var round = 0; round < 4; round++) {
    final px = List<double>.filled(n, 0), py = List<double>.filled(n, 0);
    for (var i = 0; i < n; i++) {
      final (x, y) = centre[i];
      final p = _neighbourShift(layout, centre, ox, oy, x, y, skip: i);
      px[i] = p.$1;
      py[i] = p.$2;
    }
    for (var i = 0; i < n; i++) {
      if (peaks[i].isNotEmpty) pick(i, px[i], py[i], 0.02);
    }
  }

  // Fine search around the chosen place.
  for (var i = 0; i < n; i++) {
    var best = -1e9, bx = ox[i], by = oy[i];
    for (var dy = -0.5; dy <= 0.5 + 1e-9; dy += 0.125) {
      for (var dx = -0.5; dx <= 0.5 + 1e-9; dx += 0.125) {
        final v = fit(i, ox[i] + dx, oy[i] + dy);
        if (v > best) {
          best = v;
          bx = ox[i] + dx;
          by = oy[i] + dy;
        }
      }
    }
    ox[i] = bx;
    oy[i] = by;
  }

  // 2a. Newer papers say where each bubble's letter is printed: read only
  //     pen ink on the rest of the circle (exact, like the OMR sheet).
  if (qs.every((q) => q.bubbles.every((b) => b.mask != null))) {
    return _readByMask(at, qs, ox, oy, pxPerMm, sourcePxPerMm ?? 12, options);
  }

  // 2b. Older papers: inside of each circle (72% of its radius, like the OMR sheet).
  double inside(PaperBubble b, double dx, double dy) {
    final cx = b.rect.cx + dx, cy = b.rect.cy + dy, r = 0.72 * math.min(b.rect.w, b.rect.h) / 2;
    final st = 1 / pxPerMm;
    var s = 0.0, c = 0;
    for (var y = -r; y <= r; y += st) {
      for (var x = -r; x <= r; x += st) {
        if (x * x + y * y > r * r) continue;
        s += at(cx + x, cy + y);
        c++;
      }
    }
    return c == 0 ? 0 : s / c;
  }

  final means = [
    for (var i = 0; i < n; i++) [for (final b in qs[i].bubbles) inside(b, ox[i], oy[i])],
  ];

  // What the printed letter alone gives inside the circle on this photo:
  // it follows the layout's ink share, so fit dark = a + b * ink over the
  // page's bubbles (most are unmarked), leaving out the pen-marked ones.
  // Each letter (ক খ গ ঘ, and the website's own bubbles apart) gets its own
  // line when the page has enough of it: ক puts more ink in the middle of
  // its circle than ঘ for the same share of its box.
  (double, double) fitOf(bool Function(int i, int j) take) {
    final ink = <double>[], val = <double>[];
    for (var i = 0; i < n; i++) {
      for (var j = 0; j < qs[i].bubbles.length; j++) {
        if (!take(i, j)) continue;
        ink.add(qs[i].bubbles[j].ink);
        val.add(means[i][j]);
      }
    }
    return _printFit(ink, val);
  }

  final all = fitOf((i, j) => true);
  final fits = <String, (double, double)>{};
  for (final own in [false, true]) {
    for (var j = 0; j < 4; j++) {
      final count = [
        for (final q in qs)
          if (q.own == own && q.bubbles.length > j) 1,
      ].length;
      fits['$own$j'] = count >= 8 ? fitOf((i, jj) => qs[i].own == own && jj == j) : all;
    }
  }

  final scores = [
    for (var i = 0; i < n; i++)
      [
        for (var j = 0; j < qs[i].bubbles.length; j++)
          () {
            final (a, b) = fits['${qs[i].own}${math.min(j, 3)}'] ?? all;
            final print = (a + b * qs[i].bubbles[j].ink).clamp(0.0, 0.9).toDouble();
            return ((means[i][j] - print) / math.max(0.2, 1 - print)).clamp(0.0, 1.0).toDouble();
          }(),
      ],
  ];

  // How dark this page's pen fills came out: a light pen or a dim, blurred
  // photo gives full fills of only ~0.4. A fill counts from half of that
  // (never below the stray level, never above the set threshold).
  final tops = [for (final s in scores) s.reduce(math.max)]..sort();
  final pen = tops[tops.length ~/ 2];
  final page = PaperReadOptions(
    filled: (0.5 * pen).clamp(math.min(options.stray, options.filled), options.filled).toDouble(),
    partial: options.partial,
    stray: options.stray,
  );

  final out = <QuestionReading>[];
  for (var i = 0; i < n; i++) {
    out.add(classifyPaperQuestion(i, scores[i], page).at(ox[i], oy[i]));
  }
  return out;
}

/// How much of each circle's unprinted inside is covered by pen, given where
/// its ring and letter are printed (the website's mask). A full fill covers
/// nearly all of it; a tick, slash, cross or half fill only part.
///
/// The rule (the teacher's choice): only a full fill is an answer. Any other
/// pen mark in the row cancels the question (shown in orange, the teacher can
/// overrule it): a fill plus another mark is "multiple", a mark without a full
/// fill is "uncertain" with no best guess.
List<QuestionReading> _readByMask(
  double Function(double, double) at,
  List<PaperQuestion> qs,
  List<double> ox,
  List<double> oy,
  double pxPerMm,
  double sourcePxPerMm,
  PaperReadOptions options,
) {
  final st = 1 / pxPerMm;
  // How dark black print came out on this photo: the printed cells.
  final printDark = <double>[];
  for (var i = 0; i < qs.length; i++) {
    for (final b in qs[i].bubbles) {
      for (var y = b.rect.y; y < b.rect.y + b.rect.h; y += st) {
        for (var x = b.rect.x; x < b.rect.x + b.rect.w; x += st) {
          if (b.printedAt(x, y)) printDark.add(at(x + ox[i], y + oy[i]));
        }
      }
    }
  }
  printDark.sort();
  final black = printDark.isEmpty ? 0.7 : printDark[printDark.length * 3 ~/ 4].clamp(0.3, 1.0).toDouble();

  // Share of the unprinted inside covered by pen. Print blurs a little into
  // its surroundings on a photo, so next to print a pixel must be darker than
  // that spill (up to [spill] mm away) to count. A full fill covers it all
  // round; a half fill, cross or tick leaves whole sides bare, so it is held
  // below the fill level when any of eight directions is mostly bare.
  final spill = math.max(0.2, 1.9 / sourcePxPerMm);
  // set once this pen's darkness is known (below)
  var penDarkness = double.infinity, penLevel = math.max(0.15, 0.35 * black), coreLevel = 0.55 * black;
  double cover(PaperBubble b, double dx, double dy) {
    final cx = b.rect.cx, cy = b.rect.cy, r = 0.85 * math.min(b.rect.w, b.rect.h) / 2;
    final cw = b.rect.w / PaperBubble.maskSize, ch = b.rect.h / PaperBubble.maskSize;
    final printed = [
      for (var k = 0; k < b.mask!.length; k++)
        if (b.mask![k])
          (b.rect.x + (k % PaperBubble.maskSize + 0.5) * cw, b.rect.y + (k ~/ PaperBubble.maskSize + 0.5) * ch),
    ];
    final n = (2 * r / st).floor() + 1;
    // per sample: 0 outside or on print, 1 free, 2 free and clear of print spill; dark samples
    final kind = Uint8List(n * n), inked = Uint8List(n * n), core = Uint8List(n * n);
    for (var j = 0; j < n; j++) {
      for (var i = 0; i < n; i++) {
        final x = -r + i * st, y = -r + j * st;
        if (x * x + y * y > r * r) continue;
        final px = cx + x, py = cy + y;
        if (b.printedAt(px, py)) {
          // print is dark anyway; it joins a stroke drawn across it
          if (at(px + dx, py + dy) > penLevel) inked[j * n + i] = 1;
          continue;
        }
        var d = 1e9;
        for (final (qx, qy) in printed) {
          final ex = math.max(0.0, (px - qx).abs() - cw / 2), ey = math.max(0.0, (py - qy).abs() - ch / 2);
          final dd = ex * ex + ey * ey;
          if (dd < d) d = dd;
        }
        d = math.sqrt(d);
        final expect = d >= spill ? 0.0 : black * (1 - d / spill);
        // so close to print that even a fill would not show: not counted
        if (penDarkness - expect <= penLevel) continue;
        kind[j * n + i] = d >= 0.2 ? 2 : 1;
        final v = at(px + dx, py + dy);
        if (v - expect > penLevel) inked[j * n + i] = 1;
        if (d >= 0.2 && v > coreLevel) core[j * n + i] = 1;
      }
    }
    // Pen strokes are blobs that reach clear paper; dark rims along the print
    // (blur) never do, even joined through the print itself.
    final keep = Uint8List(n * n), seen = Uint8List(n * n);
    final stack = <int>[];
    for (var s0 = 0; s0 < n * n; s0++) {
      if (inked[s0] == 0 || seen[s0] == 1) continue;
      final comp = <int>[];
      var clear = 0;
      stack.add(s0);
      seen[s0] = 1;
      while (stack.isNotEmpty) {
        final p = stack.removeLast();
        comp.add(p);
        if (core[p] == 1) clear++;
        final x = p % n, y = p ~/ n;
        for (final q in [if (x > 0) p - 1, if (x < n - 1) p + 1, if (y > 0) p - n, if (y < n - 1) p + n]) {
          if (inked[q] == 1 && seen[q] == 0) {
            seen[q] = 1;
            stack.add(q);
          }
        }
      }
      if (clear >= 2) {
        for (final p in comp) {
          keep[p] = 1;
        }
      }
    }
    var free = 0, pen = 0, clearFree = 0, clearPen = 0;
    for (var p = 0; p < n * n; p++) {
      if (kind[p] == 0) continue;
      free++;
      pen += keep[p];
      if (kind[p] == 2) {
        clearFree++;
        clearPen += keep[p];
      }
    }
    if (free < 4) return 0;
    var share = pen / free;
    // On a small or blurred photo the print's blur hides a wide band beside
    // it, where even a full fill can stay too light to count: a fill then
    // shows as nearly all of the paper clear of that band covered.
    final blurred = share < MaskReadOptions.filled && clearFree >= 12 && clearPen >= MaskReadOptions.clear * clearFree;
    if (blurred) share = MaskReadOptions.filled;
    if (share < MaskReadOptions.filled) return share;
    // A full fill covers every side; a half fill leaves one side bare even
    // where a big letter hides most of that side. Each half of the circle,
    // cut through its centre in eight directions, must be partly covered.
    final c0 = (n - 1) / 2;
    for (var k = 0; k < 8; k++) {
      final ux = math.cos(k * math.pi / 4), uy = math.sin(k * math.pi / 4);
      var f = 0, c = 0;
      for (var p = 0; p < n * n; p++) {
        if (kind[p] == 0 || (p % n - c0) * ux + (p ~/ n - c0) * uy <= 0) continue;
        // there, beside print, a bare sample says nothing: the blur hides pen
        if (blurred && kind[p] == 1 && inked[p] == 0) continue;
        f++;
        c += keep[p];
      }
      if (f >= 8 && c < MaskReadOptions.side * f) return math.min(share, MaskReadOptions.filled - 0.05);
    }
    return share;
  }

  // Each bubble on its own: the row's shift can be a little off for one
  // circle (bent paper, print scaling), so slide it until its printed cells
  // sit on the darkest pixels.
  (double, double) settle(PaperBubble b, double dx0, double dy0) {
    // the printed ring only: a pen mark inside must not pull the circle onto it
    final cells = <(double, double)>[];
    final r0 = math.min(b.rect.w, b.rect.h) / 2;
    for (var y = b.rect.y; y < b.rect.y + b.rect.h; y += st) {
      for (var x = b.rect.x; x < b.rect.x + b.rect.w; x += st) {
        final d = math.sqrt(math.pow(x - b.rect.cx, 2) + math.pow(y - b.rect.cy, 2));
        if (d > 0.78 * r0 && b.printedAt(x, y)) cells.add((x, y));
      }
    }
    if (cells.isEmpty) return (dx0, dy0);
    var best = -1e9, bx = dx0, by = dy0;
    // up to 1 mm off the row's shift: coarse, then fine around the best
    void search(double fx, double fy, double range, double step) {
      for (var ddy = -range; ddy <= range + 1e-9; ddy += step) {
        for (var ddx = -range; ddx <= range + 1e-9; ddx += step) {
          final ex = fx + ddx - dx0, ey = fy + ddy - dy0;
          var s = 0.0;
          for (final (x, y) in cells) {
            s += at(x + fx + ddx, y + fy + ddy);
          }
          s -= 0.02 * cells.length * (ex * ex + ey * ey);
          if (s > best) {
            best = s;
            bx = fx + ddx;
            by = fy + ddy;
          }
        }
      }
    }

    search(dx0, dy0, 1.0, st);
    search(bx, by, st, 0.5 * st);
    return (bx, by);
  }

  // A circle that never came out on the paper: there is nothing to settle
  // on, and pupils fill a blank spot next to the option's text, a mm or two
  // from where the circle would have been (the fill may touch that text).
  // Take the spot nearby that a round fill covers best, when it is nearer to
  // this circle than to the question's others.
  (double, double) blob(int i, int j) {
    final b = qs[i].bubbles[j];
    final dx0 = ox[i], dy0 = oy[i];
    final r = 0.75 * math.min(b.rect.w, b.rect.h) / 2;
    const wx = 3.0, wy = 2.5;
    final nx = ((2 * wx + 2 * r) / st).floor() + 1, ny = ((2 * wy + 2 * r) / st).floor() + 1;
    final x0 = b.rect.cx + dx0 - wx - r, y0 = b.rect.cy + dy0 - wy - r;
    // dark samples, and their running sums for quick box counts
    final sum = Int32List((nx + 1) * (ny + 1));
    for (var y = 0; y < ny; y++) {
      var row = 0;
      for (var x = 0; x < nx; x++) {
        if (at(x0 + x * st, y0 + y * st) > 0.5 * black) row++;
        sum[(y + 1) * (nx + 1) + x + 1] = sum[y * (nx + 1) + x + 1] + row;
      }
    }
    // the square inside the fill's disc: a fill covers it nearly all
    final k = (r * 0.7 / st).round();
    var best = 0.7, bx = dx0, by = dy0;
    final rr = (r / st).ceil();
    for (var y = rr; y < ny - rr; y++) {
      for (var x = rr; x < nx - rr; x++) {
        final a = (y - k) * (nx + 1) + x - k, c = (y + k + 1) * (nx + 1) + x + k + 1;
        final n = (2 * k + 1) * (2 * k + 1);
        final dark = sum[c] - sum[(y - k) * (nx + 1) + x + k + 1] - sum[(y + k + 1) * (nx + 1) + x - k] + sum[a];
        final cover = dark / n;
        if (cover <= best) continue;
        final cx = x0 + x * st, cy = y0 + y * st;
        double dist(PaperBubble o) => math.sqrt(math.pow(cx - o.rect.cx - dx0, 2) + math.pow(cy - o.rect.cy - dy0, 2));
        final own = dist(b);
        if (own > 2.5 || qs[i].bubbles.any((o) => !identical(o, b) && dist(o) <= own)) continue;
        // a fill is round: paper (or only thin print) a fill's width away on two sides
        best = cover;
        bx = cx - b.rect.cx;
        by = cy - b.rect.cy;
      }
    }
    return (bx, by);
  }

  final shifts = [
    for (var i = 0; i < qs.length; i++)
      [
        for (var j = 0; j < qs[i].bubbles.length; j++)
          qs[i].bubbles[j].ringPrinted ? settle(qs[i].bubbles[j], ox[i], oy[i]) : blob(i, j),
      ],
  ];
  // How dark this pen came out: the darkest circle of each question (its
  // fill, where answered), away from print. A light blue pen must still count.
  final penDark = <double>[];
  for (var i = 0; i < qs.length; i++) {
    var most = 0.0;
    for (var j = 0; j < 4; j++) {
      final b = qs[i].bubbles[j];
      final (dx, dy) = shifts[i][j];
      final r = 0.7 * math.min(b.rect.w, b.rect.h) / 2;
      var sum = 0.0, cnt = 0;
      for (var y = -r; y <= r; y += st) {
        for (var x = -r; x <= r; x += st) {
          if (x * x + y * y > r * r || b.nearPrint(b.rect.cx + x, b.rect.cy + y)) continue;
          sum += at(b.rect.cx + x + dx, b.rect.cy + y + dy);
          cnt++;
        }
      }
      if (cnt > 0) most = math.max(most, sum / cnt);
    }
    penDark.add(most);
  }
  // Only answered questions say how dark the pen is: on a paper with few
  // answers most questions' darkest circle is bare paper, and taking those
  // as the pen once turned every answer blank.
  final inked = penDark.where((v) => v > math.max(0.12, 0.2 * black)).toList()..sort();
  final pen = math.min(black, inked.isEmpty ? black : inked[inked.length * 3 ~/ 4]);
  if (pen < 0.7 * black) {
    // a pen lighter than print: lower the bars, and leave out what lies so
    // close to print that even its fill would not show
    penDarkness = pen;
    penLevel = math.max(0.15, 0.6 * pen);
    coreLevel = penLevel;
  }

  return [
    for (var i = 0; i < qs.length; i++)
      () {
        final score = [for (var j = 0; j < 4; j++) cover(qs[i].bubbles[j], shifts[i][j].$1, shifts[i][j].$2)];
        return classifyMaskedQuestion(i, score, options).at(ox[i], oy[i]);
      }(),
  ];
}

/// Thresholds on pen coverage of a circle's unprinted inside (masked papers).
class MaskReadOptions {
  /// Share covered for a full fill.
  static const filled = 0.55;

  /// Share covered by any pen mark (tick, slash, cross, half fill).
  static const mark = 0.05;

  /// Least share of each half of the circle that a full fill covers.
  static const side = 0.18;

  /// Share of the inside clear of print blur that a full fill covers.
  static const clear = 0.85;
}

QuestionReading classifyMaskedQuestion(int index, List<double> score, PaperReadOptions _) {
  final marked = [
    for (var i = 0; i < score.length; i++)
      if (score[i] >= MaskReadOptions.filled) i,
  ];
  final touched = [
    for (var i = 0; i < score.length; i++)
      if (score[i] >= MaskReadOptions.mark) i,
  ];
  final GroupStatus status;
  if (marked.length > 1 || (marked.length == 1 && touched.length > 1)) {
    status = GroupStatus.multiple;
  } else if (marked.isEmpty) {
    status = touched.isEmpty ? GroupStatus.blank : GroupStatus.uncertain; // a mark that is not a full fill
  } else {
    status = GroupStatus.ok;
  }
  return QuestionReading(index, score, marked, touched, status, null);
}

/// The shift of the page at (x, y) mm, from the rows found around it and the
/// four corners (shift 0): a weighted median of the nearest ones.
(double, double) _neighbourShift(
  PaperLayout layout,
  List<(double, double)> centre,
  List<double> ox,
  List<double> oy,
  double x,
  double y, {
  int skip = -1,
}) {
  final pts = <(double, double, double, double)>[]; // dist, dx, dy, weight
  for (var i = 0; i < centre.length; i++) {
    if (i == skip) continue;
    final d = math.sqrt(math.pow(centre[i].$1 - x, 2) + math.pow(centre[i].$2 - y, 2));
    pts.add((d, ox[i], oy[i], 1.0));
  }
  for (final m in layout.markers) {
    final d = math.sqrt(math.pow(m.x - x, 2) + math.pow(m.y - y, 2));
    pts.add((d, 0, 0, 1.0));
  }
  pts.sort((a, b) => a.$1.compareTo(b.$1));
  final near = pts.take(6).toList();
  double wmed(List<(double, double)> vw) {
    vw.sort((a, b) => a.$1.compareTo(b.$1));
    final total = vw.fold(0.0, (s, e) => s + e.$2);
    var acc = 0.0;
    for (final e in vw) {
      acc += e.$2;
      if (acc >= total / 2) return e.$1;
    }
    return vw.last.$1;
  }

  final ws = [for (final p in near) p.$4 / ((p.$1 + 5) * (p.$1 + 5))];
  return (
    wmed([for (var k = 0; k < near.length; k++) (near[k].$2, ws[k])]),
    wmed([for (var k = 0; k < near.length; k++) (near[k].$3, ws[k])]),
  );
}

/// Least-squares line through (ink, dark), refitted without the points well
/// above it (pen marks), so the line is the print alone.
(double, double) _printFit(List<double> x, List<double> y) {
  var keep = List<bool>.filled(x.length, true);
  var a = 0.0, b = 1.0;
  for (var it = 0; it < 4; it++) {
    var n = 0, sx = 0.0, sy = 0.0, sxx = 0.0, sxy = 0.0;
    for (var i = 0; i < x.length; i++) {
      if (!keep[i]) continue;
      n++;
      sx += x[i];
      sy += y[i];
      sxx += x[i] * x[i];
      sxy += x[i] * y[i];
    }
    if (n < 3) break;
    final den = n * sxx - sx * sx;
    b = den.abs() < 1e-9 ? 0 : (n * sxy - sx * sy) / den;
    if (b < 0) b = 0;
    a = (sy - b * sx) / n;
    final res = [for (var i = 0; i < x.length; i++) y[i] - (a + b * x[i])];
    final kept = [
      for (var i = 0; i < x.length; i++)
        if (keep[i]) res[i].abs(),
    ]..sort();
    final mad = kept[kept.length ~/ 2];
    final lim = math.max(0.04, 3 * mad);
    keep = [for (final r in res) r < lim];
  }
  return (a, b);
}

QuestionReading classifyPaperQuestion(int index, List<double> score, PaperReadOptions o) {
  final order = List.generate(score.length, (i) => i)..sort((a, b) => score[b].compareTo(score[a]));
  final top = score[order[0]];
  final marked = [for (var i = 0; i < score.length; i++) if (score[i] >= o.filled) i];
  final touched = [for (var i = 0; i < score.length; i++) if (score[i] >= o.stray) i];
  final GroupStatus status;
  if (marked.length > 1 || (marked.length == 1 && touched.length > 1)) {
    status = GroupStatus.multiple; // board rule: an answer plus another pen mark in the row
  } else if (marked.isEmpty) {
    status = top >= o.partial ? GroupStatus.uncertain : GroupStatus.blank;
  } else {
    status = GroupStatus.ok;
  }
  return QuestionReading(index, score, marked, touched, status, top >= o.partial ? order[0] : null);
}
