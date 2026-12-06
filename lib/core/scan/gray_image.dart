import 'dart:math' as math;
import 'dart:typed_data';

import 'package:image/image.dart' as img;

/// 8-bit grayscale image, row-major. Camera Y planes can be wrapped directly.
class GrayImage {
  final int width, height;
  final Uint8List data;

  GrayImage(this.width, this.height, this.data)
      : assert(data.length >= width * height);

  GrayImage.blank(this.width, this.height, [int fill = 255])
      : data = Uint8List(width * height)..fillRange(0, width * height, fill);

  factory GrayImage.fromImage(img.Image src) {
    final out = Uint8List(src.width * src.height);
    var i = 0;
    for (final p in src) {
      out[i++] = p.luminance.toInt().clamp(0, 255);
    }
    return GrayImage(src.width, src.height, out);
  }

  /// Wraps a camera luminance plane that may have row padding.
  factory GrayImage.fromPlane(Uint8List bytes, int width, int height, int rowStride) {
    if (rowStride == width) return GrayImage(width, height, bytes);
    final out = Uint8List(width * height);
    for (var y = 0; y < height; y++) {
      out.setRange(y * width, (y + 1) * width, bytes, y * rowStride);
    }
    return GrayImage(width, height, out);
  }

  int at(int x, int y) => data[y * width + x];

  /// Bilinear sample; out-of-range reads return white.
  double sample(double x, double y) {
    if (x < 0 || y < 0 || x > width - 1 || y > height - 1) return 255;
    final x0 = x.floor(), y0 = y.floor();
    final x1 = math.min(x0 + 1, width - 1), y1 = math.min(y0 + 1, height - 1);
    final fx = x - x0, fy = y - y0;
    final a = data[y0 * width + x0], b = data[y0 * width + x1];
    final c = data[y1 * width + x0], d = data[y1 * width + x1];
    return (a * (1 - fx) + b * fx) * (1 - fy) + (c * (1 - fx) + d * fx) * fy;
  }

  /// Box-averaged downscale by an integer factor.
  GrayImage downscale(int f) {
    if (f <= 1) return this;
    final w = width ~/ f, h = height ~/ f;
    final out = Uint8List(w * h);
    final n = f * f;
    for (var y = 0; y < h; y++) {
      for (var x = 0; x < w; x++) {
        var s = 0;
        for (var dy = 0; dy < f; dy++) {
          final row = (y * f + dy) * width + x * f;
          for (var dx = 0; dx < f; dx++) {
            s += data[row + dx];
          }
        }
        out[y * w + x] = s ~/ n;
      }
    }
    return GrayImage(w, h, out);
  }

  GrayImage rotate180() {
    final n = width * height;
    final out = Uint8List(n);
    for (var i = 0; i < n; i++) {
      out[i] = data[n - 1 - i];
    }
    return GrayImage(width, height, out);
  }

  img.Image toImage() {
    final out = img.Image(width: width, height: height, numChannels: 1);
    var i = 0;
    for (final p in out) {
      p.r = data[i++];
    }
    return out;
  }
}

/// Estimates the paper brightness around every pixel, so darkness can be
/// measured relative to local lighting (shadows, uneven light from a phone).
///
/// Uses a high percentile per cell (paper is the brightest thing nearby),
/// light smoothing and bilinear interpolation.
class PaperBackground {
  final int cell;
  final int cols, rows;
  final Float32List values;

  PaperBackground._(this.cell, this.cols, this.rows, this.values);

  factory PaperBackground.of(GrayImage im, int cell) {
    final cols = (im.width / cell).ceil(), rows = (im.height / cell).ceil();
    final raw = Float32List(cols * rows);
    final hist = Int32List(256);
    for (var cy = 0; cy < rows; cy++) {
      for (var cx = 0; cx < cols; cx++) {
        hist.fillRange(0, 256, 0);
        final x0 = cx * cell, y0 = cy * cell;
        final x1 = math.min(x0 + cell, im.width), y1 = math.min(y0 + cell, im.height);
        var n = 0;
        for (var y = y0; y < y1; y += 2) {
          for (var x = x0; x < x1; x += 2) {
            hist[im.data[y * im.width + x]]++;
            n++;
          }
        }
        var target = (n * 0.1).ceil(), v = 255;
        for (; v > 0; v--) {
          target -= hist[v];
          if (target <= 0) break;
        }
        raw[cy * cols + cx] = v.toDouble();
      }
    }
    // Light 3x3 smoothing (no max: a max would leak bright paper across a
    // shadow edge and make shadowed paper look like ink).
    final values = Float32List(cols * rows);
    for (var cy = 0; cy < rows; cy++) {
      for (var cx = 0; cx < cols; cx++) {
        final centre = raw[cy * cols + cx];
        var s = 0.0, n = 0;
        for (var dy = -1; dy <= 1; dy++) {
          for (var dx = -1; dx <= 1; dx++) {
            final x = cx + dx, y = cy + dy;
            if (x < 0 || y < 0 || x >= cols || y >= rows) continue;
            final v = raw[y * cols + x];
            // Skip neighbours that are clearly not paper (markers, table).
            if (v < centre * 0.7) continue;
            s += v;
            n++;
          }
        }
        values[cy * cols + cx] = math.max(n == 0 ? centre : s / n, 40);
      }
    }
    return PaperBackground._(cell, cols, rows, values);
  }

  double at(double x, double y) {
    final gx = (x / cell - 0.5).clamp(0.0, cols - 1.0);
    final gy = (y / cell - 0.5).clamp(0.0, rows - 1.0);
    final x0 = gx.floor(), y0 = gy.floor();
    final x1 = math.min(x0 + 1, cols - 1), y1 = math.min(y0 + 1, rows - 1);
    final fx = gx - x0, fy = gy - y0;
    double v(int x, int y) => values[y * cols + x];
    return (v(x0, y0) * (1 - fx) + v(x1, y0) * fx) * (1 - fy) +
        (v(x0, y1) * (1 - fx) + v(x1, y1) * fx) * fy;
  }
}

/// Per-pixel "ink darkness" in 0..1: 0 = paper, 1 = black.
Float32List darknessMap(GrayImage im, PaperBackground bg) {
  final out = Float32List(im.width * im.height);
  for (var y = 0; y < im.height; y++) {
    for (var x = 0; x < im.width; x++) {
      final b = bg.at(x.toDouble(), y.toDouble());
      final d = 1 - im.data[y * im.width + x] / b;
      out[y * im.width + x] = d < 0 ? 0 : (d > 1 ? 1 : d);
    }
  }
  return out;
}
