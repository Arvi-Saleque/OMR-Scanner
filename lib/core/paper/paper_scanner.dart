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

/// Full pipeline for a question paper photo. [layoutFor] gives the layout of
/// the set printed on this paper, or null when the strip names another exam.
PaperReading scanPaper(
  GrayImage photo,
  PaperLayout? Function(StripCode code) layoutFor,
  PaperLayout anyLayout, {
  DigitModel? digits,
  double pxPerMm = 6,
  PaperReadOptions options = const PaperReadOptions(),
}) {
  final found = detectMarkers(photo);
  if (found == null) {
    throw const ScanException('প্রশ্নপত্রের চার কোণার কালো চিহ্ন পাওয়া যায়নি। পুরো পাতা ফ্রেমে রেখে আবার ছবি তুলুন।');
  }
  final strip = findStrip(photo, found, anyLayout);
  if (strip == null) {
    throw const ScanException('নিচের কোড পড়া যায়নি। পাতাটা সমান করে, আলোতে রেখে আবার ছবি তুলুন।');
  }
  final (code, pts) = strip;
  final layout = layoutFor(code);
  if (layout == null) {
    throw ScanException('এই খাতাটা অন্য পরীক্ষার (কোড ${code.examCode})।');
  }

  final warped = warpSheet(photo, pts, layout.markers, pxPerMm, pageW: layout.pageW, pageH: layout.pageH);
  final questions = readPaperBubbles(warped, layout, pxPerMm, options: options);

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
List<QuestionReading> readPaperBubbles(GrayImage warped, PaperLayout layout, double pxPerMm,
    {PaperReadOptions options = const PaperReadOptions()}) {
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
  // All four must sit on circles: a shift by one row often lands two of
  // them on the next row's circles and the rest on text, so the weakest
  // counts as much as the average.
  double fit(PaperQuestion q, double ox, double oy) {
    var s = 0.0, worst = 1e9;
    for (final b in q.bubbles) {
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
    return (s / q.bubbles.length + worst) / 2;
  }

  // Coarse search per row, keeping its best few places.
  const rx = 4.0, ry = 8.0, step = 0.5;
  final nx = (2 * rx / step).round() + 1, ny = (2 * ry / step).round() + 1;
  final peaks = <List<(double, double, double)>>[];
  for (final q in qs) {
    final map = Float64List(nx * ny);
    for (var j = 0; j < ny; j++) {
      for (var i = 0; i < nx; i++) {
        map[j * nx + i] = fit(q, -rx + i * step, -ry + j * step);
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
    if (peaks[i].isNotEmpty) pick(i, 0, 0, 0.001);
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
        final v = fit(qs[i], ox[i] + dx, oy[i] + dy);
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

  // 2. Inside of each circle (72% of its radius, like the OMR sheet).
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
