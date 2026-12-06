// Runs the scanner on synthetic phone photos made by tool/synth/gen_photos.py.
//   OMR_PHOTOS=/path/to/photos flutter test test/scanner_test.dart
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:omr_scanner/core/scan/omr_scanner.dart';
import 'package:omr_scanner/core/sheet_config.dart';
import 'package:omr_scanner/core/sheet_layout.dart';

void main() {
  final dir = Platform.environment['OMR_PHOTOS'];
  final n = int.parse(Platform.environment['OMR_QUESTIONS'] ?? '40');
  final layout = SheetLayout(SheetConfig(examId: 'DEMO01', questionCount: n));

  final photos = dir == null
      ? <File>[]
      : (Directory(dir).listSync().whereType<File>().where((f) => f.path.endsWith('.jpg')).toList()
        ..sort((a, b) => a.path.compareTo(b.path)));

  for (final photo in photos) {
    final name = photo.uri.pathSegments.last;
    test('reads $name', () {
      final truth = (jsonDecode(File(photo.path.replaceAll('.jpg', '.json')).readAsStringSync()) as List)
          .cast<Map<String, dynamic>>();
      final gray = GrayImage.fromImage(img.decodeJpg(photo.readAsBytesSync())!);
      final sw = Stopwatch()..start();
      final reading = scanSheet(gray, layout);
      final ms = sw.elapsedMilliseconds;
      final debugOut = Platform.environment['OMR_DEBUG_OUT'];
      if (debugOut != null) {
        File('$debugOut/read_$name.png').writeAsBytesSync(img.encodePng(_overlay(reading)));
      }

      var silentErrors = 0, missedFlags = 0, falseFlags = 0;
      var noise = 0.0; // highest fill of a bubble nobody marked
      for (var i = 0; i < truth.length; i++) {
        if (truth[i]['status'] != 'ok') continue;
        final r = reading.groups[i];
        for (var b = 0; b < r.fill.length; b++) {
          if (r.group.bubbles[b].value != truth[i]['value'] && r.fill[b] > noise) noise = r.fill[b];
        }
      }
      final problems = <String>[];
      for (var i = 0; i < truth.length; i++) {
        final t = truth[i];
        final r = reading.groups[i];
        expect(r.group.kind.name, t['kind']);
        final st = r.status;
        final want = t['status'] as String;
        final desc = '${t['kind']}#${t['index']} want=$want/${t['value']} got=${st.name}/${r.value} fill=${r.fill.map((f) => f.toStringAsFixed(2)).join(',')}';
        switch (want) {
          case 'ok':
            if (st == GroupStatus.ok && r.value != t['value']) {
              silentErrors++;
              problems.add('WRONG $desc');
            } else if (st != GroupStatus.ok) {
              falseFlags++;
              problems.add('flag  $desc');
            }
          case 'ok_or_uncertain':
            if (st == GroupStatus.ok && r.value != t['value']) {
              silentErrors++;
              problems.add('WRONG $desc');
            } else if (st == GroupStatus.blank) {
              falseFlags++;
              problems.add('flag  $desc');
            }
          default:
            if (st.name != want) {
              if (st == GroupStatus.ok) {
                silentErrors++;
                problems.add('WRONG $desc');
              } else {
                missedFlags++;
                problems.add('other $desc');
              }
            }
        }
      }
      // ignore: avoid_print
      print('$name: ${ms}ms, roll=${reading.roll} set=${reading.setIndex} '
          'silent=$silentErrors falseFlags=$falseFlags otherFlag=$missedFlags noise=${noise.toStringAsFixed(3)}');
      for (final p in problems) {
        // ignore: avoid_print
        print('   $p');
      }
      expect(silentErrors, 0, reason: 'a wrong answer was read without flagging it');
      expect(falseFlags, lessThanOrEqualTo(1));
    });
  }
}

/// Straightened sheet with what was read: green = counted mark,
/// orange = needs teacher review, thin blue = empty bubble found.
img.Image _overlay(SheetReading r) {
  final out = r.warped.toImage().convert(numChannels: 3);
  final k = r.pxPerMm;
  for (final g in r.groups) {
    for (var i = 0; i < g.centers.length; i++) {
      final c = g.centers[i];
      final marked = g.marked.contains(i) ||
          (g.needsReview && (g.bestGuess == i || g.touched.contains(i)));
      final color = !marked
          ? img.ColorRgb8(80, 140, 255)
          : g.needsReview
              ? img.ColorRgb8(255, 140, 0)
              : img.ColorRgb8(0, 200, 0);
      img.drawCircle(out,
          x: (c.x * k).round(), y: (c.y * k).round(), radius: (2.6 * k).round(), color: color);
      if (marked) {
        img.drawCircle(out,
            x: (c.x * k).round(), y: (c.y * k).round(), radius: (2.9 * k).round(), color: color);
      }
    }
  }
  return out;
}
