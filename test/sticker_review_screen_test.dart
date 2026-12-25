// Renders the sticker review screen for a photo of the small sticker.
//   STICKER_PHOTO=/tmp/photo.jpg STICKER_SHOT=/tmp/shot.png flutter test test/sticker_review_screen_test.dart --update-goldens
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:material_ui/material_ui.dart';
import 'package:omr_scanner/core/paper/digit_reader.dart';
import 'package:omr_scanner/core/scan/gray_image.dart';
import 'package:omr_scanner/core/sticker/sticker_scanner.dart';
import 'package:omr_scanner/ui/screens/sticker_review_screen.dart';
import 'package:omr_scanner/ui/text_rasterizer.dart';
import 'package:omr_scanner/ui/theme/app_theme.dart';

ByteData _file(String path) => ByteData.sublistView(File(path).readAsBytesSync());

void main() {
  final photo = Platform.environment['STICKER_PHOTO'];
  testWidgets('sticker review shows the roll, the marks and the ½ box', (tester) async {
    if (photo == null) return;
    late StickerReading reading;
    await tester.runAsync(() async {
      final loader = FontLoader(banglaFontFamily)
        ..addFont(Future.value(_file('assets/fonts/NotoSansBengali-Regular.ttf')))
        ..addFont(Future.value(_file('assets/fonts/NotoSansBengali-Bold.ttf')));
      await loader.load();
      final icons = Platform.environment['MATERIAL_ICONS'];
      if (icons != null) await (FontLoader('MaterialIcons')..addFont(Future.value(_file(icons)))).load();
      final roboto = Platform.environment['ROBOTO'];
      if (roboto != null) await (FontLoader('Roboto')..addFont(Future.value(_file(roboto)))).load();
      final model = DigitModel.fromBytes(File('assets/models/digits_cnn.bin').readAsBytesSync());
      reading = scanSticker(GrayImage.fromImage(img.decodeJpg(File(photo).readAsBytesSync())!), model);
    });
    tester.view.physicalSize = const Size(1000, 1920);
    tester.view.devicePixelRatio = 2.0;
    await tester.pumpWidget(MaterialApp(
      theme: AppTheme.light(),
      home: StickerReviewScreen(reading: reading, fullMarks: 20, maxRollDigits: 3, onSave: (r, e, x) async => ''),
    ));
    for (var i = 0; i < 3; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 800)));
      await tester.pump();
    }
    await tester.pumpAndSettle();
    expect(find.text('½', skipOffstage: false), findsWidgets);
    final shot = Platform.environment['STICKER_SHOT'];
    if (shot != null) await expectLater(find.byType(StickerReviewScreen), matchesGoldenFile(shot));
  });
}
