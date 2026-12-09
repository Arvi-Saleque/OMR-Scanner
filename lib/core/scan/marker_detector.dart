import 'dart:math' as math;
import 'dart:typed_data';

import '../sheet_layout.dart';
import 'gray_image.dart';

class _Blob {
  int area = 0;
  double sx = 0, sy = 0, sxx = 0, syy = 0;
  int minX = 1 << 30, minY = 1 << 30, maxX = -1, maxY = -1;
  final List<int> pixels = [];

  double get cx => sx / area;
  double get cy => sy / area;
}

/// Finds the four solid black corner squares of the sheet in a photo.
///
/// Returns their centres in photo pixels, ordered top-left, top-right,
/// bottom-right, bottom-left *as seen in the photo* (the sheet itself may be
/// rotated; the scanner resolves that with the timing marks), or null.
List<Pt>? detectMarkers(GrayImage photo) {
  // Try a fast pass first, then a finer one for sheets far from the camera.
  for (final size in [1600, 2600]) {
    final r = _detectAt(photo, size);
    if (r != null) return r;
    if (math.max(photo.width, photo.height) <= size) break;
  }
  return null;
}

/// Every four of the photo's corner-square candidates that could be the
/// sheet's corners, in the same order as [detectMarkers], the widest first.
/// For when the usual pick is wrong: another sheet lying under or beside the
/// page shows its own squares, and the corner-most of them is not this
/// page's. The caller tells the right four apart (the question paper by its
/// code strip).
List<List<Pt>> markerQuads(GrayImage photo) {
  final out = <(double, List<Pt>)>[];
  final seen = <String>{};
  // a square printed faintly (low toner) only shows at a lighter level
  for (final (size, level) in [(1600, 0.55), (1600, 0.75), (2600, 0.55), (2600, 0.75)]) {
    if (size > 1600 && math.max(photo.width, photo.height) <= 1600) break;
    final (pool, f) = _candidates(photo, size, level);
    final n = math.min(pool.length, 12);
    for (var a = 0; a < n; a++) {
      for (var b = a + 1; b < n; b++) {
        for (var c = b + 1; c < n; c++) {
          for (var d = c + 1; d < n; d++) {
            final quad = [pool[a], pool[b], pool[c], pool[d]];
            final areas = quad.map((q) => q.area).toList();
            if (areas.reduce(math.max) > 4 * areas.reduce(math.min)) continue;
            // clockwise round their middle, starting top-left
            final mx = quad.map((q) => q.cx).reduce((p, q) => p + q) / 4;
            final my = quad.map((q) => q.cy).reduce((p, q) => p + q) / 4;
            quad.sort((p, q) => math.atan2(p.cy - my, p.cx - mx).compareTo(math.atan2(q.cy - my, q.cx - mx)));
            final pts = quad.map((q) => Pt((q.cx + 0.5) * f - 0.5, (q.cy + 0.5) * f - 0.5)).toList();
            if (!_isConvex(pts)) continue;
            final span = _polygonArea(pts);
            if (span < photo.width * photo.height * 0.08) continue;
            final key = pts.map((p) => '${(p.x / 8).round()},${(p.y / 8).round()}').join(' ');
            if (seen.add(key)) out.add((span, pts));
          }
        }
      }
    }
  }
  out.sort((a, b) => b.$1.compareTo(a.$1));
  return [for (final q in out) q.$2];
}

/// Every three of the photo's corner-square candidates, clockwise, with the
/// squares' side in photo px: for a page whose fourth square is covered,
/// torn or printed too faintly. The caller puts the fourth where the page's
/// shape says it must be.
List<(List<Pt>, double)> markerTriples(GrayImage photo) {
  final out = <(List<Pt>, double)>[];
  for (final size in [1600, 2600]) {
    final (pool, f) = _candidates(photo, size);
    final n = math.min(pool.length, 10);
    for (var a = 0; a < n; a++) {
      for (var b = a + 1; b < n; b++) {
        for (var c = b + 1; c < n; c++) {
          final tri = [pool[a], pool[b], pool[c]];
          final areas = tri.map((q) => q.area).toList();
          if (areas.reduce(math.max) > 4 * areas.reduce(math.min)) continue;
          final mx = tri.map((q) => q.cx).reduce((p, q) => p + q) / 3;
          final my = tri.map((q) => q.cy).reduce((p, q) => p + q) / 3;
          tri.sort((p, q) => math.atan2(p.cy - my, p.cx - mx).compareTo(math.atan2(q.cy - my, q.cx - mx)));
          final pts = tri.map((q) => Pt((q.cx + 0.5) * f - 0.5, (q.cy + 0.5) * f - 0.5)).toList();
          // a page's corners: far apart
          final ab = math.sqrt(math.pow(pts[0].x - pts[1].x, 2) + math.pow(pts[0].y - pts[1].y, 2));
          final bc = math.sqrt(math.pow(pts[1].x - pts[2].x, 2) + math.pow(pts[1].y - pts[2].y, 2));
          if (ab * bc < photo.width * photo.height * 0.16) continue;
          final side = math.sqrt(areas.reduce((p, q) => p + q) / 3) * f;
          out.add((pts, side));
        }
      }
    }
    if (out.isNotEmpty || math.max(photo.width, photo.height) <= size) break;
  }
  return out;
}

List<Pt>? _detectAt(GrayImage photo, int workSize) {
  final (pool, f) = _candidates(photo, workSize);
  if (pool.length < 4) return null;

  _Blob pick(double Function(_Blob) score) =>
      pool.reduce((a, b) => score(a) >= score(b) ? a : b);
  final tl = pick((b) => -(b.cx + b.cy));
  final tr = pick((b) => b.cx - b.cy);
  final br = pick((b) => b.cx + b.cy);
  final bl = pick((b) => b.cy - b.cx);
  final quad = [tl, tr, br, bl];
  if (quad.toSet().length != 4) return null;

  final areas = quad.map((b) => b.area).toList();
  if (areas.reduce(math.max) > 4 * areas.reduce(math.min)) return null;

  final pts = quad
      .map((b) => Pt((b.cx + 0.5) * f - 0.5, (b.cy + 0.5) * f - 0.5))
      .toList();
  if (!_isConvex(pts)) return null;
  // The markers must span a reasonable part of the photo.
  final span = _polygonArea(pts);
  if (span < photo.width * photo.height * 0.08) return null;
  return pts;
}

/// The solid black squares of the photo at about [workSize] px, the largest
/// first, and the downscale factor they were found at.
(List<_Blob>, int) _candidates(GrayImage photo, int workSize, [double level = 0.55]) {
  final f = math.max(1, (math.max(photo.width, photo.height) / workSize).floor());
  final im = photo.downscale(f);
  final w = im.width, h = im.height;
  final bg = PaperBackground.of(im, math.max(16, math.max(w, h) ~/ 14));

  final dark = Uint8List(w * h);
  for (var y = 0; y < h; y++) {
    for (var x = 0; x < w; x++) {
      final b = bg.at(x.toDouble(), y.toDouble());
      if (im.data[y * w + x] < b * level) dark[y * w + x] = 1;
    }
  }

  // Connected components (4-neighbour flood fill).
  final seen = Uint8List(w * h);
  final stack = Int32List(w * h);
  final candidates = <_Blob>[];
  final minArea = math.max(30, (w * h) ~/ 20000);
  for (var start = 0; start < w * h; start++) {
    if (dark[start] == 0 || seen[start] == 1) continue;
    final blob = _Blob();
    var sp = 0;
    stack[sp++] = start;
    seen[start] = 1;
    while (sp > 0) {
      final p = stack[--sp];
      final x = p % w, y = p ~/ w;
      blob
        ..area += 1
        ..sx += x
        ..sy += y
        ..sxx += x * x.toDouble()
        ..syy += y * y.toDouble();
      blob.pixels.add(p);
      if (x < blob.minX) blob.minX = x;
      if (x > blob.maxX) blob.maxX = x;
      if (y < blob.minY) blob.minY = y;
      if (y > blob.maxY) blob.maxY = y;
      if (x > 0 && dark[p - 1] == 1 && seen[p - 1] == 0) {
        seen[p - 1] = 1;
        stack[sp++] = p - 1;
      }
      if (x < w - 1 && dark[p + 1] == 1 && seen[p + 1] == 0) {
        seen[p + 1] = 1;
        stack[sp++] = p + 1;
      }
      if (y > 0 && dark[p - w] == 1 && seen[p - w] == 0) {
        seen[p - w] = 1;
        stack[sp++] = p - w;
      }
      if (y < h - 1 && dark[p + w] == 1 && seen[p + w] == 0) {
        seen[p + w] = 1;
        stack[sp++] = p + w;
      }
    }
    if (blob.area >= minArea && _isSolidSquare(blob, w, h)) candidates.add(blob);
    blob.pixels.clear();
  }
  if (candidates.length < 4) return (const <_Blob>[], f);

  candidates.sort((a, b) => b.area.compareTo(a.area));
  final pool = candidates.take(10).toList();
  // Ignore squares much smaller than the larger ones (QR modules, ticks).
  final ref = pool.length >= 4 ? pool[3].area : pool.last.area;
  pool.removeWhere((b) => b.area < ref * 0.35);
  return (pool, f);
}

bool _isSolidSquare(_Blob b, int w, int h) {
  if (b.minX == 0 || b.minY == 0 || b.maxX == w - 1 || b.maxY == h - 1) return false;
  final bw = b.maxX - b.minX + 1, bh = b.maxY - b.minY + 1;
  if (bw < 6 || bh < 6) return false;
  if (bw > 3 * bh || bh > 3 * bw) return false;
  if (b.area / (bw * bh) < 0.45) return false;

  // A solid square has total variance area/6 whatever its rotation; holes,
  // outlines and text have far more variance for their area.
  final mx = b.cx, my = b.cy;
  final vx = b.sxx / b.area - mx * mx, vy = b.syy / b.area - my * my;
  final ratio = b.area / (6 * (vx + vy));
  if (ratio < 0.8 || ratio > 1.2) return false;

  // Square vs disk (a filled bubble): a square's farthest pixel is at
  // half-diagonal, giving maxDist^2/area ~ 0.5; a disk gives 1/pi ~ 0.32.
  var maxD = 0.0;
  for (final p in b.pixels) {
    final dx = p % w - mx, dy = p ~/ w - my;
    final d = dx * dx + dy * dy;
    if (d > maxD) maxD = d;
  }
  return maxD / b.area > 0.41;
}

bool _isConvex(List<Pt> p) {
  var sign = 0;
  for (var i = 0; i < 4; i++) {
    final a = p[i], b = p[(i + 1) % 4], c = p[(i + 2) % 4];
    final cross = (b.x - a.x) * (c.y - b.y) - (b.y - a.y) * (c.x - b.x);
    final s = cross > 0 ? 1 : -1;
    if (sign == 0) {
      sign = s;
    } else if (s != sign) {
      return false;
    }
  }
  return true;
}

double _polygonArea(List<Pt> p) {
  var a = 0.0;
  for (var i = 0; i < p.length; i++) {
    final q = p[(i + 1) % p.length];
    a += p[i].x * q.y - q.x * p[i].y;
  }
  return a.abs() / 2;
}
