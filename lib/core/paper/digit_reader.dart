import 'dart:math' as math;
import 'dart:typed_data';

import '../scan/gray_image.dart';

/// Small CNN for one handwritten English digit (MNIST-style 28x28 input).
///
/// conv 5x5 (1→16) · relu · maxpool 2 · conv 5x5 (16→32) · relu · maxpool 2
/// · dense 1568→64 · relu · dense 64→10. Weights: `assets/models/digits_cnn.bin`
/// ("DGT1" then each tensor as little-endian float32), trained by
/// `tool/digits/train.py` on augmented MNIST.
class DigitModel {
  final Float32List c1w, c1b, c2w, c2b, f1w, f1b, f2w, f2b;

  DigitModel._(this.c1w, this.c1b, this.c2w, this.c2b, this.f1w, this.f1b, this.f2w, this.f2b);

  factory DigitModel.fromBytes(Uint8List bytes) {
    if (bytes.length < 4 || String.fromCharCodes(bytes.sublist(0, 4)) != 'DGT1') {
      throw const FormatException('not a digit model');
    }
    final data = ByteData.sublistView(bytes);
    var off = 4;
    Float32List take(int n) {
      final out = Float32List(n);
      for (var i = 0; i < n; i++, off += 4) {
        out[i] = data.getFloat32(off, Endian.little);
      }
      return out;
    }

    final m = DigitModel._(take(16 * 25), take(16), take(32 * 16 * 25), take(32), take(64 * 1568), take(64),
        take(10 * 64), take(10));
    if (off != bytes.length) throw const FormatException('digit model has the wrong size');
    return m;
  }

  /// Probability of each digit 0-9 for a 28x28 image (0 = paper, 1 = ink).
  List<double> predict(Float32List x) {
    final a = _pool(_conv(x, 1, 28, c1w, c1b, 16), 16, 28); // 16x14x14
    final b = _pool(_conv(a, 16, 14, c2w, c2b, 32), 32, 14); // 32x7x7
    final h = Float32List(64);
    for (var o = 0; o < 64; o++) {
      var s = f1b[o];
      final row = o * 1568;
      for (var i = 0; i < 1568; i++) {
        s += f1w[row + i] * b[i];
      }
      h[o] = s > 0 ? s : 0;
    }
    final logits = List<double>.filled(10, 0);
    for (var o = 0; o < 10; o++) {
      var s = f2b[o];
      for (var i = 0; i < 64; i++) {
        s += f2w[o * 64 + i] * h[i];
      }
      logits[o] = s;
    }
    final mx = logits.reduce(math.max);
    final e = [for (final l in logits) math.exp(l - mx)];
    final sum = e.reduce((a, b) => a + b);
    return [for (final v in e) v / sum];
  }

  /// 5x5 convolution, padding 2 (same size), then relu.
  static Float32List _conv(Float32List x, int cin, int n, Float32List w, Float32List bias, int cout) {
    final out = Float32List(cout * n * n);
    for (var o = 0; o < cout; o++) {
      for (var y = 0; y < n; y++) {
        for (var xx = 0; xx < n; xx++) {
          var s = bias[o];
          for (var c = 0; c < cin; c++) {
            final wb = (o * cin + c) * 25, xb = c * n * n;
            for (var ky = 0; ky < 5; ky++) {
              final yy = y + ky - 2;
              if (yy < 0 || yy >= n) continue;
              for (var kx = 0; kx < 5; kx++) {
                final xi = xx + kx - 2;
                if (xi < 0 || xi >= n) continue;
                s += w[wb + ky * 5 + kx] * x[xb + yy * n + xi];
              }
            }
          }
          out[(o * n + y) * n + xx] = s > 0 ? s : 0;
        }
      }
    }
    return out;
  }

  static Float32List _pool(Float32List x, int c, int n) {
    final m = n ~/ 2;
    final out = Float32List(c * m * m);
    for (var k = 0; k < c; k++) {
      for (var y = 0; y < m; y++) {
        for (var xx = 0; xx < m; xx++) {
          final b = k * n * n + 2 * y * n + 2 * xx;
          out[(k * m + y) * m + xx] = math.max(math.max(x[b], x[b + 1]), math.max(x[b + n], x[b + n + 1]));
        }
      }
    }
    return out;
  }
}

/// What was read from one roll box.
class DigitReading {
  /// The digit, when the model is sure enough.
  final int? value;

  /// Most likely digit and its probability, even when not sure.
  final int guess;
  final double confidence;

  /// Nothing written in the box.
  final bool empty;

  const DigitReading({this.value, required this.guess, required this.confidence, required this.empty});

  static const blank = DigitReading(guess: 0, confidence: 1, empty: true);
}

/// Probability a digit needs before it is accepted without the teacher.
const digitConfidence = 0.85;

/// Reads one box. [box] is a grayscale crop of the box's inside (its printed
/// border may still show at the edges), any resolution.
DigitReading readDigitBox(GrayImage box, DigitModel model) {
  final input = digitInput(box);
  if (input == null) return DigitReading.blank;
  final p = model.predict(input);
  var best = 0;
  for (var i = 1; i < 10; i++) {
    if (p[i] > p[best]) best = i;
  }
  return DigitReading(
    value: p[best] >= digitConfidence ? best : null,
    guess: best,
    confidence: p[best],
    empty: false,
  );
}

/// Turns a box crop into the model's 28x28 input the way MNIST was made:
/// ink only, fitted into 20x20 keeping its shape, centred by mass.
/// Returns null when the box is empty.
Float32List? digitInput(GrayImage box) {
  final w = box.width, h = box.height;
  // Paper brightness: a high percentile of the crop.
  final hist = List<int>.filled(256, 0);
  for (final v in box.data.take(w * h)) {
    hist[v]++;
  }
  var target = (w * h * 0.25).ceil(), paper = 255;
  for (; paper > 0; paper--) {
    target -= hist[paper];
    if (target <= 0) break;
  }
  if (paper < 40) paper = 40;
  final dark = Float32List(w * h);
  for (var i = 0; i < w * h; i++) {
    final d = 1 - box.data[i] / paper;
    dark[i] = d < 0 ? 0 : (d > 1 ? 1 : d);
  }

  // How dark the pen came out (light pens and shadows are fainter): the
  // darkest 0.5% of the box.
  double strongest() {
    final sorted = Float32List.fromList(dark)..sort();
    return sorted[(sorted.length * 0.995).floor().clamp(0, sorted.length - 1)];
  }

  final ink = (strongest() * 0.5).clamp(0.12, 0.3).toDouble();

  // Remove the printed border: rows / columns near the edge that are mostly dark.
  final edge = (math.min(w, h) * 0.18).ceil();
  bool lineRow(int y) {
    var n = 0;
    for (var x = 0; x < w; x++) {
      if (dark[y * w + x] > ink) n++;
    }
    return n > w * 0.55;
  }

  bool lineCol(int x) {
    var n = 0;
    for (var y = 0; y < h; y++) {
      if (dark[y * w + x] > ink) n++;
    }
    return n > h * 0.55;
  }

  void clearRow(int y) => dark.fillRange(y * w, (y + 1) * w, 0);
  void clearCol(int x) {
    for (var y = 0; y < h; y++) {
      dark[y * w + x] = 0;
    }
  }

  for (var y = 0; y < edge; y++) {
    if (lineRow(y)) clearRow(y);
    if (lineRow(h - 1 - y)) clearRow(h - 1 - y);
  }
  for (var x = 0; x < edge; x++) {
    if (lineCol(x)) clearCol(x);
    if (lineCol(w - 1 - x)) clearCol(w - 1 - x);
  }

  // An empty box has nothing much darker than paper once the border is gone.
  if (strongest() < 0.18) return null;

  // Pen strokes: connected dark regions, ignoring specks and leftovers of the border.
  final label = Int32List(w * h);
  final comps = <_Comp>[];
  final stack = <int>[];
  for (var s = 0; s < w * h; s++) {
    if (dark[s] < ink || label[s] != 0) continue;
    final c = _Comp();
    comps.add(c);
    label[s] = comps.length;
    stack.add(s);
    while (stack.isNotEmpty) {
      final p = stack.removeLast();
      final x = p % w, y = p ~/ w;
      c.add(x, y, dark[p]);
      for (final q in [if (x > 0) p - 1, if (x < w - 1) p + 1, if (y > 0) p - w, if (y < h - 1) p + w]) {
        if (dark[q] >= ink && label[q] == 0) {
          label[q] = comps.length;
          stack.add(q);
        }
      }
    }
  }
  final minArea = w * h * 0.004;
  final keep = <int>{};
  final biggest = comps.isEmpty ? 0 : comps.map((c) => c.area).reduce(math.max);
  for (var i = 0; i < comps.length; i++) {
    final c = comps[i];
    if (c.area < minArea || c.area < biggest * 0.08) continue;
    final bw = c.maxX - c.minX + 1, bh = c.maxY - c.minY + 1;
    final touchesEdge = c.minX <= 1 || c.minY <= 1 || c.maxX >= w - 2 || c.maxY >= h - 2;
    // a thin straight sliver along the edge is the printed border, not a pen stroke
    if (touchesEdge && (bw <= 3 || bh <= 3) && c.area < biggest) continue;
    // so is anything that stays in the band along one side (a border line
    // seen at a slant, or its shadow): a written digit reaches the middle
    final band = edge * 1.3;
    if (c.maxX < band || c.minX > w - 1 - band || c.maxY < band || c.minY > h - 1 - band) continue;
    keep.add(i + 1);
  }
  var total = 0.0;
  var minX = w, minY = h, maxX = -1, maxY = -1;
  for (var i = 0; i < w * h; i++) {
    if (!keep.contains(label[i])) {
      dark[i] = 0;
      continue;
    }
    total += dark[i];
    final x = i % w, y = i ~/ w;
    if (x < minX) minX = x;
    if (x > maxX) maxX = x;
    if (y < minY) minY = y;
    if (y > maxY) maxY = y;
  }
  // A written digit is a sizeable stroke; shadows and specks are not.
  if (maxX < 0 || total < w * h * 0.006 || maxY - minY + 1 < h * 0.3) return null;

  // Fit into 20x20 keeping the aspect ratio (area-averaged), then centre by mass in 28x28.
  final bw = maxX - minX + 1, bh = maxY - minY + 1;
  final scale = 20 / math.max(bw, bh);
  final tw = math.max(1, (bw * scale).round()), th = math.max(1, (bh * scale).round());
  final small = Float32List(tw * th);
  for (var y = 0; y < th; y++) {
    for (var x = 0; x < tw; x++) {
      final sx0 = minX + x / scale, sx1 = minX + (x + 1) / scale;
      final sy0 = minY + y / scale, sy1 = minY + (y + 1) / scale;
      var s = 0.0, n = 0.0;
      for (var yy = sy0.floor(); yy < sy1.ceil(); yy++) {
        for (var xx = sx0.floor(); xx < sx1.ceil(); xx++) {
          if (xx < 0 || yy < 0 || xx >= w || yy >= h) continue;
          s += dark[yy * w + xx];
          n += 1;
        }
      }
      small[y * tw + x] = n == 0 ? 0 : s / n;
    }
  }
  // Strengthen faint strokes the way MNIST's anti-aliased digits look.
  var peak = 0.0;
  for (final v in small) {
    if (v > peak) peak = v;
  }
  if (peak > 0) {
    for (var i = 0; i < small.length; i++) {
      small[i] = math.min(1, small[i] / peak * 1.15);
    }
  }
  var mx = 0.0, my = 0.0, m = 0.0;
  for (var y = 0; y < th; y++) {
    for (var x = 0; x < tw; x++) {
      final v = small[y * tw + x];
      mx += v * x;
      my += v * y;
      m += v;
    }
  }
  final ox = (14 - mx / m).round(), oy = (14 - my / m).round();
  final out = Float32List(28 * 28);
  for (var y = 0; y < th; y++) {
    for (var x = 0; x < tw; x++) {
      final X = x + ox, Y = y + oy;
      if (X < 0 || Y < 0 || X >= 28 || Y >= 28) continue;
      out[Y * 28 + X] = small[y * tw + x];
    }
  }
  return out;
}

class _Comp {
  int area = 0;
  int minX = 1 << 30, minY = 1 << 30, maxX = -1, maxY = -1;
  void add(int x, int y, double v) {
    area++;
    if (x < minX) minX = x;
    if (x > maxX) maxX = x;
    if (y < minY) minY = y;
    if (y > maxY) maxY = y;
  }
}
