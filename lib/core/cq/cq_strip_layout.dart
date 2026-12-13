import '../paper/paper_layout.dart' show StripLayout;
import '../sheet_layout.dart';

/// Where to read a Shifat's Tale CQ bubble strip, as the website sends it with
/// each CQ exam (`layout` in GET /api/omr/v1/cq-exams, made by
/// `cqStripScanLayout` in the website's src/lib/omr/cq-strip-layout.ts).
/// All positions are mm on the strip, from its top-left corner.
///
/// The code strip carries the exam's strip code with set 0, so a photo says
/// which exam it is.
class CqStripLayout {
  final int version;
  final double width, height;
  final double markerSize;

  /// Corner square centres: top-left, top-right, bottom-right, bottom-left.
  final List<Pt> markers;
  final StripLayout strip;
  final double bubbleRadius;

  /// One row per roll digit (left to right), each the centres of 0..9.
  final List<List<Pt>> roll;

  /// Hundreds, tens, units: each the centres of 0..9.
  final List<List<Pt>> marks;

  /// The "half a mark" bubble.
  final Pt half;

  /// As the website sent it, to keep on the phone.
  final Map<String, dynamic> json;

  const CqStripLayout({
    required this.version,
    required this.width,
    required this.height,
    required this.markerSize,
    required this.markers,
    required this.strip,
    required this.bubbleRadius,
    required this.roll,
    required this.marks,
    required this.half,
    required this.json,
  });

  factory CqStripLayout.fromJson(Map<String, dynamic> j) {
    Pt pt(Object? p) {
      final l = p as List;
      return Pt((l[0] as num).toDouble(), (l[1] as num).toDouble());
    }

    List<List<Pt>> rows(Object? r) => [
          for (final row in r as List) [for (final p in row as List) pt(p)],
        ];

    final size = j['size'] as List;
    final s = j['strip'] as Map<String, dynamic>;
    final layout = CqStripLayout(
      version: (j['v'] as num?)?.toInt() ?? 1,
      width: (size[0] as num).toDouble(),
      height: (size[1] as num).toDouble(),
      markerSize: (j['markerSize'] as num).toDouble(),
      markers: [for (final m in j['markers'] as List) pt(m)],
      strip: StripLayout(
        cells: (s['cells'] as num).toInt(),
        x0: (s['x0'] as num).toDouble(),
        y: (s['y'] as num).toDouble(),
        pitch: (s['pitch'] as num).toDouble(),
        cell: (s['cell'] as num).toDouble(),
      ),
      bubbleRadius: (j['bubbleRadius'] as num).toDouble(),
      roll: rows(j['roll']),
      marks: rows(j['marks']),
      half: pt(j['half']),
      json: j,
    );
    if (layout.markers.length != 4 || layout.strip.cells != 32 || layout.marks.length != 3) {
      throw const FormatException('CQ strip layout not understood');
    }
    for (final row in [...layout.roll, ...layout.marks]) {
      if (row.length != 10) throw const FormatException('CQ strip row without 10 bubbles');
    }
    return layout;
  }

  /// A crop around one row: the handwriting box on its left (9.4 mm before
  /// the 0 bubble on the website's strip) to just past the 9 bubble.
  RectMm rowRect(List<Pt> row) {
    final r = bubbleRadius;
    final x0 = row.first.x - 9.4 - 1.0, x1 = row.last.x + r + 0.8;
    return RectMm(x0, row.first.y - 2.6, x1 - x0, 5.2);
  }

  RectMm get halfRect => RectMm(half.x - bubbleRadius - 0.8, half.y - 2.6, 2 * bubbleRadius + 1.6, 5.2);
}
