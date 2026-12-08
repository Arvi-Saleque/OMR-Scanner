import 'dart:typed_data';

import '../sheet_layout.dart';
import 'gray_image.dart';

/// 3x3 projective transform.
class Homography {
  final Float64List m; // row-major, m[8] == 1

  Homography(this.m);

  /// Solves for H such that H(src[i]) == dst[i] for four point pairs.
  factory Homography.fromPoints(List<Pt> src, List<Pt> dst) {
    assert(src.length == 4 && dst.length == 4);
    final a = List.generate(8, (_) => Float64List(9));
    for (var i = 0; i < 4; i++) {
      final x = src[i].x, y = src[i].y, u = dst[i].x, v = dst[i].y;
      a[2 * i].setAll(0, [x, y, 1, 0, 0, 0, -u * x, -u * y, u]);
      a[2 * i + 1].setAll(0, [0, 0, 0, x, y, 1, -v * x, -v * y, v]);
    }
    // Gaussian elimination with partial pivoting.
    for (var c = 0; c < 8; c++) {
      var p = c;
      for (var r = c + 1; r < 8; r++) {
        if (a[r][c].abs() > a[p][c].abs()) p = r;
      }
      if (a[p][c].abs() < 1e-12) {
        throw ArgumentError('degenerate point configuration');
      }
      final t = a[c];
      a[c] = a[p];
      a[p] = t;
      for (var r = 0; r < 8; r++) {
        if (r == c) continue;
        final f = a[r][c] / a[c][c];
        if (f == 0) continue;
        for (var k = c; k < 9; k++) {
          a[r][k] -= f * a[c][k];
        }
      }
    }
    final h = Float64List(9);
    for (var i = 0; i < 8; i++) {
      h[i] = a[i][8] / a[i][i];
    }
    h[8] = 1;
    return Homography(h);
  }

  Pt map(double x, double y) {
    final w = m[6] * x + m[7] * y + m[8];
    return Pt((m[0] * x + m[1] * y + m[2]) / w, (m[3] * x + m[4] * y + m[5]) / w);
  }
}

/// Produces a straightened, page-aligned image of the sheet at [pxPerMm],
/// given where the four marker centres are in the photo.
GrayImage warpSheet(GrayImage photo, List<Pt> markerCentersInPhoto,
    List<Pt> markerCentersMm, double pxPerMm,
    {double pageW = SheetLayout.pageW, double pageH = SheetLayout.pageH}) {
  final w = (pageW * pxPerMm).round();
  final h = (pageH * pxPerMm).round();
  final dst = markerCentersMm.map((p) => Pt(p.x * pxPerMm, p.y * pxPerMm)).toList();
  final hm = Homography.fromPoints(dst, markerCentersInPhoto);
  final m = hm.m;
  final out = Uint8List(w * h);
  for (var y = 0; y < h; y++) {
    // Incremental evaluation of the projective map along the row.
    var nx = m[1] * y + m[2], ny = m[4] * y + m[5], nw = m[7] * y + m[8];
    for (var x = 0; x < w; x++) {
      final iw = 1 / nw;
      out[y * w + x] = photo.sample(nx * iw, ny * iw).round();
      nx += m[0];
      ny += m[3];
      nw += m[6];
    }
  }
  return GrayImage(w, h, out);
}
