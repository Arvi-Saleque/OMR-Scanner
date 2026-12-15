import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';

import '../core/sheet_config.dart';
import '../models/exam.dart';
import 'analytics.dart';

/// App state, saved to a JSON file in the app's private storage after every
/// change, so nothing is lost when the app is closed.
class AppState extends ChangeNotifier {
  AppState._();
  static final instance = AppState._();

  final List<Exam> exams = [];
  File? _file;

  /// Loads saved exams. Call once at startup.
  Future<void> load() async {
    try {
      final dir = await getApplicationDocumentsDirectory();
      _file = File('${dir.path}/omr_data.json');
      if (await _file!.exists()) {
        final j = jsonDecode(await _file!.readAsString()) as Map<String, dynamic>;
        exams
          ..clear()
          ..addAll([
            for (final e in j['exams'] as List) Exam.fromJson(e as Map<String, dynamic>),
          ]);
      }
    } catch (e) {
      debugPrint('could not load saved data: $e');
    }
    notifyListeners();
  }

  Future<void> _save() async {
    final f = _file;
    if (f == null) return;
    final tmp = File('${f.path}.tmp');
    await tmp.writeAsString(jsonEncode({
      'version': 1,
      'exams': [for (final e in exams) e.toJson()],
    }));
    await tmp.rename(f.path); // atomic replace: never a half-written file
  }

  void changed() {
    notifyListeners();
    _save();
  }

  Exam createExam(SheetConfig config) {
    final e = Exam(config);
    exams.insert(0, e);
    changed();
    Analytics.event('exam_created', {'mode': 'omr_sheet'});
    return e;
  }

  void deleteExam(Exam e) {
    exams.remove(e);
    changed();
  }

  void deleteResult(Exam e, ScanRecord r) {
    e.results.remove(r);
    changed();
  }

  /// Adds a result, replacing an earlier scan of the same roll number.
  /// Returns true if an earlier result was replaced.
  bool saveResult(Exam exam, ScanRecord r) {
    final i = exam.results.indexWhere((x) => x.roll == r.roll);
    final replaced = i >= 0;
    if (replaced) {
      exam.results[i] = r;
    } else {
      exam.results.insert(0, r);
    }
    changed();
    Analytics.event('sheet_scanned', {'mode': 'omr_sheet'});
    return replaced;
  }

  static String newExamId() {
    const chars = 'ABCDEFGHJKLMNPQRSTUVWXYZ23456789';
    var n = DateTime.now().microsecondsSinceEpoch, s = '';
    for (var i = 0; i < 6; i++) {
      s += chars[n % chars.length];
      n ~/= chars.length;
    }
    return s;
  }
}
