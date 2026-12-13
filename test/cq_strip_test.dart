// CQ bubble strip (the website's strip for CQ answer scripts).
//
// Bulk run on photos from tool/synth/gen_cq_strip_photos.py:
//   CQ_PHOTOS=/path/to/dir flutter test test/cq_strip_test.dart
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:omr_scanner/core/cq/cq_photo.dart';
import 'package:omr_scanner/core/cq/cq_strip_layout.dart';
import 'package:omr_scanner/core/cq/cq_values.dart';
import 'package:omr_scanner/core/paper/digit_reader.dart';
import 'package:omr_scanner/core/sticker/sticker_values.dart';
import 'package:omr_scanner/models/site_cq_exam.dart';
import 'package:omr_scanner/core/cq/cq_strip_scanner.dart';
import 'package:omr_scanner/core/scan/bubble_reader.dart' show GroupStatus;
import 'package:omr_scanner/core/scan/gray_image.dart';

CqStripLayout loadLayout() => CqStripLayout.fromJson(
    (jsonDecode(File('test/fixtures/cq_strip_layout_6.json').readAsStringSync()) as Map<String, dynamic>)['scan']
        as Map<String, dynamic>);

GrayImage loadPhoto(String path) => GrayImage.fromImage(img.decodeJpg(File(path).readAsBytesSync())!);

void main() {
  test('layout from the website parses', () {
    final l = loadLayout();
    expect(l.roll.length, 6);
    expect(l.marks.length, 3);
    expect(l.markers.first.x, 6);
    expect(l.strip.x0, 35);
  });

  group('photos', () {
    final layout = loadLayout();
    final digits = DigitModel.fromBytes(File('assets/models/digits_cnn.bin').readAsBytesSync());

    test('strip printed with the roll filled in solid', () {
      final r = scanCqPhotoGray(loadPhoto('test/fixtures/cq_a.jpg'), layout, digits).strip!;
      expect(r.code.examCode, 4242);
      expect(r.code.setIndex, 0);
      final res = checkCq([for (final q in r.roll) cqCell(q)], [for (final q in r.marks) cqCell(q)], HalfCell(r.half));
      expect(res.ok, isTrue, reason: res.problems.join());
      expect(res.roll, '283202');
      expect(res.marks, 96);
    });

    test('a tick in a second bubble is shown to the teacher, not read', () {
      final r = scanCqPhotoGray(loadPhoto('test/fixtures/cq_b.jpg'), layout, digits).strip!;
      final roll = [for (final q in r.roll) cqCell(q)];
      final marks = [for (final q in r.marks) cqCell(q)];
      expect(roll.map((c) => c.digit).join(), '510945');
      expect(marks[2].unsure, isTrue);
      expect(r.half, isTrue);
      final res = checkCq(roll, marks, HalfCell(r.half));
      expect(res.ok, isFalse);
      // the teacher sets the units row: 16.5
      marks[2] = marks[2].setByTeacher(6);
      final fixed = checkCq(roll, marks, HalfCell(r.half));
      expect(fixed.ok, isTrue);
      expect(fixed.marks, 16.5);
    });

    test('a handwritten sticker is found in the same scan', () {
      final p = scanCqPhotoGray(loadPhoto('test/fixtures/sticker_a.jpg'), layout, digits);
      expect(p.strip, isNull);
      expect(p.sticker, isNotNull);
    });
  });

  group('values', () {
    StickerCell d(int? v) => StickerCell(digit: v);
    final roll = [d(1), d(2), d(3), d(4), d(5), d(6)];

    test('marks from places, empty places count 0, half adds 0.5', () {
      final r = checkCq(roll, [d(null), d(2), d(7)], const HalfCell(true));
      expect(r.ok, isTrue);
      expect(r.roll, '123456');
      expect(r.marks, 27.5);
      expect(checkCq(roll, [d(null), d(null), d(null)], const HalfCell(true)).marks, 0.5);
    });

    test('nothing filled for marks is a problem, not 0', () {
      final r = checkCq(roll, [d(null), d(null), d(null)], const HalfCell(false));
      expect(r.ok, isFalse);
      expect(r.marks, isNull);
    });

    test('marks over CQ full marks are held back', () {
      final r = checkCq(roll, [d(null), d(4), d(1)], const HalfCell(false), fullMarks: 40);
      expect(r.ok, isFalse);
      expect(r.problems.single, contains('40'));
    });

    test('an empty roll row and an unsure half bubble need a look', () {
      final r = checkCq([...roll.take(5), d(null)], [d(null), d(2), d(7)], const HalfCell(null));
      expect(r.ok, isFalse);
      expect(r.roll, isNull);
      expect(r.problems.length, 2);
    });

    test('a roll already scanned is pointed out unless sent again', () {
      expect(checkCq(roll, [d(null), d(2), d(7)], const HalfCell(false), takenRolls: {'123456'}).ok, isFalse);
      expect(checkCq(roll, [d(null), d(2), d(7)], const HalfCell(false), takenRolls: {'123456'}, allowDuplicate: true).ok,
          isTrue);
    });

    test('a sticker roll longer than the exam\'s is held back', () {
      final r = checkSticker([d(1), d(2), d(3), d(4), d(5), d(6)], [d(null), d(3), d(5)], maxRollDigits: 4);
      expect(r.ok, isFalse);
      final ok = checkSticker([d(0), d(0), d(1), d(2), d(3), d(4)], [d(null), d(3), d(5)], maxRollDigits: 4);
      expect(ok.ok, isTrue);
      expect(ok.roll, '1234');
    });
  });

  group('website', () {
    final layoutJson = (jsonDecode(File('test/fixtures/cq_strip_layout_6.json').readAsStringSync())
        as Map<String, dynamic>)['scan'] as Map<String, dynamic>;
    final api = {
      'id': 'e1',
      'stripCode': 4242,
      'name': 'Physics CT',
      'batch': {'id': 'b', 'name': 'HSC 27', 'code': 'H27'},
      'subject': 'পদার্থ',
      'examDate': '2026-12-20',
      'totalMarks': 50,
      'cqFullMarks': 40,
      'rollDigits': 6,
      'scanningOpen': true,
      'layoutVersion': 1,
      'layout': layoutJson,
      'updatedAt': '2026-12-13T10:00:00Z',
    };

    test('CQ exam from the API, kept and loaded again', () {
      final e = SiteCqExam.fromJson(api);
      expect(e.stripCode, 4242);
      expect(e.cqFullMarks, 40);
      expect(e.batchName, 'HSC 27');
      final again = SiteCqExam.fromJson(jsonDecode(jsonEncode(e.toJson())) as Map<String, dynamic>);
      expect(again.layout.roll.length, 6);
      expect(again.readable, isTrue);
    });

    test('CQ scan as the API takes it; a plain sticker sends no strip code', () {
      final s = SiteCqScan(
          clientScanId: 'abcdef0123456789abcdef01',
          examId: 'e1',
          stripCode: null,
          roll: '1234',
          marks: 27.5,
          reviewedCount: 1,
          scannedAt: DateTime.utc(2026, 12, 13, 10),
          source: CqSource.sticker);
      final a = s.toApi();
      expect(a.containsKey('stripCode'), isFalse);
      expect(a['marks'], 27.5);
      expect(a['scannedAt'], '2026-12-13T10:00:00.000Z');
      s.applyOutcome({'ok': true, 'status': 'HELD', 'reason': 'OVER_CQ_FULL'});
      expect(s.statusText, contains('পূর্ণমানের বেশি'));
      expect(s.needsAttention, isTrue);
      final back = SiteCqScan.fromJson(jsonDecode(jsonEncode(s.toJson())) as Map<String, dynamic>);
      expect(back.stripCode, isNull);
      expect(back.source, CqSource.sticker);
      expect(back.status, 'HELD');
    });
  });

  final dir = Platform.environment['CQ_PHOTOS'];
  test('bulk photos', () {
    final layout = loadLayout();
    final files = Directory(dir!).listSync().whereType<File>().where((f) => f.path.endsWith('.jpg')).toList()
      ..sort((a, b) => a.path.compareTo(b.path));
    var notFound = 0, rowsRight = 0, rowsFlagged = 0, rowsWrongSure = 0, rows = 0;
    var troubleFlagged = 0, troubleRight = 0, troubleWrong = 0, troubles = 0;
    var halfRight = 0, halfFlagged = 0, halfWrong = 0;
    final wrong = <String>[];
    final sw = Stopwatch()..start();
    for (final f in files) {
      final truth = jsonDecode(File(f.path.replaceAll('.jpg', '.json')).readAsStringSync()) as Map<String, dynamic>;
      final photo = loadPhoto(f.path);
      final found = findCqStrip(photo, layout);
      if (found == null || found.$1.examCode != 4242 || found.$1.setIndex != 0) {
        notFound++;
        wrong.add("${f.path.split("/").last} not found");
        continue;
      }
      final r = readCqStrip(photo, found.$1, found.$2, layout);
      final t = truth['trouble'] as Map<String, dynamic>?;
      void check(String group, int i, int? want, dynamic q) {
        final isTrouble = t != null && t['group'] == group && t['row'] == i;
        final st = q.status as GroupStatus;
        final got = st == GroupStatus.ok ? (q.marked as List<int>).single : null;
        final sureBlank = st == GroupStatus.blank;
        final right = (want == null && sureBlank) || (want != null && got == want);
        final flagged = st == GroupStatus.multiple || st == GroupStatus.uncertain || (want != null && sureBlank && group == 'roll');
        if (isTrouble) {
          troubles++;
          if (right) {
            troubleRight++;
          } else if (flagged) {
            troubleFlagged++;
          } else {
            troubleWrong++;
            wrong.add('${f.path.split('/').last} $group$i trouble ${t['kind']} want $want got $got/$st ${q.score.map((s) => (s as double).toStringAsFixed(2)).toList()}');
          }
          return;
        }
        rows++;
        if (right) {
          rowsRight++;
        } else if (flagged || (want != null && sureBlank)) {
          rowsFlagged++;
          wrong.add('${f.path.split('/').last} $group$i flagged want $want got $st ${q.score.map((s) => (s as double).toStringAsFixed(2)).toList()}');
        } else {
          rowsWrongSure++;
          wrong.add('${f.path.split('/').last} $group$i WRONG want $want got $got/$st ${q.score.map((s) => (s as double).toStringAsFixed(2)).toList()}');
        }
      }

      final roll = (truth['roll'] as List).cast<int?>();
      final marks = (truth['marks'] as List).cast<int?>();
      for (var i = 0; i < roll.length; i++) {
        check('roll', i, roll[i], r.roll[i]);
      }
      for (var i = 0; i < 3; i++) {
        check('marks', i, marks[i], r.marks[i]);
      }
      final h = r.half;
      if (h == null) {
        halfFlagged++;
      } else if (h == truth['half']) {
        halfRight++;
      } else {
        halfWrong++;
        wrong.add('${f.path.split('/').last} half want ${truth['half']} score ${r.halfScore.toStringAsFixed(2)}');
      }
    }
    // ignore: avoid_print
    print(const JsonEncoder.withIndent(' ').convert({
      'photos': files.length,
      'notFound': notFound,
      'msPerPhoto': sw.elapsedMilliseconds ~/ files.length,
      'rows': rows,
      'rowsRight': rowsRight,
      'rowsFlagged': rowsFlagged,
      'rowsWrongSure': rowsWrongSure,
      'troubles': troubles,
      'troubleRight': troubleRight,
      'troubleFlagged': troubleFlagged,
      'troubleWrongSure': troubleWrong,
      'halfRight': halfRight,
      'halfFlagged': halfFlagged,
      'halfWrong': halfWrong,
      'details': wrong.take(40).toList(),
    }));
  }, skip: dir == null ? 'set CQ_PHOTOS to run' : false, timeout: const Timeout(Duration(minutes: 20)));
}
