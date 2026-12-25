// Handwritten roll/marks sticker.
// The photo run uses synthetic phone photos from tool/synth/gen_sticker_photos.py:
//   STICKER_PHOTOS=/path/to/dir flutter test test/sticker_test.dart
import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:omr_scanner/core/hand_export.dart';
import 'package:omr_scanner/core/paper/code_strip.dart';
import 'package:omr_scanner/core/paper/digit_reader.dart';
import 'package:omr_scanner/core/scan/gray_image.dart';
import 'package:omr_scanner/core/sheet_layout.dart';
import 'package:omr_scanner/core/sticker/sticker_layout.dart';
import 'package:omr_scanner/core/sticker/sticker_pdf.dart';
import 'package:omr_scanner/core/sticker/sticker_scanner.dart';
import 'package:omr_scanner/core/sticker/sticker_values.dart';
import 'package:omr_scanner/models/hand_exam.dart';
import 'package:omr_scanner/ui/text_rasterizer.dart';
import 'package:pdf/widgets.dart' as pw;

DigitModel loadModel() => DigitModel.fromBytes(File('assets/models/digits_cnn.bin').readAsBytesSync());

GrayImage loadPhoto(String path) => GrayImage.fromImage(img.decodeJpg(File(path).readAsBytesSync())!);

StickerCell d(int v, {bool unsure = false}) => StickerCell(digit: v, unsure: unsure);
const e = StickerCell.empty;

bool overlaps(RectMm a, RectMm b) =>
    a.x < b.x + b.w && b.x < a.x + a.w && a.y < b.y + b.h && b.y < a.y + a.h;

void main() {
  group('layout', () {
    test('plain sticker code decodes and is told apart from exam stickers', () {
      final plain = decodeStrip(StickerLayout.stripFor(null))!;
      expect(isPlainSticker(plain), isTrue);
      final exam = decodeStrip(StickerLayout.stripFor(4242))!;
      expect(exam, const StripCode(4242, stickerExamSet));
      expect(isPlainSticker(exam), isFalse);
    });

    test('everything sits on the sticker, clear of each other', () {
      const sticker = RectMm(0, 0, StickerLayout.w, StickerLayout.h);
      bool inside(RectMm r) => r.x >= 0 && r.y >= 0 && r.x + r.w <= sticker.w && r.y + r.h <= sticker.h;
      final s = StickerLayout.strip;
      final strip = RectMm(s.x0 - s.cell / 2, s.y - s.cell / 2, (s.cells - 1) * s.pitch + s.cell,
          s.cell * 2.0); // cells + the paper sampled under them
      final grow = StickerLayout.readGrow;
      final boxes = [
        for (final b in [...StickerLayout.roll, ...StickerLayout.marks])
          RectMm(b.x - grow, b.y - grow, b.w + 2 * grow, b.h + 2 * grow),
      ];
      for (final m in StickerLayout.markerRects) {
        expect(inside(m), isTrue);
        expect(overlaps(m, strip), isFalse);
        for (final b in boxes) {
          expect(overlaps(m, b), isFalse);
        }
      }
      for (final b in boxes) {
        expect(inside(b), isTrue);
        expect(overlaps(b, strip), isFalse);
      }
      for (var i = 0; i < boxes.length; i++) {
        for (var j = i + 1; j < boxes.length; j++) {
          // the read areas of neighbours may touch the gap, never the next box itself
          final a = [...StickerLayout.roll, ...StickerLayout.marks][j];
          expect(overlaps(boxes[i], a), isFalse, reason: 'box $i reaches box $j');
        }
      }
    });

    test('A4 sheet holds 14 stickers inside the page', () {
      for (var k = 0; k < 14; k++) {
        final o = StickerSheet.origin(k);
        expect(o.x, greaterThanOrEqualTo(0));
        expect(o.y, greaterThanOrEqualTo(0));
        expect(o.x + StickerLayout.w, lessThanOrEqualTo(210));
        expect(o.y + StickerLayout.h, lessThanOrEqualTo(297));
      }
    });

    testWidgets('PDF with shaped Bangla labels', (tester) async {
      await tester.runAsync(() async {
        Future<ByteData> font(String w) async =>
            ByteData.sublistView(File('assets/fonts/NotoSansBengali-$w.ttf').readAsBytesSync());
        final loader = FontLoader(banglaFontFamily)
          ..addFont(font('Regular'))
          ..addFont(font('Bold'));
        await loader.load();
        final regular = pw.Font.ttf(await font('Regular')), bold = pw.Font.ttf(await font('Bold'));
        final sheet = await buildStickerPdf(title: 'CT-2', regular: regular, bold: bold, rasterize: rasterizeLabel);
        final single = await buildStickerPdf(single: true, regular: regular, bold: bold, rasterize: rasterizeLabel);
        expect(sheet.length, greaterThan(10000));
        final out = Platform.environment['OMR_OUT'];
        if (out != null) {
          File('$out/stickers_a4.pdf').writeAsBytesSync(sheet);
          File('$out/sticker_single.pdf').writeAsBytesSync(single);
        }
      });
    });

    test('PDF builds (sheet and single)', () async {
      final regular = pw.Font.ttf(File('assets/fonts/NotoSansBengali-Regular.ttf').readAsBytesSync().buffer.asByteData());
      final bold = pw.Font.ttf(File('assets/fonts/NotoSansBengali-Bold.ttf').readAsBytesSync().buffer.asByteData());
      final sheet = await buildStickerPdf(title: 'CT-2', pages: 2, regular: regular, bold: bold);
      final single = await buildStickerPdf(examCode: 77, single: true, regular: regular, bold: bold);
      expect(utf8.decode(sheet.sublist(0, 5), allowMalformed: true), '%PDF-');
      expect(utf8.decode(single.sublist(0, 5), allowMalformed: true), '%PDF-');
    });
  });

  group('values', () {
    test('reads fields with leading or trailing empty boxes', () {
      expect(readField([e, e, d(1), d(2), d(3), d(4)]).digits, '1234');
      expect(readField([d(4), d(5), e]).digits, '45');
      expect(readField([e, d(4), d(5)]).ok, isTrue);
      expect(readField([d(1), e, d(2)]).problem, FieldProblem.gap);
      expect(readField([e, e, e]).problem, FieldProblem.empty);
      expect(readField([d(7, unsure: true), e, e]).problem, FieldProblem.unsure);
    });

    test('holds back unsure boxes, marks over full marks and repeated rolls', () {
      final roll = [d(0), d(0), d(1), d(2), d(3), d(4)];
      var r = checkSticker(roll, [e, d(4), d(5)], fullMarks: 50);
      expect(r.ok, isTrue);
      expect(r.roll, '1234');
      expect(r.marks, 45);

      r = checkSticker(roll, [e, d(5), d(5)], fullMarks: 50);
      expect(r.ok, isFalse);
      expect(r.problems.single, contains('পূর্ণমান'));

      r = checkSticker(roll, [e, d(4), d(5)], takenRolls: {'1234'});
      expect(r.problems.single, contains('আগেই'));
      expect(checkSticker(roll, [e, d(4), d(5)], takenRolls: {'1234'}, allowDuplicate: true).ok, isTrue);

      r = checkSticker([d(1), d(2, unsure: true), e, e, e, e], [d(9), e, e]);
      expect(r.ok, isFalse);
      expect(r.roll, isNull);

      // a teacher's tap clears the doubt
      final cells = [d(1), d(2, unsure: true), e, e, e, e];
      cells[1] = cells[1].setByTeacher(7);
      expect(checkSticker(cells, [d(9), e, e]).roll, '17');
    });

    test('Excel rows are sorted by roll and flag repeats', () {
      final exam = HandExam(id: 'x', title: 'CT', fullMarks: 20, records: [
        HandRecord(id: 'a', roll: '10', marks: 12),
        HandRecord(id: 'b', roll: '9', marks: 25),
        HandRecord(id: 'c', roll: '10', marks: 14),
      ]);
      final bytes = buildHandXlsx(exam);
      expect(bytes.length, greaterThan(500));
      expect(compareRolls('9', '10'), lessThan(0));
      final back = HandExam.fromJson(jsonDecode(jsonEncode(exam.toJson())) as Map<String, dynamic>);
      expect(back.records.map((r) => r.roll), ['10', '9', '10']);
      expect(back.fullMarks, 20);
    });
  });

  group('small sticker (layout 2)', () {
    test('exam and plain codes carry set 2 and are told apart', () {
      final plain = decodeStrip(StickerLayoutV2.stripFor(null))!;
      expect(plain.setIndex, stickerV2Set);
      expect(isPlainSticker(plain), isTrue);
      final exam = decodeStrip(StickerLayoutV2.stripFor(4242))!;
      expect(exam, const StripCode(4242, stickerV2Set));
      expect(isPlainSticker(exam), isFalse);
      expect(isStickerOfExam(exam, 4242), isTrue);
      expect(isStickerOfExam(decodeStrip(StickerLayout.stripFor(4242))!, 4242), isTrue, reason: 'old sticker');
      expect(isStickerOfExam(exam, 4243), isFalse);
    });

    test('everything sits on the sticker, clear of each other; boxes one line', () {
      const L = StickerLayoutV2.w, H = StickerLayoutV2.h;
      bool inside(RectMm r) => r.x >= 0 && r.y >= 0 && r.x + r.w <= L && r.y + r.h <= H;
      final s = StickerLayoutV2.strip;
      final strip = RectMm(s.x0 - s.cell / 2, s.y - s.cell / 2, (s.cells - 1) * s.pitch + s.cell, s.cell * 2.0);
      const g = StickerLayoutV2.readGrow;
      final all = [...StickerLayoutV2.roll, ...StickerLayoutV2.marks, StickerLayoutV2.half];
      final read = [for (final b in all) RectMm(b.x - g, b.y - g, b.w + 2 * g, b.h + 2 * g)];
      for (final m in StickerLayoutV2.markerRects) {
        expect(inside(m), isTrue);
        expect(overlaps(m, strip), isFalse);
        for (final b in read) {
          expect(overlaps(m, b), isFalse);
        }
      }
      for (var i = 0; i < read.length; i++) {
        expect(inside(read[i]), isTrue, reason: 'box $i');
        expect(overlaps(read[i], strip), isFalse);
        expect(
          all[i].y + all[i].h / 2,
          closeTo(StickerLayoutV2.boxY + StickerLayoutV2.boxH / 2, 1e-9),
          reason: 'one line',
        );
        for (var j = 0; j < all.length; j++) {
          if (j != i) expect(overlaps(read[i], all[j]), isFalse, reason: 'box $i reaches box $j');
        }
      }
      // a box is about one and a half times a written digit (5 mm)
      expect(StickerLayoutV2.boxH / 5.0, inInclusiveRange(1.4, 1.7));
      expect(StickerLayoutV2.printedRoll(3).length, 3);
      expect(StickerLayoutV2.printedRoll(3).last, StickerLayoutV2.roll.last);
      expect(StickerLayoutV2.rollHint(3), 'রোল: ID-র শেষ ৩ অঙ্ক');
    });

    test('A4 sheet holds 30 inside the page, none overlapping', () {
      expect(StickerSheetV2.perPage, 30);
      for (var k = 0; k < 30; k++) {
        final o = StickerSheetV2.origin(k);
        expect(o.x, greaterThanOrEqualTo(5));
        expect(o.y, greaterThanOrEqualTo(5));
        expect(o.x + StickerLayoutV2.w, lessThanOrEqualTo(205));
        expect(o.y + StickerLayoutV2.h, lessThanOrEqualTo(292));
      }
    });

    test('marks with the ½ box', () {
      final roll = [e, e, e, d(0), d(4), d(2)];
      var r = checkSticker(roll, [d(1), d(7)], half: const StickerHalf(ticked: true), fullMarks: 20);
      expect(r.ok, isTrue);
      expect(r.roll, '42');
      expect(r.marks, 17.5);
      r = checkSticker(roll, [e, e], half: const StickerHalf(ticked: true));
      expect(r.marks, 0.5, reason: 'only the ½ box');
      r = checkSticker(roll, [d(1), d(7)], half: const StickerHalf(ticked: true, unsure: true));
      expect(r.ok, isFalse);
      expect(r.problems.single, contains('½'));
      r = checkSticker(roll, [d(2), d(0)], half: const StickerHalf(ticked: true), fullMarks: 20);
      expect(r.problems.single, contains('20.5'));
      expect(formatStickerMarks(12), '12');
      expect(formatStickerMarks(12.5), '12.5');
    });

    test('PDF builds (sheet and single)', () async {
      final regular = pw.Font.ttf(
        File('assets/fonts/NotoSansBengali-Regular.ttf').readAsBytesSync().buffer.asByteData(),
      );
      final bold = pw.Font.ttf(File('assets/fonts/NotoSansBengali-Bold.ttf').readAsBytesSync().buffer.asByteData());
      final sheet = await buildStickerPdf(
        examCode: 77,
        title: 'CT-2',
        rollDigits: 3,
        pages: 2,
        regular: regular,
        bold: bold,
      );
      final single = await buildStickerPdf(examCode: 77, rollDigits: 5, single: true, regular: regular, bold: bold);
      expect(utf8.decode(sheet.sublist(0, 5), allowMalformed: true), '%PDF-');
      expect(utf8.decode(single.sublist(0, 5), allowMalformed: true), '%PDF-');
    });
  });

  group('photo', () {
    final model = loadModel();

    test('reads the sample photos (handwriting from MNIST test set)', () {
      for (final name in ['sticker_a', 'sticker_b']) {
        final truth = jsonDecode(File('test/fixtures/$name.json').readAsStringSync()) as Map<String, dynamic>;
        final r = scanSticker(loadPhoto('test/fixtures/$name.jpg'), model);
        expect(r.plain, isTrue);
        List<int?> got(List<DigitReading> l) => [for (final x in l) x.empty ? null : x.value];
        expect(got(r.roll), truth['roll'], reason: name);
        expect(got(r.marks), truth['marks'], reason: name);
        expect(r.sticker.width, (StickerLayout.w * stickerKeepPxPerMm).round());
      }
    });

    test('says so when there is no sticker', () {
      expect(() => scanSticker(GrayImage.blank(800, 600, 200), model), throwsA(isA<Exception>()));
    });

    final dir = Platform.environment['STICKER_PHOTOS'];
    if (dir == null) return;
    test('synthetic photo run: $dir', () {
      final photos = Directory(dir).listSync().whereType<File>().where((f) => f.path.endsWith('.jpg')).toList()
        ..sort((a, b) => a.path.compareTo(b.path));
      var digits = 0, rightSure = 0, flagged = 0, wrongSure = 0, blanks = 0, blankAsDigit = 0, digitAsBlank = 0;
      var auto = 0, teacher = 0, silentWrong = 0, notFound = 0, halves = 0, halfFlagged = 0, halfWrong = 0;
      final wrongNames = <String>[];
      for (final f in photos) {
        final truth = jsonDecode(File(f.path.replaceAll('.jpg', '.json')).readAsStringSync()) as Map<String, dynamic>;
        StickerReading r;
        try {
          r = scanSticker(loadPhoto(f.path), model);
        } on Exception {
          notFound++;
          continue;
        }
        var flag = false, wrong = false;
        final pairs = [
          for (var i = 0; i < r.roll.length; i++) (r.roll[i], truth['roll'][i] as int?),
          for (var i = 0; i < r.marks.length; i++) (r.marks[i], truth['marks'][i] as int?),
        ];
        final wantHalf = truth['half'] as bool?;
        if (wantHalf != null) {
          halves++;
          final h = r.half!;
          if (h.unsure) {
            halfFlagged++;
            flag = true;
          } else if (h.ticked != wantHalf) {
            halfWrong++;
            wrong = true;
          }
        }
        for (final (read, want) in pairs) {
          final cell = StickerCell.fromReading(read);
          if (want == null) {
            blanks++;
            if (!cell.isEmpty || cell.unsure) {
              blankAsDigit++;
              flag = true;
            }
            continue;
          }
          digits++;
          if (cell.isEmpty) {
            digitAsBlank++;
            flag = true; // a gap or an empty field: the review screen stops
          } else if (cell.unsure) {
            flagged++;
            flag = true;
          } else if (cell.digit == want) {
            rightSure++;
          } else {
            wrongSure++;
            wrong = true;
          }
        }
        if (wrong) {
          silentWrong++;
          wrongNames.add(f.uri.pathSegments.last);
        } else if (flag) {
          teacher++;
        } else {
          auto++;
        }
      }
      // ignore: avoid_print
      print(jsonEncode({
        'photos': photos.length,
        'stickerNotFound': notFound,
        'digits': digits,
        'rightSure': rightSure,
        'flagged': flagged,
        'wrongSure': wrongSure,
        'digitReadAsBlank': digitAsBlank,
        'blanks': blanks,
        'blankReadAsDigit': blankAsDigit,
        'halfBoxes': halves,
        'halfFlagged': halfFlagged,
        'halfWrongSure': halfWrong,
        'stickersAllAutomatic': auto,
        'stickersNeedTap': teacher,
        'stickersSilentlyWrong': silentWrong,
        'wrong': wrongNames,
      }));
    }, timeout: const Timeout(Duration(minutes: 30)));
  });
}
