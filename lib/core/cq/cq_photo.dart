import '../paper/digit_reader.dart';
import '../scan/gray_image.dart';
import '../scan/omr_scanner.dart' show ScanException;
import '../sticker/sticker_scanner.dart';
import 'cq_strip_layout.dart';
import 'cq_strip_scanner.dart';

/// A photo for a Shifat's Tale CQ exam: either the website's bubble strip or
/// a handwritten roll/marks sticker. Exactly one of the two is set.
class CqPhotoReading {
  final CqStripReading? strip;
  final StickerReading? sticker;
  const CqPhotoReading.strip(CqStripReading this.strip) : sticker = null;
  const CqPhotoReading.sticker(StickerReading this.sticker) : strip = null;
}

/// Finds whichever of the two is in the photo and reads it. Pure Dart; run
/// it in an isolate. Which exam the code belongs to is the caller's to check.
CqPhotoReading scanCqPhotoGray(GrayImage photo, CqStripLayout layout, DigitModel digits) {
  final cq = findCqStrip(photo, layout);
  if (cq != null) return CqPhotoReading.strip(readCqStrip(photo, cq.$1, cq.$2, layout));
  final st = findStickerCorners(photo);
  if (st != null) return CqPhotoReading.sticker(readSticker(photo, st.$1, st.$2, digits, geometry: st.$3));
  throw const ScanException('CQ স্ট্রিপ বা নম্বরের স্টিকার পাওয়া যায়নি। চার কোণার কালো চিহ্ন যেন ছবিতে থাকে, '
      'আর স্ট্রিপটা ফ্রেমের প্রায় পুরো চওড়া জুড়ে রাখুন।');
}
