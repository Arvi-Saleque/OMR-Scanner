import '../sheet_layout.dart';
import 'bubble_reader.dart';
import 'gray_image.dart';
import 'homography.dart';
import 'marker_detector.dart';

export 'bubble_reader.dart';
export 'gray_image.dart';

class ScanException implements Exception {
  final String message;
  const ScanException(this.message);
  @override
  String toString() => message;
}

/// Full pipeline: photo -> corner markers -> orientation -> straighten -> read.
///
/// Pure Dart, no native dependencies; run it in an isolate (`Isolate.run`)
/// from the UI.
SheetReading scanSheet(
  GrayImage photo,
  SheetLayout layout, {
  double pxPerMm = 6,
  ReadOptions options = const ReadOptions(),
}) {
  final found = detectMarkers(photo);
  if (found == null) {
    throw const ScanException('শিটের চার কোণার কালো চিহ্ন পাওয়া যায়নি। পুরো শিট ফ্রেমে রেখে আবার ছবি তুলুন।');
  }

  // The four markers look identical, so try each rotation and keep the one
  // where the timing marks (left edge) land on ink and the gaps on paper.
  final mm = layout.markerCenters;
  var best = found;
  var bestScore = double.negativeInfinity;
  for (var rot = 0; rot < 4; rot++) {
    final pts = [for (var i = 0; i < 4; i++) found[(i + rot) % 4]];
    final h = Homography.fromPoints(mm, pts);
    final on = <Pt>[], off = <Pt>[];
    for (final t in layout.timingMarks) {
      on.add(h.map(t.cx, t.cy));
      off.add(h.map(t.cx + 6, t.cy));
      off.add(h.map(t.cx, t.cy + 2.4));
    }
    final score = contrastAt(photo, on, off);
    if (score > bestScore) {
      bestScore = score;
      best = pts;
    }
  }
  if (bestScore < 30) {
    throw const ScanException('শিটটি চেনা যায়নি। আলো ভালো জায়গায় সোজা করে আবার ছবি তুলুন।');
  }

  final warped = warpSheet(photo, best, mm, pxPerMm);
  return readSheet(warped, layout, pxPerMm, options: options);
}
