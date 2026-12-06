import '../core/grading.dart';
import '../core/sheet_config.dart';

/// One scanned and (possibly teacher-corrected) answer sheet.
class ScanRecord {
  final String roll;
  final String subjectCode;
  final int? setIndex;

  /// Final answer per question after teacher review: option index, null for
  /// blank, [invalidAnswer] for multiple / cancelled marks.
  final List<int?> answers;
  final DateTime scannedAt;

  /// How many groups the teacher had to look at.
  final int reviewedCount;

  ScanRecord({
    required this.roll,
    required this.subjectCode,
    required this.setIndex,
    required this.answers,
    required this.reviewedCount,
    DateTime? scannedAt,
  }) : scannedAt = scannedAt ?? DateTime.now();

  Map<String, dynamic> toJson() => {
        'roll': roll,
        'subjectCode': subjectCode,
        'setIndex': setIndex,
        'answers': answers,
        'scannedAt': scannedAt.toIso8601String(),
        'reviewedCount': reviewedCount,
      };

  factory ScanRecord.fromJson(Map<String, dynamic> j) => ScanRecord(
        roll: j['roll'] as String,
        subjectCode: j['subjectCode'] as String? ?? '',
        setIndex: j['setIndex'] as int?,
        answers: (j['answers'] as List).cast<int?>(),
        reviewedCount: j['reviewedCount'] as int? ?? 0,
        scannedAt: DateTime.tryParse(j['scannedAt'] as String? ?? ''),
      );
}

class Exam {
  final SheetConfig config;

  /// Answer key per set index (0 = ক). Without set codes, only key 0 is used.
  final Map<int, AnswerKey> keys = {};
  final List<ScanRecord> results = [];

  /// Option chosen per question while editing a key, before it is complete.
  final Map<int, List<int?>> draftKeys = {};

  final DateTime createdAt;

  Exam(this.config, {DateTime? createdAt}) : createdAt = createdAt ?? DateTime.now();

  int get setCount => config.setCount == 0 ? 1 : config.setCount;

  AnswerKey? keyFor(int? setIndex) => keys[config.setCount == 0 ? 0 : (setIndex ?? -1)];

  bool get hasAllKeys => List.generate(setCount, (i) => i).every(keys.containsKey);

  /// Score with the current key, so fixing the key later re-grades everyone.
  GradeResult? gradeOf(ScanRecord r) {
    final k = keyFor(r.setIndex);
    return k == null ? null : gradeAnswers(r.answers, k);
  }

  /// Results ordered by roll number.
  List<ScanRecord> get sortedResults => [...results]
    ..sort((a, b) {
      final x = int.tryParse(a.roll), y = int.tryParse(b.roll);
      return x != null && y != null ? x.compareTo(y) : a.roll.compareTo(b.roll);
    });

  Map<String, dynamic> toJson() => {
        'config': config.toJson(),
        'createdAt': createdAt.toIso8601String(),
        'keys': {
          for (final e in keys.entries)
            '${e.key}': [for (final s in e.value.correct) s.toList()],
        },
        'drafts': {for (final e in draftKeys.entries) '${e.key}': e.value},
        'results': [for (final r in results) r.toJson()],
      };

  factory Exam.fromJson(Map<String, dynamic> j) {
    final e = Exam(SheetConfig.fromJson(j['config'] as Map<String, dynamic>),
        createdAt: DateTime.tryParse(j['createdAt'] as String? ?? ''));
    (j['keys'] as Map<String, dynamic>? ?? {}).forEach((k, v) {
      e.keys[int.parse(k)] =
          AnswerKey([for (final q in v as List) (q as List).cast<int>().toSet()]);
    });
    (j['drafts'] as Map<String, dynamic>? ?? {}).forEach((k, v) {
      e.draftKeys[int.parse(k)] = (v as List).cast<int?>();
    });
    for (final r in j['results'] as List? ?? []) {
      e.results.add(ScanRecord.fromJson(r as Map<String, dynamic>));
    }
    return e;
  }
}
