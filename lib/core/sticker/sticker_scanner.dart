import 'dart:math' as math;
import 'dart:typed_data';

import '../paper/code_strip.dart';
import '../paper/digit_reader.dart';
import '../paper/paper_scanner.dart' show readStripBits;
import '../scan/gray_image.dart';
import '../scan/homography.dart';
import '../scan/marker_detector.dart';
import '../scan/omr_scanner.dart' show ScanException;
import '../sheet_layout.dart';
import 'sticker_layout.dart';

/// What a photo of a sticker gave.
class StickerReading {
  /// The sticker's code strip (a Shifat's Tale exam, or the plain sticker).
  final StripCode code;

  /// The six roll boxes and three marks boxes, left to right.
  final List<DigitReading> roll;
  final List<DigitReading> marks;

  /// Each box as photographed (straightened, a little beyond its line), to
  /// show the teacher next to what was read.
  final List<GrayImage> rollImages;
  final List<GrayImage> marksImages;

  /// The whole sticker, straightened, to keep with the result.
  final GrayImage sticker;

  const StickerReading(this.code, this.roll, this.marks, this.rollImages, this.marksImages, this.sticker);

  bool get plain => isPlainSticker(code);
}

/// Pixels per mm the boxes are read at (the digit model gets 28 px anyway).
const stickerBoxPxPerMm = 12.0;

/// Pixels per mm of the sticker picture kept with each result (99 mm → 792 px).
const stickerKeepPxPerMm = 8.0;

/// Full pipeline for a sticker photo: corner squares → code strip (which
/// also says which way up the sticker is) → each box straight from the photo
/// → lighting evened out → digit model.
///
/// Pure Dart; run it in an isolate.
StickerReading scanSticker(GrayImage photo, DigitModel model) {
  final found = findStickerCorners(photo);
  if (found == null) {
    final any = detectMarkers(photo) != null || markerQuads(photo).isNotEmpty;
    throw ScanException(any
        ? 'স্টিকারের উপরের কোড পড়া যায়নি। স্টিকারটা সোজা করে, আলোতে রেখে আবার ছবি তুলুন।'
        : 'স্টিকারের চার কোণার কালো চিহ্ন পাওয়া যায়নি। স্টিকারটা ফ্রেমের প্রায় পুরো চওড়া জুড়ে রাখুন।');
  }
  final (code, pts) = found;
  final h = Homography.fromPoints(StickerLayout.markers, pts);
  final rollImages = [for (final r in StickerLayout.roll) stickerBoxImage(photo, h, r)];
  final marksImages = [for (final r in StickerLayout.marks) stickerBoxImage(photo, h, r)];
  DigitReading read(GrayImage box) => readDigitBox(evenLighting(box, (3 * stickerBoxPxPerMm).round()), model);
  return StickerReading(
    code,
    [for (final b in rollImages) read(b)],
    [for (final b in marksImages) read(b)],
    rollImages,
    marksImages,
    stickerBoxImage(photo, h, const RectMm(0, 0, StickerLayout.w, StickerLayout.h),
        pxPerMm: stickerKeepPxPerMm, grow: 0),
  );
}

/// The sticker's code and its corner centres in the photo (top-left first,
/// as printed), or null when no sticker is found.
(StripCode, List<Pt>)? findStickerCorners(GrayImage photo) {
  (StripCode, List<Pt>)? tryQuad(List<Pt> found) {
    for (var rot = 0; rot < 4; rot++) {
      final pts = [for (var i = 0; i < 4; i++) found[(i + rot) % 4]];
      final h = Homography.fromPoints(StickerLayout.markers, pts);
      final code = decodeStrip(readStripBits(photo, h, StickerLayout.strip));
      if (code != null) return (code, pts);
    }
    return null;
  }

  final first = detectMarkers(photo);
  if (first != null) {
    final r = tryQuad(first);
    if (r != null) return r;
  }
  // Something else in the photo shows dark squares too (another sticker, a
  // question paper's corners): try every four of them.
  for (final quad in markerQuads(photo).take(60)) {
    final r = tryQuad(quad);
    if (r != null) return r;
  }
  return null;
}

/// One box from the photo, grown by [StickerLayout.readGrow] all round.
GrayImage stickerBoxImage(GrayImage photo, Homography h, RectMm box,
    {double pxPerMm = stickerBoxPxPerMm, double grow = StickerLayout.readGrow}) {
  final x0 = box.x - grow, y0 = box.y - grow;
  final w = ((box.w + 2 * grow) * pxPerMm).round(), hh = ((box.h + 2 * grow) * pxPerMm).round();
  final out = Uint8List(w * hh);
  for (var y = 0; y < hh; y++) {
    for (var x = 0; x < w; x++) {
      final p = h.map(x0 + (x + 0.5) / pxPerMm, y0 + (y + 0.5) / pxPerMm);
      out[y * w + x] = photo.sample(p.x, p.y).round().clamp(0, 255);
    }
  }
  return GrayImage(w, hh, out);
}

/// Divides out the paper's brightness around each pixel, so a shadow edge
/// across a box is not taken for a pen stroke. The paper is found by a
/// closing (max then min over [window] px, wider than any pen stroke), which
/// keeps the sharp edge of a shadow but drops thin strokes and lines.
GrayImage evenLighting(GrayImage g, int window) {
  final w = g.width, h = g.height;
  final r = window ~/ 2;
  Uint8List pass(Uint8List src, bool horizontal, bool takeMax) {
    final out = Uint8List(w * h);
    for (var y = 0; y < h; y++) {
      for (var x = 0; x < w; x++) {
        var v = takeMax ? 0 : 255;
        for (var k = -r; k <= r; k++) {
          final xx = horizontal ? x + k : x, yy = horizontal ? y : y + k;
          if (xx < 0 || yy < 0 || xx >= w || yy >= h) continue;
          final s = src[yy * w + xx];
          if (takeMax ? s > v : s < v) v = s;
        }
        out[y * w + x] = v;
      }
    }
    return out;
  }

  final closed = pass(pass(pass(pass(g.data, true, true), false, true), true, false), false, false);
  final out = Uint8List(w * h);
  for (var i = 0; i < w * h; i++) {
    final paper = math.max(closed[i], 1);
    out[i] = (g.data[i] / paper * 245).round().clamp(0, 255);
  }
  return GrayImage(w, h, out);
}
