import 'dart:math' as math;
import 'dart:typed_data';

import '../paper/code_strip.dart';
import '../paper/digit_reader.dart';
import '../scan/coded_corners.dart';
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

  /// Which sticker layout the photo showed.
  final StickerGeometry geometry;

  /// The roll boxes and marks boxes, left to right (layout 1: six and three;
  /// layout 2: six roll places, of which the unprinted read empty, and two).
  final List<DigitReading> roll;
  final List<DigitReading> marks;

  /// The "½" box (layout 2), or null.
  final TickReading? half;
  final GrayImage? halfImage;

  /// Each box as photographed (straightened, a little beyond its line), to
  /// show the teacher next to what was read.
  final List<GrayImage> rollImages;
  final List<GrayImage> marksImages;

  /// The whole sticker, straightened, to keep with the result.
  final GrayImage sticker;

  const StickerReading(this.code, this.roll, this.marks, this.rollImages, this.marksImages, this.sticker,
      {required this.geometry, this.half, this.halfImage});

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
  final (code, pts, geometry) = found;
  return readSticker(photo, code, pts, model, geometry: geometry);
}

/// Reads a sticker already found at [pts] (its corner centres, top-left first).
StickerReading readSticker(
  GrayImage photo,
  StripCode code,
  List<Pt> pts,
  DigitModel model, {
  StickerGeometry? geometry,
}) {
  final g = geometry ?? stickerV1;
  final h = Homography.fromPoints(g.markers, pts);
  final rollImages = [for (final r in g.roll) stickerBoxImage(photo, h, r, grow: g.readGrow)];
  final marksImages = [for (final r in g.marks) stickerBoxImage(photo, h, r, grow: g.readGrow)];
  DigitReading read(GrayImage box) => readDigitBox(evenLighting(box, (3 * stickerBoxPxPerMm).round()), model);
  final half = g.half;
  final halfImage = half == null ? null : stickerBoxImage(photo, h, half, grow: 0.4);
  return StickerReading(
    code,
    [for (final b in rollImages) read(b)],
    [for (final b in marksImages) read(b)],
    rollImages,
    marksImages,
    stickerBoxImage(photo, h, RectMm(0, 0, g.w, g.h), pxPerMm: stickerKeepPxPerMm, grow: 0),
    geometry: g,
    half: half == null ? null : readTick(stickerBoxImage(photo, h, _inside(half, 0.6), grow: 0)),
    halfImage: halfImage,
  );
}

RectMm _inside(RectMm r, double by) => RectMm(r.x + by, r.y + by, r.w - 2 * by, r.h - 2 * by);

/// The sticker's code, its corner centres in the photo (top-left first, as
/// printed) and its layout, or null when no sticker is found. The small
/// layout is tried first; a strip read with one layout's geometry must carry
/// that layout's set, so the two are never mixed up.
(StripCode, List<Pt>, StickerGeometry)? findStickerCorners(GrayImage photo) {
  for (final g in stickerGeometries) {
    final r = findCodedCorners(photo, g.markers, g.strip, accept: (c) => g.sets.contains(c.setIndex));
    if (r != null) return (r.$1, r.$2, g);
  }
  return null;
}

/// Whether the "½" box is ticked: the share of pen-dark pixels inside its
/// line. A tick or a cross covers far more than the paper's specks.
class TickReading {
  final bool ticked;
  final bool unsure;
  const TickReading(this.ticked, {this.unsure = false});
}

TickReading readTick(GrayImage inner) {
  final g = evenLighting(inner, (2 * stickerBoxPxPerMm).round());
  var dark = 0;
  for (final v in g.data) {
    if (v < 150) dark++;
  }
  final share = dark / math.max(g.data.length, 1);
  if (share >= 0.06) return const TickReading(true);
  if (share >= 0.025) return const TickReading(true, unsure: true);
  return const TickReading(false);
}

/// One box from the photo, grown by [grow] mm all round.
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
