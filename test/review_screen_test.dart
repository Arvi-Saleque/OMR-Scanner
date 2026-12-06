// Renders the review screen for a synthetic photo.
//   OMR_PHOTOS=/tmp/photos flutter test test/review_screen_test.dart --update-goldens
// writes a screenshot to OMR_SHOT (if set).
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:material_ui/material_ui.dart';
import 'package:omr_scanner/core/grading.dart';
import 'package:omr_scanner/core/scan/omr_scanner.dart';
import 'package:omr_scanner/core/sheet_config.dart';
import 'package:omr_scanner/core/sheet_layout.dart';
import 'package:omr_scanner/services/app_state.dart';
import 'package:omr_scanner/ui/screens/review_screen.dart';
import 'package:omr_scanner/ui/text_rasterizer.dart';

void main() {
  final dir = Platform.environment['OMR_PHOTOS'];
  testWidgets('review screen shows reading, flags and score', (tester) async {
    if (dir == null) return;
    const config = SheetConfig(examId: 'DEMO01', questionCount: 40, examTitle: 'টেস্ট');
    final exam = AppState.instance.createExam(config);

    late SheetReading reading;
    await tester.runAsync(() async {
      final loader = FontLoader(banglaFontFamily)
        ..addFont(_font('Regular'))
        ..addFont(_font('Bold'));
      await loader.load();
      final photo = img.decodeJpg(File('$dir/shadow.jpg').readAsBytesSync())!;
      reading = scanSheet(GrayImage.fromImage(photo), SheetLayout(config));
    });
    // Answer key = what the student wrote, so every clean answer is correct.
    for (var s = 0; s < 4; s++) {
      exam.keys[s] = AnswerKey.single([for (final a in reading.answers) a ?? 0]);
    }

    tester.view.physicalSize = const Size(1080, 2340);
    tester.view.devicePixelRatio = 2.75;
    await tester.pumpWidget(MaterialApp(
      theme: ThemeData(colorSchemeSeed: const Color(0xFFD6336C), fontFamily: banglaFontFamily),
      home: ReviewScreen(exam: exam, reading: reading),
    ));
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 500)));
    await tester.pumpAndSettle();

    expect(find.textContaining('নম্বর:'), findsOneWidget);
    expect(find.textContaining('প্রশ্ন দেখে দিন'), findsOneWidget);
    final shot = Platform.environment['OMR_SHOT'];
    if (shot != null) {
      await expectLater(find.byType(ReviewScreen), matchesGoldenFile(shot));
    }

    // Accept all likely answers in one tap: only multiple marks stay open.
    final pendingBefore = reading.needsReview.where((g) => g.group.kind == FieldKind.question).length;
    expect(pendingBefore, greaterThan(0));
    await tester.tap(find.text('সব সম্ভাব্য উত্তর মেনে নিন'));
    await tester.pump();
    final multiples = reading.needsReview
        .where((g) => g.group.kind == FieldKind.question && g.status == GroupStatus.multiple)
        .length;
    if (multiples < pendingBefore) {
      expect(find.textContaining('প্রশ্ন দেখে দিন'), findsOneWidget);
    }
    await tester.tap(find.text('সেভ করে পরের খাতা'));
    await tester.pumpAndSettle();
    expect(exam.results, hasLength(1));
    expect(exam.results.first.roll, reading.roll);
  });
}

Future<ByteData> _font(String w) async =>
    ByteData.sublistView(await File('assets/fonts/NotoSansBengali-$w.ttf').readAsBytes());
