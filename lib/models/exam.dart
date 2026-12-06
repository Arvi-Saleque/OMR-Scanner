import '../core/grading.dart';
import '../core/sheet_config.dart';

/// One scanned and (possibly teacher-corrected) answer sheet.
class ScanRecord {
  final String roll;
  final String subjectCode;
  final int? setIndex;

  /// Final answer per question after teacher review (null = blank/invalid).
  final List<int?> answers;
  final GradeResult? grade;
  final DateTime scannedAt;

  /// How many groups the teacher had to look at.
  final int reviewedCount;

  ScanRecord({
    required this.roll,
    required this.subjectCode,
    required this.setIndex,
    required this.answers,
    required this.grade,
    required this.reviewedCount,
    DateTime? scannedAt,
  }) : scannedAt = scannedAt ?? DateTime.now();
}

class Exam {
  final SheetConfig config;

  /// Answer key per set index (0 = ক). Without set codes, only key 0 is used.
  final Map<int, AnswerKey> keys = {};
  final List<ScanRecord> results = [];

  /// Option chosen per question while editing a key, before it is complete.
  final Map<int, List<int?>> draftKeys = {};

  Exam(this.config);

  int get setCount => config.setCount == 0 ? 1 : config.setCount;

  AnswerKey? keyFor(int? setIndex) => keys[config.setCount == 0 ? 0 : (setIndex ?? -1)];

  bool get hasAllKeys => List.generate(setCount, (i) => i).every(keys.containsKey);
}
