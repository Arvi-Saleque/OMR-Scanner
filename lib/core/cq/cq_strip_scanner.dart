import 'dart:math' as math;
import 'dart:typed_data';

import '../paper/code_strip.dart';
import '../paper/paper_scanner.dart' show PaperReadOptions, QuestionReading, classifyPaperQuestion;
import '../scan/bubble_reader.dart' show GroupStatus;
import '../scan/coded_corners.dart';
import '../scan/gray_image.dart';
import '../scan/homography.dart';
import '../sheet_layout.dart';
import 'cq_strip_layout.dart';

/// Scores at which a CQ bubble counts as filled, as a light or partial fill to
/// look at, and as any pen mark (an answer plus another mark in the row is
/// shown to the teacher, as on the OMR sheet). A score is the share of the
/// bubble's inside that is pen-dark; the grey digit printed inside stays
/// under the dark cut.
const cqReadOptions = PaperReadOptions(filled: 0.42, partial: 0.16, stray: 0.16);

/// What a photo of a CQ strip gave.
class CqStripReading {
  final StripCode code;

  /// One per roll digit, then hundreds, tens, units; each with its 0..9 scores.
  final List<QuestionReading> roll;
  final List<QuestionReading> marks;

  /// Score of the half-mark bubble.
  final double halfScore;

  /// Each row as photographed, handwriting box included (straight, 10 px/mm).
  final List<GrayImage> rollImages;
  final List<GrayImage> marksImages;
  final GrayImage halfImage;

  /// The whole strip, straight, to keep with the result.
  final GrayImage strip;

  const CqStripReading({
    required this.code,
    required this.roll,
    required this.marks,
    required this.halfScore,
    required this.rollImages,
    required this.marksImages,
    required this.halfImage,
    required this.strip,
  });

  /// true / false, or null when the half bubble needs a look.
  bool? get half => halfScore >= cqReadOptions.filled
      ? true
      : halfScore < cqReadOptions.partial
          ? false
          : null;
}

const cqRowPxPerMm = 10.0;
const cqKeepPxPerMm = 6.0;

/// Finds a CQ strip in the photo: its code and corner centres (top-left first).
/// All CQ strips share their corners and code-strip place, so any exam's
/// layout finds any strip.
(StripCode, List<Pt>)? findCqStrip(GrayImage photo, CqStripLayout layout) =>
    findCodedCorners(photo, layout.markers, layout.strip);

/// Reads the bubbles of a CQ strip already found at [corners]. Pure Dart; run
/// it in an isolate.
CqStripReading readCqStrip(GrayImage photo, StripCode code, List<Pt> corners, CqStripLayout layout) {
  final h = Homography.fromPoints(layout.markers, corners);
  QuestionReading row(int i, List<Pt> centres) {
    final (dx, dy) = _bestOffset(photo, h, centres, layout.bubbleRadius);
    final both = [
      for (final c in centres) _bubbleScore(photo, h, Pt(c.x + dx, c.y + dy), layout.bubbleRadius),
    ];
    return classifyCqRow(i, [for (final b in both) b.$1], [for (final b in both) b.$2]);
  }

  final (hdx, hdy) = _bestOffset(photo, h, [layout.half], layout.bubbleRadius);
  return CqStripReading(
    code: code,
    roll: [for (var i = 0; i < layout.roll.length; i++) row(i, layout.roll[i])],
    marks: [for (var i = 0; i < 3; i++) row(i, layout.marks[i])],
    halfScore: _halfScore(_bubbleScore(photo, h, Pt(layout.half.x + hdx, layout.half.y + hdy), layout.bubbleRadius)),
    rollImages: [for (final r in layout.roll) cropMm(photo, h, layout.rowRect(r), cqRowPxPerMm)],
    marksImages: [for (final r in layout.marks) cropMm(photo, h, layout.rowRect(r), cqRowPxPerMm)],
    halfImage: cropMm(photo, h, layout.halfRect, cqRowPxPerMm),
    strip: cropMm(photo, h, RectMm(0, 0, layout.width, layout.height), cqKeepPxPerMm),
  );
}

/// [rect] of the strip, straightened, at [pxPerMm].
GrayImage cropMm(GrayImage photo, Homography h, RectMm rect, double pxPerMm) {
  final w = (rect.w * pxPerMm).round(), hh = (rect.h * pxPerMm).round();
  final out = Uint8List(w * hh);
  for (var y = 0; y < hh; y++) {
    for (var x = 0; x < w; x++) {
      final p = h.map(rect.x + (x + 0.5) / pxPerMm, rect.y + (y + 0.5) / pxPerMm);
      out[y * w + x] = photo.sample(p.x, p.y).round().clamp(0, 255);
    }
  }
  return GrayImage(w, hh, out);
}

/// Small shift (mm) of a whole row that puts its printed rings on the dark
/// rings in the photo: a page that does not lie flat moves rows a little even
/// when the corners line up.
(double, double) _bestOffset(GrayImage photo, Homography h, List<Pt> centres, double r) {
  const n = 16;
  final cs = [for (var k = 0; k < n; k++) math.cos(2 * math.pi * k / n)];
  final sn = [for (var k = 0; k < n; k++) math.sin(2 * math.pi * k / n)];
  double fit(double dx, double dy) {
    var sum = 0.0;
    for (final c in centres) {
      var on = 0.0, off = 0.0;
      for (var k = 0; k < n; k++) {
        final p = h.map(c.x + dx + cs[k] * r, c.y + dy + sn[k] * r);
        final o = h.map(c.x + dx + cs[k] * r * 1.33, c.y + dy + sn[k] * r * 1.33);
        on += photo.sample(p.x, p.y);
        off += photo.sample(o.x, o.y);
      }
      sum += (off - on) / math.max(off, 1.0);
    }
    return sum;
  }

  var best = (0.0, 0.0);
  var bestFit = fit(0, 0) + 1e-6; // stay put on a tie
  for (var dy = -1.0; dy <= 1.0001; dy += 0.25) {
    for (var dx = -1.0; dx <= 1.0001; dx += 0.25) {
      final f = fit(dx, dy);
      if (f > bestFit) {
        bestFit = f;
        best = (dx, dy);
      }
    }
  }
  return best;
}

/// Share of the inside of one bubble that is pen-dark, against the paper just
/// outside its ring; and the share that is at all darker than the paper (a
/// light pencil fill, which the first share misses).
(double, double) _bubbleScore(GrayImage photo, Homography h, Pt c, double r) {
  // Paper just outside the ring, in 24 directions. Each inside pixel is held
  // against the brightest of the five nearest directions, so a shadow edge
  // across the bubble is not taken for ink, and a fill that runs over the
  // ring in a few places does not lower the paper.
  const n = 24;
  final around = List<double>.filled(n, 0);
  for (var k = 0; k < n; k++) {
    final a = 2 * math.pi * k / n;
    final p = h.map(c.x + math.cos(a) * r * 1.33, c.y + math.sin(a) * r * 1.33);
    around[k] = photo.sample(p.x, p.y);
  }
  final paperAt = List<double>.generate(n, (k) {
    var m = 1.0;
    for (var d = -2; d <= 2; d++) {
      m = math.max(m, around[(k + d + n) % n]);
    }
    return m;
  });
  final sorted = [...around]..sort();
  final middle = math.max(sorted[(n * 3) ~/ 4], 1.0);
  final inner = r * 0.74, step = r / 9;
  var dark = 0, faint = 0, all = 0;
  for (var y = -inner; y <= inner + 1e-9; y += step) {
    for (var x = -inner; x <= inner + 1e-9; x += step) {
      final d2 = x * x + y * y;
      if (d2 > inner * inner) continue;
      // near the centre no direction is nearer than another
      final paper = d2 < (r * 0.25) * (r * 0.25)
          ? middle
          : paperAt[((math.atan2(y, x) / (2 * math.pi) * n).round() + n) % n];
      final p = h.map(c.x + x, c.y + y);
      final v = photo.sample(p.x, p.y);
      if (v < paper * 0.6) dark++;
      if (v < paper * 0.86) faint++;
      all++;
    }
  }
  return all == 0 ? (0.0, 0.0) : (dark / all, faint / all);
}

/// How much more of a bubble is faintly darker than the row's usual bubble
/// (the grey digit printed in every bubble makes some of each faint).
const _faintExtra = 0.6;

/// Sorts a row as the OMR sheet does, then also stops a light fill from
/// passing as an empty row, or as no second mark.
QuestionReading classifyCqRow(int index, List<double> dark, List<double> faint) {
  final q = classifyPaperQuestion(index, dark, cqReadOptions);
  final sorted = [...faint]..sort();
  final usual = sorted[sorted.length ~/ 2];
  final light = [
    for (var i = 0; i < faint.length; i++)
      if (faint[i] - usual >= _faintExtra && !q.marked.contains(i)) i,
  ];
  if (light.isEmpty) return q;
  if (q.status == GroupStatus.blank) {
    return QuestionReading(index, dark, q.marked, light, GroupStatus.uncertain, light.length == 1 ? light.single : null);
  }
  if (q.status == GroupStatus.ok) {
    return QuestionReading(index, dark, q.marked, [...q.touched, ...light], GroupStatus.multiple, q.bestGuess);
  }
  return q;
}

/// The half bubble alone: a light fill there needs a look too.
double _halfScore((double, double) s) => s.$1 < cqReadOptions.partial && s.$2 >= _faintExtra + 0.15
    ? cqReadOptions.partial
    : s.$1;

/// What a row of CQ bubbles comes to: the digit, or null when the row needs
/// the teacher (blank rows are the caller's to judge).
int? cqRowDigit(QuestionReading q) => q.status == GroupStatus.ok ? q.marked.single : null;
