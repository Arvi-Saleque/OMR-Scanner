import 'dart:isolate';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:camera/camera.dart';
import 'package:flutter/services.dart' show rootBundle;
import 'package:image/image.dart' as img;

import '../core/cq/cq_photo.dart';
import '../core/cq/cq_strip_layout.dart';
import '../core/paper/digit_reader.dart';
import '../core/paper/paper_scanner.dart';
import '../core/scan/marker_detector.dart';
import '../core/scan/omr_scanner.dart';
import '../core/sheet_config.dart';
import '../core/sheet_layout.dart';
import '../core/sticker/sticker_scanner.dart';
import '../models/online_exam.dart';

/// Decodes a captured photo and reads it, off the UI thread.
Future<SheetReading> scanPhoto(Uint8List jpeg, SheetConfig config) => Isolate.run(() {
      final decoded = img.decodeImage(jpeg);
      if (decoded == null) throw const ScanException('ছবিটি পড়া যায়নি, আবার তুলুন।');
      var gray = GrayImage.fromImage(decoded);
      // Very large photos add time without adding accuracy.
      final longest = gray.width > gray.height ? gray.width : gray.height;
      if (longest > 4200) gray = gray.downscale((longest / 3200).ceil());
      return scanSheet(gray, SheetLayout(config));
    });

GrayImage _decodePhoto(Uint8List jpeg) {
  final decoded = img.decodeImage(jpeg);
  if (decoded == null) throw const ScanException('ছবিটি পড়া যায়নি, আবার তুলুন।');
  var gray = GrayImage.fromImage(decoded);
  final longest = gray.width > gray.height ? gray.width : gray.height;
  if (longest > 4200) gray = gray.downscale((longest / 3200).ceil());
  return gray;
}

DigitModel? _digits;

/// The handwritten-digit model for roll boxes (loaded once).
Future<DigitModel> digitModel() async => _digits ??=
    DigitModel.fromBytes((await rootBundle.load('assets/models/digits_cnn.bin')).buffer.asUint8List());

/// Reads a photographed question paper of [exam], off the UI thread.
Future<PaperReading> scanPaperPhoto(Uint8List jpeg, OnlineExam exam, DigitModel digits) {
  final layouts = {for (final s in exam.sets) s.index: s.layout};
  final code = exam.code;
  return Isolate.run(() => scanPaper(
        _decodePhoto(jpeg),
        (c) => c.examCode == code ? layouts[c.setIndex] : null,
        layouts.values.first,
        digits: digits,
      ));
}

/// Reads a photographed handwritten roll/marks sticker, off the UI thread.
Future<StickerReading> scanStickerPhoto(Uint8List jpeg, DigitModel digits) =>
    Isolate.run(() => scanSticker(_decodePhoto(jpeg), digits));

/// Reads a photo for a Shifat's Tale CQ exam (bubble strip or handwritten
/// sticker), off the UI thread.
Future<CqPhotoReading> scanCqPhoto(Uint8List jpeg, CqStripLayout layout, DigitModel digits) =>
    Isolate.run(() => scanCqPhotoGray(_decodePhoto(jpeg), layout, digits));

/// Grayscale view of a live camera frame (Android YUV or iOS BGRA).
GrayImage? frameToGray(CameraImage frame) {
  final p = frame.planes.first;
  switch (frame.format.group) {
    case ImageFormatGroup.yuv420:
    case ImageFormatGroup.nv21:
      return GrayImage.fromPlane(p.bytes, frame.width, frame.height, p.bytesPerRow);
    case ImageFormatGroup.bgra8888:
      final out = Uint8List(frame.width * frame.height);
      for (var y = 0; y < frame.height; y++) {
        var i = y * p.bytesPerRow;
        for (var x = 0; x < frame.width; x++, i += 4) {
          out[y * frame.width + x] = (p.bytes[i] + 2 * p.bytes[i + 1] + p.bytes[i + 2]) >> 2;
        }
      }
      return GrayImage(frame.width, frame.height, out);
    default:
      return null;
  }
}

/// Finds the corner markers in a live frame, off the UI thread.
Future<List<Pt>?> detectInFrame(GrayImage frame) =>
    Isolate.run(() => detectMarkers(frame));

/// Converts the straightened sheet to a Flutter image for display.
Future<ui.Image> grayToUiImage(GrayImage g) async {
  final rgba = Uint8List(g.width * g.height * 4);
  for (var i = 0, j = 0; i < g.width * g.height; i++, j += 4) {
    final v = g.data[i];
    rgba[j] = v;
    rgba[j + 1] = v;
    rgba[j + 2] = v;
    rgba[j + 3] = 255;
  }
  final buffer = await ui.ImmutableBuffer.fromUint8List(rgba);
  final desc = ui.ImageDescriptor.raw(buffer,
      width: g.width, height: g.height, pixelFormat: ui.PixelFormat.rgba8888);
  final codec = await desc.instantiateCodec();
  final frame = await codec.getNextFrame();
  return frame.image;
}
