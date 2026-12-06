import 'dart:math' as math;

import '../sheet_layout.dart';
import 'gray_image.dart';

class ReadOptions {
  /// Ink coverage of a bubble's inner area above which it counts as filled.
  final double filled;

  /// Coverage above which a bubble is "touched" and needs a human look.
  final double partial;

  /// Coverage above which a bubble counts as "touched by the pen". Board
  /// rule: if a second bubble in the same row is touched next to an answer,
  /// the question is cancelled. Kept above the noise of clean bubbles
  /// (printed letter, paper grain, light shadows), which measure ~0.
  final double stray;

  /// Thin pen lines photograph lighter than solid fills, so stray-mark
  /// detection also counts fainter ink ([faintDarkness]) inside the bubble:
  /// a bubble is touched when >= [faintStray] of its centre is that dark.
  /// Empty bubbles with their light printed letter measure 0 here.
  final double faintDarkness;
  final double faintStray;

  /// Pixel darkness (0..1, relative to paper) that counts as ink.
  final double inkDarkness;

  /// How far (mm) each group may be shifted to find the printed bubbles.
  final double searchMm;

  const ReadOptions({
    this.filled = 0.6,
    this.partial = 0.15,
    this.stray = 0.04,
    this.faintDarkness = 0.3,
    this.faintStray = 0.03,
    this.inkDarkness = 0.4,
    this.searchMm = 1.5,
  });
}

enum GroupStatus { ok, blank, multiple, uncertain }

class GroupReading {
  final BubbleGroup group;

  /// Ink coverage 0..1 per bubble.
  final List<double> fill;

  /// Where each bubble was actually found on the straightened sheet (mm).
  final List<Pt> centers;
  final List<int> marked;

  /// Bubbles with any real pen mark (>= [ReadOptions.stray]), filled or not.
  final List<int> touched;
  final GroupStatus status;

  /// Index of the most likely bubble even when the status is not ok.
  final int? bestGuess;

  GroupReading(this.group, this.fill, this.centers, this.marked, this.touched, this.status,
      this.bestGuess);

  /// The value (digit / option index) when the reading is unambiguous.
  int? get value => status == GroupStatus.ok ? group.bubbles[marked.single].value : null;

  bool get needsReview => status == GroupStatus.uncertain || status == GroupStatus.multiple;
}

class SheetReading {
  final SheetLayout layout;
  final List<GroupReading> groups;

  /// Straightened sheet, for showing the teacher what was read.
  final GrayImage warped;
  final double pxPerMm;

  SheetReading(this.layout, this.groups, this.warped, this.pxPerMm);

  Iterable<GroupReading> of(FieldKind k) => groups.where((g) => g.group.kind == k);

  String _digits(FieldKind k) => of(k).map((g) => g.value?.toString() ?? '?').join();

  /// Roll number; unreadable digits are '?'.
  String get roll => _digits(FieldKind.roll);
  String get subjectCode => _digits(FieldKind.subjectCode);

  /// Set index (0 = ক) or null when absent / unreadable.
  int? get setIndex {
    final s = of(FieldKind.setCode);
    return s.isEmpty ? null : s.first.value;
  }

  /// Option index per question, null when blank or ambiguous.
  List<int?> get answers => of(FieldKind.question).map((g) => g.value).toList();

  List<GroupReading> get needsReview => groups.where((g) => g.needsReview).toList();
}

/// Reads every bubble group from a straightened sheet image.
SheetReading readSheet(GrayImage warped, SheetLayout layout, double pxPerMm,
    {ReadOptions options = const ReadOptions()}) {
  final bg = PaperBackground.of(warped, (6 * pxPerMm).round());
  final dark = darknessMap(warped, bg);
  final w = warped.width, h = warped.height;

  double d(double xMm, double yMm) {
    final x = (xMm * pxPerMm).round(), y = (yMm * pxPerMm).round();
    if (x < 0 || y < 0 || x >= w || y >= h) return 0;
    return dark[y * w + x];
  }

  // 1. Timing marks: vertical drift per row (paper curl, imperfect corners).
  final markDy = <double?>[];
  for (final m in layout.timingMarks) {
    markDy.add(_findTimingMark(m, d, pxPerMm));
  }
  final known = markDy.whereType<double>().toList()..sort();
  final fallback = known.isEmpty ? 0.0 : known[known.length ~/ 2];
  final dys = [for (final v in markDy) v ?? fallback];

  double rowDy(double y) {
    var best = -1;
    var bestDist = 0.8;
    for (var i = 0; i < layout.timingMarks.length; i++) {
      final dist = (layout.timingMarks[i].cy - y).abs();
      if (dist < bestDist) {
        bestDist = dist;
        best = i;
      }
    }
    return best >= 0 ? dys[best] : fallback;
  }

  // Ring sample offsets around a bubble centre, at the printed outline.
  const r = SheetLayout.bubbleRadius;
  final ring = <Pt>[];
  for (final rr in [r - 0.12, r, r + 0.12]) {
    for (var a = 0; a < 24; a++) {
      final t = a * math.pi / 12;
      ring.add(Pt(rr * math.cos(t), rr * math.sin(t)));
    }
  }
  // Inner area samples (one per pixel) for measuring ink coverage.
  final inner = <Pt>[];
  final innerR = r * 0.72;
  final step = 1 / pxPerMm;
  for (var y = -innerR; y <= innerR; y += step) {
    for (var x = -innerR; x <= innerR; x += step) {
      if (x * x + y * y <= innerR * innerR) inner.add(Pt(x, y));
    }
  }
  // Whole inside of the bubble up to just short of the printed outline, for
  // spotting small stray marks anywhere in it.
  final whole = <Pt>[];
  final wholeR = r * 0.8;
  for (var y = -wholeR; y <= wholeR; y += step) {
    for (var x = -wholeR; x <= wholeR; x += step) {
      if (x * x + y * y <= wholeR * wholeR) whole.add(Pt(x, y));
    }
  }

  final readings = <GroupReading>[];
  for (final g in layout.groups) {
    final base = [
      for (final b in g.bubbles) Pt(b.center.x, b.center.y + rowDy(b.center.y)),
    ];

    // 2. Local search: shift the whole group to where its outlines are.
    var bestScore = -1.0, bx = 0.0, by = 0.0;
    final s = options.searchMm;
    const st = 0.15;
    for (var oy = -s; oy <= s + 1e-9; oy += st) {
      for (var ox = -s; ox <= s + 1e-9; ox += st) {
        var score = 0.0;
        for (final c in base) {
          for (final p in ring) {
            score += d(c.x + ox + p.x, c.y + oy + p.y);
          }
        }
        // Prefer small shifts when scores tie.
        score -= 0.02 * (ox * ox + oy * oy) * ring.length * base.length / 10;
        if (score > bestScore) {
          bestScore = score;
          bx = ox;
          by = oy;
        }
      }
    }
    final centers = [for (final c in base) Pt(c.x + bx, c.y + by)];

    // 3. Ink coverage inside each bubble.
    final fill = <double>[], touch = <double>[], faint = <double>[];
    for (final c in centers) {
      var ink = 0, light = 0;
      for (final p in inner) {
        final v = d(c.x + p.x, c.y + p.y);
        if (v >= options.inkDarkness) ink++;
        if (v >= options.faintDarkness) light++;
      }
      fill.add(ink / inner.length);
      faint.add(light / inner.length);
      var any = 0;
      for (final p in whole) {
        if (d(c.x + p.x, c.y + p.y) >= options.inkDarkness) any++;
      }
      touch.add(any / whole.length);
    }
    readings.add(_classify(g, fill, touch, faint, centers, options));
  }
  return SheetReading(layout, readings, warped, pxPerMm);
}

double? _findTimingMark(RectMm m, double Function(double, double) d, double pxPerMm) {
  const search = 3.0;
  final step = 1 / pxPerMm;
  final xs = <double>[];
  for (var x = m.x + 0.6; x <= m.x + m.w - 0.6; x += step) {
    xs.add(x);
  }
  // Mean darkness per row across the mark's width.
  final ys = <double>[];
  final prof = <double>[];
  for (var y = m.cy - search - m.h; y <= m.cy + search + m.h; y += step) {
    var s = 0.0;
    for (final x in xs) {
      s += d(x, y);
    }
    ys.add(y);
    prof.add(s / xs.length);
  }
  final win = math.max(1, (m.h * pxPerMm).round());
  var best = -1.0, bestI = -1;
  for (var i = 0; i + win <= prof.length; i++) {
    var s = 0.0;
    for (var k = 0; k < win; k++) {
      s += prof[i + k];
    }
    s /= win;
    final centre = ys[i] + (win - 1) * step / 2;
    if ((centre - m.cy).abs() > search) continue;
    if (s > best) {
      best = s;
      bestI = i;
    }
  }
  if (best < 0.4 || bestI < 0) return null;
  return ys[bestI] + (win - 1) * step / 2 - m.cy;
}

GroupReading _classify(
    BubbleGroup g, List<double> fill, List<double> touch, List<double> faint, List<Pt> centers,
    ReadOptions o) {
  final order = List.generate(fill.length, (i) => i)..sort((a, b) => fill[b].compareTo(fill[a]));
  final top = fill[order[0]];
  final marked = [for (var i = 0; i < fill.length; i++) if (fill[i] >= o.filled) i];
  final touched = [
    for (var i = 0; i < fill.length; i++)
      if (fill[i] >= o.stray || touch[i] >= o.stray || faint[i] >= o.faintStray) i,
  ];

  final GroupStatus status;
  if (marked.length > 1 || (touched.length > 1 && top >= o.partial)) {
    // Board rule: an answer plus any other pen mark in the row = cancelled.
    status = GroupStatus.multiple;
  } else if (marked.isEmpty) {
    status = top >= o.partial ? GroupStatus.uncertain : GroupStatus.blank;
  } else {
    status = GroupStatus.ok;
  }
  return GroupReading(g, fill, centers, marked, touched, status,
      top >= o.partial ? order[0] : null);
}

/// Mean darkness at the given photo points minus a reference, used to tell
/// which way up the sheet is.
double contrastAt(GrayImage im, Iterable<Pt> dark, Iterable<Pt> light) {
  double mean(Iterable<Pt> ps) {
    var s = 0.0, n = 0;
    for (final p in ps) {
      s += im.sample(p.x, p.y);
      n++;
    }
    return n == 0 ? 0 : s / n;
  }

  return mean(light) - mean(dark);
}
