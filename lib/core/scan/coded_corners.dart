import '../paper/code_strip.dart';
import '../paper/paper_layout.dart' show StripLayout;
import '../paper/paper_scanner.dart' show readStripBits;
import '../sheet_layout.dart';
import 'gray_image.dart';
import 'homography.dart';
import 'marker_detector.dart';

/// Finds a printed piece with four corner squares and a code strip (the
/// handwritten sticker, the CQ bubble strip): its code and its corner centres
/// in the photo, top-left first as printed, or null.
///
/// The code strip also says which way up the piece is, so every turn of the
/// four squares is tried. When something else in the photo shows dark
/// squares too (another sticker, a question paper's corners), every four of
/// them are tried.
(StripCode, List<Pt>)? findCodedCorners(GrayImage photo, List<Pt> markers, StripLayout strip,
    {int maxQuads = 60, bool Function(StripCode)? accept}) {
  (StripCode, List<Pt>)? tryQuad(List<Pt> found) {
    for (var rot = 0; rot < 4; rot++) {
      final pts = [for (var i = 0; i < 4; i++) found[(i + rot) % 4]];
      final h = Homography.fromPoints(markers, pts);
      final code = decodeStrip(readStripBits(photo, h, strip));
      if (code != null && (accept == null || accept(code))) return (code, pts);
    }
    return null;
  }

  final first = detectMarkers(photo);
  if (first != null) {
    final r = tryQuad(first);
    if (r != null) return r;
  }
  for (final quad in markerQuads(photo).take(maxQuads)) {
    final r = tryQuad(quad);
    if (r != null) return r;
  }
  return null;
}
