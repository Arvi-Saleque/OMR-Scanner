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
/// the share of its box that is dark beyond what was printed there,
/// relative to the room left: (dark - ink) / (1 - ink), 0..1.
class PaperReadOptions {
  /// Score of a filled bubble.
  final double filled;

  /// Score that needs a human look (a light or partial fill).
  final double partial;

  /// Score of any pen mark (board rule: an answer plus another mark in the
  /// row cancels the question).
  final double stray;

  const PaperReadOptions({this.filled = 0.15, this.partial = 0.075, this.stray = 0.075});
}

class QuestionReading {
  final int index;

  /// Pen score per bubble (ক খ গ ঘ).
  final List<double> score;
  final List<int> marked;
  final List<int> touched;
  final GroupStatus status;
  final int? bestGuess;

  const QuestionReading(this.index, this.score, this.marked, this.touched, this.status, this.bestGuess);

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
/// A bubble is measured by its mean darkness, which blur and focus do not
/// change, against what was printed there: the website's ink share times
/// this page's print contrast (how dark black print came out in the photo,
/// taken from all bubbles of the page; most are unmarked).
List<QuestionReading> readPaperBubbles(GrayImage warped, PaperLayout layout, double pxPerMm,
    {PaperReadOptions options = const PaperReadOptions()}) {
  final bg = PaperBackground.of(warped, (6 * pxPerMm).round());
  final dark = darknessMap(warped, bg);
  final w = warped.width, h = warped.height;

  /// Mean darkness in a rectangle (mm), inset a little from its edge.
  double meanDark(RectMm r, double ox, double oy) {
    const inset = 0.08;
    final x0 = ((r.x + r.w * inset + ox) * pxPerMm).round(), x1 = ((r.x + r.w * (1 - inset) + ox) * pxPerMm).round();
    final y0 = ((r.y + r.h * inset + oy) * pxPerMm).round(), y1 = ((r.y + r.h * (1 - inset) + oy) * pxPerMm).round();
    var n = 0, d = 0.0;
    for (var y = math.max(0, y0); y < math.min(h, y1); y++) {
      for (var x = math.max(0, x0); x < math.min(w, x1); x++) {
        n++;
        d += dark[y * w + x];
      }
    }
    return n == 0 ? 0 : d / n;
  }

  // 1. Small local search per row: shift it so the printed letters line up
  //    best, counting each bubble only up to its printed ink (a pen fill must
  //    not pull the row towards it).
  final means = <List<double>>[];
  for (final q in layout.questions) {
    var bx = 0.0, by = 0.0, best = -1.0;
    for (var oy = -1.0; oy <= 1.0 + 1e-9; oy += 0.25) {
      for (var ox = -1.0; ox <= 1.0 + 1e-9; ox += 0.25) {
        var s = 0.0;
        for (final b in q.bubbles) {
          s += math.min(meanDark(b.rect, ox, oy), b.ink);
        }
        s -= 0.002 * (ox * ox + oy * oy);
        if (s > best) {
          best = s;
          bx = ox;
          by = oy;
        }
      }
    }
    means.add([for (final b in q.bubbles) meanDark(b.rect, bx, by)]);
  }

  // 2. Print contrast of this photo.
  final ratios = <double>[
    for (var i = 0; i < means.length; i++)
      for (var j = 0; j < 4; j++)
        if (layout.questions[i].bubbles[j].ink > 0.05) means[i][j] / layout.questions[i].bubbles[j].ink,
  ]..sort();
  final contrast = ratios.isEmpty ? 0.8 : ratios[ratios.length ~/ 2].clamp(0.3, 1.2).toDouble();

  // 3. Pen score: darkness beyond the print, as a share of the unprinted room.
  final out = <QuestionReading>[];
  for (var i = 0; i < means.length; i++) {
    final score = [
      for (var j = 0; j < 4; j++)
        () {
          final ink = layout.questions[i].bubbles[j].ink;
          return ((means[i][j] - contrast * ink) / (contrast * math.max(0.2, 1 - ink))).clamp(0.0, 1.0).toDouble();
        }(),
    ];
    out.add(classifyPaperQuestion(i, score, options));
  }
  return out;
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
