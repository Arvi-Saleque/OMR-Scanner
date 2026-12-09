// Question-paper scanning (papers made by the Effy Tech website).
// The photo run uses synthetic phone photos from tool/synth/gen_paper_photos.py:
//   PAPER_PHOTOS=/path/to/dir flutter test test/paper_scanner_test.dart
// where the dir holds sets.json (the website's saved sets) and *.jpg + *.json.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:omr_scanner/core/paper/code_strip.dart';
import 'package:omr_scanner/core/paper/digit_reader.dart';
import 'package:omr_scanner/core/paper/paper_layout.dart';
import 'package:omr_scanner/core/paper/paper_scanner.dart';
import 'package:omr_scanner/core/scan/bubble_reader.dart' show GroupStatus;
import 'package:omr_scanner/core/scan/gray_image.dart';

DigitModel loadModel() => DigitModel.fromBytes(File('assets/models/digits_cnn.bin').readAsBytesSync());

void main() {
  test('code strip matches the website encoding', () {
    // stripBits(101, 1) on the website
    expect(stripBits(101, 1).join(), '10000000000000011001010110000101');
    for (final code in [101, 999, 0xfffff]) {
      for (var s = 0; s < 4; s++) {
        final bits = stripBits(code, s);
        expect(decodeStrip(bits), StripCode(code, s));
        for (var i = 0; i < 32; i++) {
          final bad = [...bits]..[i] ^= 1;
          expect(decodeStrip(bad), isNull, reason: 'flip $i');
        }
        expect(decodeStrip(bits.reversed.toList()), isNull);
      }
    }
  });

  test('normalises rolls', () {
    expect(normalizeRoll('007'), '7');
    expect(normalizeRoll('120'), '120');
    expect(normalizeRoll('000'), '0');
  });

  test('board rule and thresholds', () {
    const o = PaperReadOptions();
    expect(classifyPaperQuestion(0, [0.7, 0, 0.02, 0], o).value, 0);
    expect(classifyPaperQuestion(0, [0.7, 0.6, 0, 0], o).status, GroupStatus.multiple);
    expect(classifyPaperQuestion(0, [0.7, 0.25, 0, 0], o).status, GroupStatus.multiple);
    expect(classifyPaperQuestion(0, [0.25, 0, 0, 0], o).status, GroupStatus.uncertain);
    expect(classifyPaperQuestion(0, [0.7, 0.15, 0, 0], o).value, 0); // printed letter, not a pen mark
    expect(classifyPaperQuestion(0, [0.1, 0.08, 0, 0], o).status, GroupStatus.blank);
  });

  test('digit model reads MNIST-like digits', () {
    final m = loadModel();
    // a crude "1": a vertical bar in a box crop
    final box = GrayImage.blank(90, 106, 235);
    for (var y = 20; y < 88; y++) {
      for (var x = 42; x < 50; x++) {
        box.data[y * 90 + x] = 40;
      }
    }
    final r = readDigitBox(box, m);
    expect(r.empty, isFalse);
    expect(r.guess, 1);
    expect(readDigitBox(GrayImage.blank(90, 106, 235), m).empty, isTrue);
  });

  final dir = Platform.environment['PAPER_PHOTOS'];
  if (dir == null) return;
  final sets = (jsonDecode(File('$dir/sets.json').readAsStringSync()) as List).cast<Map<String, dynamic>>();
  final layouts = {
    for (final s in sets) s['set_index'] as int: PaperLayout.fromJson(s['layout'] as Map<String, dynamic>),
  };
  final model = loadModel();
  final photos = Directory(dir).listSync().whereType<File>().where((f) => f.path.endsWith('.jpg')).toList()
    ..sort((a, b) => a.path.compareTo(b.path));
  var rollOk = 0, rollAsked = 0, rollWrong = 0, wrongTotal = 0, flagsTotal = 0, qTotal = 0;
  for (final photo in photos) {
    final name = photo.uri.pathSegments.last;
    test('reads $name', () {
      final truth = jsonDecode(File(photo.path.replaceAll('.jpg', '.json')).readAsStringSync()) as Map<String, dynamic>;
      final gray = GrayImage.fromImage(img.decodeJpg(photo.readAsBytesSync())!);
      final sw = Stopwatch()..start();
      final r = scanPaper(gray, (c) => c.examCode == truth['examCode'] ? layouts[c.setIndex] : null, layouts.values.first,
          digits: model);
      final ms = sw.elapsedMilliseconds;
      expect(r.code, StripCode(truth['examCode'] as int, truth['setIndex'] as int));
      final debugOut = Platform.environment['PAPER_DEBUG_OUT'];
      if (debugOut != null) {
        File('$debugOut/roll_$name.png').writeAsBytesSync(img.encodePng(r.rollImage.toImage()));
        File('$debugOut/page_$name.png').writeAsBytesSync(img.encodePng(r.warped.toImage()));
      }
      final tq = (truth['questions'] as List).cast<Map<String, dynamic>>();
      final scoresOut = Platform.environment['PAPER_SCORES'];
      if (scoresOut != null) {
        final sb = StringBuffer();
        for (var i = 0; i < tq.length; i++) {
          for (var j = 0; j < 4; j++) {
            sb.writeln('$name ${i + 1} ${tq[i]['status']} ${tq[i]['value'] ?? -1} $j ${r.questions[i].score[j]}');
          }
        }
        for (final d in r.rollDigits) {
          sb.writeln('$name roll ${d.empty} ${d.guess} ${d.confidence}');
        }
        File(scoresOut).writeAsStringSync(sb.toString(), mode: FileMode.append);
      }
      var wrong = 0, flags = 0, missed = 0;
      final problems = <String>[];
      for (var i = 0; i < tq.length; i++) {
        final q = r.questions[i], want = tq[i]['status'];
        final d = 'q${i + 1} want=$want/${tq[i]['value']} got=${q.status.name}/${q.value} ${q.score.map((s) => s.toStringAsFixed(2)).join(',')}';
        if (want == 'ok') {
          if (q.status == GroupStatus.ok && q.value != tq[i]['value']) {
            wrong++;
            problems.add('WRONG $d');
          } else if (q.status != GroupStatus.ok) {
            flags++;
            problems.add('flag  $d');
          }
        } else if (want == 'blank') {
          if (q.status == GroupStatus.ok) {
            wrong++;
            problems.add('WRONG $d');
          } else if (q.status != GroupStatus.blank) {
            flags++;
            problems.add('flag  $d');
          }
        } else if (want == 'stray' || want == 'dot') {
          // may be flagged or read as the marked option, never as another option
          if (q.status == GroupStatus.ok && q.value != tq[i]['value']) {
            wrong++;
            problems.add('WRONG $d');
          }
        } else {
          // two filled bubbles must never be counted as an answer
          if (q.status == GroupStatus.ok) {
            wrong++;
            problems.add('WRONG $d');
          } else if (q.status == GroupStatus.blank) {
            missed++;
            problems.add('miss  $d');
          }
        }
      }
      final want = normalizeRoll((truth['rollDigits'] as List).join());
      final got = r.roll;
      if (got == null) {
        rollAsked++;
      } else if (got == want) {
        rollOk++;
      } else {
        rollWrong++;
      }
      wrongTotal += wrong;
      flagsTotal += flags;
      qTotal += tq.length;
      // ignore: avoid_print
      print('$name: ${ms}ms wrong=$wrong flags=$flags missed=$missed roll want=$want got=$got '
          '(${r.rollDigits.map((x) => x.empty ? '_' : '${x.guess}:${x.confidence.toStringAsFixed(2)}').join(' ')})');
      for (final p in problems) {
        // ignore: avoid_print
        print('  $p');
      }
      expect(wrong, 0, reason: 'a wrong answer must never be counted silently');
      expect(got == null || got == want, isTrue, reason: 'a wrong roll must never be accepted silently');
    });
  }
  tearDownAll(() {
    // ignore: avoid_print
    print('TOTAL questions=$qTotal wrong=$wrongTotal flags=$flagsTotal | roll ok=$rollOk asked=$rollAsked wrong=$rollWrong');
  });
}

