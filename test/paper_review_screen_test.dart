// Renders the question-paper review screen for synthetic photos.
//   PAPER_PHOTOS=/tmp/pp/p1 flutter test test/paper_review_screen_test.dart
// PAPER_SHOT=dir also writes screenshots (run with --update-goldens).
import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:material_ui/material_ui.dart';
import 'package:omr_scanner/core/paper/digit_reader.dart';
import 'package:omr_scanner/core/paper/paper_scanner.dart';
import 'package:omr_scanner/core/scan/gray_image.dart';
import 'package:omr_scanner/models/online_exam.dart';
import 'package:omr_scanner/services/online_state.dart';
import 'package:omr_scanner/ui/screens/paper_review_screen.dart';
import 'package:omr_scanner/ui/text_rasterizer.dart';

void main() {
  final dir = Platform.environment['PAPER_PHOTOS'];

  Future<(OnlineExam, PaperReading)> load(WidgetTester tester, String photo) async {
    late OnlineExam exam;
    late PaperReading reading;
    await tester.runAsync(() async {
      final loader = FontLoader(banglaFontFamily)
        ..addFont(_font('Regular'))
        ..addFont(_font('Bold'));
      await loader.load();
      final truth = jsonDecode(File('$dir/$photo.json').readAsStringSync()) as Map<String, dynamic>;
      final sets = (jsonDecode(File('$dir/sets.json').readAsStringSync()) as List).cast<Map<String, dynamic>>();
      exam = OnlineExam.fromRow({
        'id': 'aaaaaaaa-0000-4000-8000-000000000101',
        'code': truth['examCode'],
        'title': 'পরীক্ষা',
        'question_count': (sets.first['answer_key'] as List).length,
        'set_count': sets.length,
        'status': 'ready',
        'qs_exam_sets': sets,
      });
      final model = DigitModel.fromBytes(File('assets/models/digits_cnn.bin').readAsBytesSync());
      final gray = GrayImage.fromImage(img.decodeJpg(File('$dir/$photo.jpg').readAsBytesSync())!);
      reading = scanPaper(gray, (c) => exam.set(c.setIndex)?.layout, exam.sets.first.layout, digits: model);
    });
    return (exam, reading);
  }

  Future<void> show(WidgetTester tester, OnlineExam exam, PaperReading reading, String shotName) async {
    tester.view.physicalSize = const Size(1080, 2340);
    tester.view.devicePixelRatio = 2.75;
    await tester.pumpWidget(MaterialApp(
      theme: ThemeData(colorSchemeSeed: const Color(0xFFD6336C), fontFamily: banglaFontFamily),
      home: PaperReviewScreen(exam: exam, reading: reading),
    ));
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 500)));
    await tester.pumpAndSettle();
    final shot = Platform.environment['PAPER_SHOT'];
    if (shot != null) {
      await expectLater(find.byType(PaperReviewScreen), matchesGoldenFile('$shot/$shotName.png'));
    }
  }

  testWidgets('a clearly written roll is filled in and the paper saves', (tester) async {
    if (dir == null) return;
    final (exam, reading) = await load(tester, 'clean');
    expect(reading.roll, isNotNull);
    await show(tester, exam, reading, 'review_clean');
    expect(find.text('রোল ভালোমতো পড়া যায়নি'), findsNothing);
    expect(find.textContaining('নম্বর:'), findsOneWidget);
    await tester.tap(find.text('সেভ করে পরের খাতা'));
    await tester.pumpAndSettle();
    final saved = OnlineState.instance.results.single;
    expect(saved.roll, reading.roll);
    expect(saved.setIndex, reading.code.setIndex);
    expect(saved.answers, hasLength(exam.questionCount));
    expect(saved.answers.every((a) => a == answerBlank || a == answerInvalid || (a >= 0 && a < 4)), isTrue);
    OnlineState.instance.results.clear();
  });

  testWidgets('an unclear roll asks the teacher to type it', (tester) async {
    if (dir == null) return;
    final (exam, clean) = await load(tester, 'clean');
    // the same paper, as if the middle digit had been scribbled
    final reading = PaperReading(clean.code, clean.layout, clean.questions, [
      clean.rollDigits[0],
      const DigitReading(guess: 9, confidence: 0.41, empty: false),
      clean.rollDigits[2],
    ], clean.rollImage, clean.warped, clean.pxPerMm);
    expect(reading.roll, isNull);
    await show(tester, exam, reading, 'review_unclear_roll');
    expect(find.text('রোল ভালোমতো পড়া যায়নি'), findsOneWidget);
    // the best guess is filled in for the teacher to check
    expect(find.text(reading.rollGuess), findsOneWidget);
    await tester.enterText(find.byType(TextField), '');
    await tester.tap(find.text('সেভ করে পরের খাতা'));
    await tester.pump();
    expect(OnlineState.instance.results, isEmpty, reason: 'cannot save without a roll');
    await tester.enterText(find.byType(TextField), '0905');
    await tester.tap(find.text('সেভ করে পরের খাতা'));
    await tester.pumpAndSettle();
    expect(OnlineState.instance.results.single.roll, '905');
    expect(OnlineState.instance.results.single.reviewed, greaterThanOrEqualTo(1));
    OnlineState.instance.results.clear();
  });
}

Future<ByteData> _font(String w) async =>
    ByteData.sublistView(await File('assets/fonts/NotoSansBengali-$w.ttf').readAsBytes());
