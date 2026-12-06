import 'package:flutter/foundation.dart';

import '../core/sheet_config.dart';
import '../models/exam.dart';

/// In-memory app state for phase 2. Phase 3 moves this into SQLite (drift).
class AppState extends ChangeNotifier {
  AppState._();
  static final instance = AppState._();

  final List<Exam> exams = [];

  Exam createExam(SheetConfig config) {
    final e = Exam(config);
    exams.insert(0, e);
    notifyListeners();
    return e;
  }

  void changed() => notifyListeners();

  /// Adds a result, replacing an earlier scan of the same roll number.
  /// Returns true if an earlier result was replaced.
  bool saveResult(Exam exam, ScanRecord r) {
    final i = exam.results.indexWhere((x) => x.roll == r.roll && !r.roll.contains('?'));
    final replaced = i >= 0;
    if (replaced) {
      exam.results[i] = r;
    } else {
      exam.results.insert(0, r);
    }
    notifyListeners();
    return replaced;
  }

  static String newExamId() {
    const chars = 'ABCDEFGHJKLMNPQRSTUVWXYZ23456789';
    final t = DateTime.now().microsecondsSinceEpoch;
    var n = t, s = '';
    for (var i = 0; i < 6; i++) {
      s += chars[n % chars.length];
      n ~/= chars.length;
    }
    return s;
  }
}
