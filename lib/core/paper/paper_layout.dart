import 'dart:math' as math;

import '../sheet_layout.dart';

/// Where everything sits on a printed question paper, as the Effy Tech website
/// stores it per set (`qs_exam_sets.layout`, see the website's
/// `features/question-sets/lib/scan.ts`). Every length is in millimetres from
/// the paper's top-left corner.
class PaperLayout {
  final double pageW, pageH;
  final double markerSize;

  /// Corner square centres: top-left, top-right, bottom-right, bottom-left.
  final List<Pt> markers;
  final StripLayout strip;

  /// The three handwritten roll boxes, left to right.
  final List<RectMm> roll;
  final List<PaperQuestion> questions;

  const PaperLayout({
    required this.pageW,
    required this.pageH,
    required this.markerSize,
    required this.markers,
    required this.strip,
    required this.roll,
    required this.questions,
  });

  factory PaperLayout.fromJson(Map<String, dynamic> j) {
    if (j['v'] != 1) throw const FormatException('unknown paper layout version');
    double n(Object? v) => (v as num).toDouble();
    RectMm rect(List l) => RectMm(n(l[0]), n(l[1]), n(l[2]), n(l[3]));
    final page = j['page'] as List;
    final s = j['strip'] as Map<String, dynamic>;
    final layout = PaperLayout(
      pageW: n(page[0]),
      pageH: n(page[1]),
      markerSize: n(j['markerSize']),
      markers: [for (final m in j['markers'] as List) Pt(n((m as List)[0]), n(m[1]))],
      strip: StripLayout(
        cells: s['cells'] as int,
        x0: n(s['x0']),
        y: n(s['y']),
        pitch: n(s['pitch']),
        cell: n(s['cell']),
      ),
      roll: [for (final r in j['roll'] as List) rect(r as List)],
      questions: [
        for (final q in j['questions'] as List)
          PaperQuestion(
            [
              for (final (j, b) in ((q as Map<String, dynamic>)['b'] as List).indexed)
                PaperBubble(rect(b as List), n(b[4]), parseMask((q['m'] as List?)?.elementAtOrNull(j))),
            ],
            own: q['own'] as bool? ?? false,
          ),
      ],
    );
    if (layout.markers.length != 4 || layout.roll.length != 3 || layout.strip.cells != stripCells) {
      throw const FormatException('paper layout is incomplete');
    }
    for (final q in layout.questions) {
      if (q.bubbles.length != 4) throw const FormatException('a question needs four bubbles');
    }
    return layout;
  }

  Map<String, dynamic> toJson() => {
        'v': 1,
        'page': [pageW, pageH],
        'markerSize': markerSize,
        'markers': [for (final m in markers) [m.x, m.y]],
        'strip': {'cells': strip.cells, 'x0': strip.x0, 'y': strip.y, 'pitch': strip.pitch, 'cell': strip.cell},
        'roll': [for (final r in roll) [r.x, r.y, r.w, r.h]],
        'questions': [
          for (final q in questions)
            {
              'b': [for (final b in q.bubbles) [b.rect.x, b.rect.y, b.rect.w, b.rect.h, b.ink]],
              'own': q.own,
              if (q.bubbles.every((b) => b.mask != null)) 'm': [for (final b in q.bubbles) maskToHex(b.mask!)],
            },
        ],
      };
}

/// The code strip between the bottom corner squares: cell centres at
/// (x0 + i * pitch, y), each a [cell] mm square, filled = 1.
class StripLayout {
  final int cells;
  final double x0, y, pitch, cell;
  const StripLayout({required this.cells, required this.x0, required this.y, required this.pitch, required this.cell});

  Pt center(int i) => Pt(x0 + i * pitch, y);
}

class PaperQuestion {
  /// ক খ গ ঘ in order.
  final List<PaperBubble> bubbles;

  /// The website drew these bubbles itself (the original scan had none it could find).
  final bool own;
  const PaperQuestion(this.bubbles, {this.own = false});
}

class PaperBubble {
  final RectMm rect;

  /// Share of dark pixels inside [rect] on the blank printed page (the printed
  /// letter and circle), so pen marks can be told apart from print.
  final double ink;

  /// Where the ring and letter are printed: [maskSize] x [maskSize] cells over
  /// [rect], row by row, true = printed. Null on papers made before the
  /// website stored it (then only [ink] is known).
  final List<bool>? mask;
  const PaperBubble(this.rect, this.ink, [this.mask]);

  static const maskSize = 16;

  /// Whether (x, y) mm is printed or within [slack] cells of print (camera
  /// blur and alignment). Outside the box counts as printed.
  bool nearPrint(double x, double y, [int slack = 1]) {
    final m = mask!;
    final cx = ((x - rect.x) / rect.w * maskSize).floor(), cy = ((y - rect.y) / rect.h * maskSize).floor();
    if (cx < 0 || cy < 0 || cx >= maskSize || cy >= maskSize) return true;
    for (var dy = -slack; dy <= slack; dy++) {
      for (var dx = -slack; dx <= slack; dx++) {
        final xx = cx + dx, yy = cy + dy;
        if (xx >= 0 && yy >= 0 && xx < maskSize && yy < maskSize && m[yy * maskSize + xx]) return true;
      }
    }
    return false;
  }

  /// Whether (x, y) mm is printed itself.
  bool printedAt(double x, double y) {
    final cx = ((x - rect.x) / rect.w * maskSize).floor(), cy = ((y - rect.y) / rect.h * maskSize).floor();
    if (cx < 0 || cy < 0 || cx >= maskSize || cy >= maskSize) return false;
    return mask![cy * maskSize + cx];
  }

  /// Whether the circle itself came out on the paper. Some saved papers lost
  /// the circle of an option (the website cut it off when it moved the
  /// options), and their mask then shows no ring: pupils fill a blank spot
  /// next to the option's text instead. Papers without masks: assumed yes.
  bool get ringPrinted {
    final m = mask;
    if (m == null) return true;
    var ring = 0;
    for (var k = 0; k < m.length; k++) {
      if (!m[k]) continue;
      final x = k % maskSize + 0.5 - maskSize / 2, y = k ~/ maskSize + 0.5 - maskSize / 2;
      final d = math.sqrt(x * x + y * y) / (maskSize / 2);
      if (d > 0.7 && d <= 1.0) ring++;
    }
    // a printed ring fills 30 or more of these 112 cells, a lost one under 20
    return ring >= 22;
  }
}

/// The website's 64 hex digits, first cell in the high bit of the first digit.
List<bool>? parseMask(Object? hex) {
  if (hex is! String || hex.length != 64) return null;
  final out = <bool>[];
  for (final ch in hex.split('')) {
    final v = int.tryParse(ch, radix: 16);
    if (v == null) return null;
    for (var b = 3; b >= 0; b--) {
      out.add((v >> b) & 1 == 1);
    }
  }
  return out;
}

String maskToHex(List<bool> m) {
  final sb = StringBuffer();
  for (var i = 0; i < m.length; i += 4) {
    sb.write(((m[i] ? 8 : 0) | (m[i + 1] ? 4 : 0) | (m[i + 2] ? 2 : 0) | (m[i + 3] ? 1 : 0)).toRadixString(16));
  }
  return sb.toString();
}

const stripCells = 32;
