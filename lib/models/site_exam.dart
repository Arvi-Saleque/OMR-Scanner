import '../core/grading.dart';
import '../core/sheet_config.dart';
import 'exam.dart';

/// An exam set up for OMR on the Shifat's Tale website, as its API sends it
/// (GET /api/omr/v1/exams). Kept on the phone so scanning works offline.
class SiteExam {
  final String id;

  /// Six-character code the website prints on the sheet.
  final String sheetCode;
  final String name;
  final String batchName;
  final String subject;
  final DateTime? examDate;
  final double totalMarks;
  final int questionCount;
  final int optionCount;

  /// Number of question sets on the website (1 to 4). One set means the
  /// printed sheet has no set code.
  final int setCount;
  final int rollDigits;
  final double marksPerQuestion;
  final double negativeMarks;

  /// Correct option per question for each set; null = not counted.
  final List<List<int?>> answerKeys;
  final bool scanningOpen;
  final int layoutVersion;

  const SiteExam({
    required this.id,
    required this.sheetCode,
    required this.name,
    required this.batchName,
    required this.subject,
    required this.examDate,
    required this.totalMarks,
    required this.questionCount,
    required this.optionCount,
    required this.setCount,
    required this.rollDigits,
    required this.marksPerQuestion,
    required this.negativeMarks,
    required this.answerKeys,
    required this.scanningOpen,
    required this.layoutVersion,
  });

  factory SiteExam.fromJson(Map<String, dynamic> j) {
    final batch = j['batch'];
    return SiteExam(
      id: j['id'] as String,
      sheetCode: j['sheetCode'] as String,
      name: j['name'] as String? ?? '',
      batchName: batch is Map ? (batch['name'] as String? ?? '') : (j['batchName'] as String? ?? ''),
      subject: j['subject'] as String? ?? '',
      examDate: DateTime.tryParse(j['examDate'] as String? ?? ''),
      totalMarks: (j['totalMarks'] as num?)?.toDouble() ?? 0,
      questionCount: j['questionCount'] as int,
      optionCount: j['optionCount'] as int? ?? 4,
      setCount: j['setCount'] as int? ?? 1,
      rollDigits: j['rollDigits'] as int? ?? 3,
      marksPerQuestion: (j['marksPerQuestion'] as num?)?.toDouble() ?? 1,
      negativeMarks: (j['negativeMarks'] as num?)?.toDouble() ?? 0,
      answerKeys: [
        for (final k in j['answerKeys'] as List? ?? []) [for (final a in k as List) a as int?],
      ],
      scanningOpen: j['scanningOpen'] as bool? ?? false,
      layoutVersion: j['layoutVersion'] as int? ?? 1,
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'sheetCode': sheetCode,
        'name': name,
        'batchName': batchName,
        'subject': subject,
        'examDate': examDate?.toIso8601String(),
        'totalMarks': totalMarks,
        'questionCount': questionCount,
        'optionCount': optionCount,
        'setCount': setCount,
        'rollDigits': rollDigits,
        'marksPerQuestion': marksPerQuestion,
        'negativeMarks': negativeMarks,
        'answerKeys': answerKeys,
        'scanningOpen': scanningOpen,
        'layoutVersion': layoutVersion,
      };

  /// This app can read the sheet only if the website printed it with the
  /// same layout version and options.
  bool get readable =>
      layoutVersion == SheetConfig.layoutVersion &&
      optionCount == 4 &&
      questionCount >= 1 &&
      questionCount <= SheetConfig.maxQuestions &&
      rollDigits >= 1 &&
      rollDigits <= 10 &&
      setCount >= 1 &&
      setCount <= 4;

  /// The sheet as the website prints it: no subject code, and a set code
  /// only when there is more than one set.
  SheetConfig get sheetConfig => SheetConfig(
        examId: sheetCode,
        examTitle: name,
        subject: subject,
        className: batchName,
        questionCount: questionCount,
        optionCount: 4,
        rollDigits: rollDigits,
        subjectCodeDigits: 0,
        setCount: setCount > 1 ? setCount : 0,
      );

  /// The key for a set, or null when the website has no key for it yet.
  List<int?>? keyFor(int? setIndex) {
    final s = setCount > 1 ? setIndex : 0;
    if (s == null || s < 0 || s >= answerKeys.length) return null;
    final k = answerKeys[s];
    return k.any((a) => a != null) ? k : null;
  }

  /// Marks the way the website does: questions with no key are skipped.
  SiteGrade? grade(int? setIndex, List<int?> answers) {
    final key = keyFor(setIndex);
    if (key == null) return null;
    var correct = 0, wrong = 0, counted = 0;
    for (var q = 0; q < key.length; q++) {
      final k = key[q];
      if (k == null) continue;
      counted++;
      final a = q < answers.length ? answers[q] : null;
      if (a == null || a == invalidAnswer) continue;
      if (a == k) {
        correct++;
      } else {
        wrong++;
      }
    }
    return SiteGrade(
      score: correct * marksPerQuestion - wrong * negativeMarks,
      maxScore: counted * marksPerQuestion,
      correct: correct,
      wrong: wrong,
    );
  }

  /// An [Exam] for the scanner and review screens, which read the sheet with
  /// this exam's layout. The review screen's score comes from [grade].
  Exam toScanExam() {
    final e = Exam(sheetConfig);
    for (var s = 0; s < answerKeys.length; s++) {
      e.keys[s] = AnswerKey([for (final a in answerKeys[s]) a == null ? <int>{} : {a}]);
    }
    return e;
  }
}

class SiteGrade {
  final double score;
  final double maxScore;
  final int correct;
  final int wrong;
  const SiteGrade({required this.score, required this.maxScore, required this.correct, required this.wrong});
}

enum SiteScanState { pending, sent, refused }

/// One scanned sheet waiting to go to the website, or already sent.
class SiteScan {
  /// Random id made on the phone, so sending the same scan twice is safe.
  final String clientScanId;
  final String examId;
  final String roll;
  final int? setIndex;
  final List<int?> answers;
  final int reviewedCount;
  final DateTime scannedAt;

  SiteScanState state;

  /// What the website did with it: APPLIED, UNMATCHED, HELD or DISCARDED.
  String? status;
  String? reason;
  String? studentName;
  double? score;
  double? maxScore;

  /// Why the website refused it, in the website's words.
  String? error;

  SiteScan({
    required this.clientScanId,
    required this.examId,
    required this.roll,
    required this.setIndex,
    required this.answers,
    required this.reviewedCount,
    required this.scannedAt,
    this.state = SiteScanState.pending,
    this.status,
    this.reason,
    this.studentName,
    this.score,
    this.maxScore,
    this.error,
  });

  Map<String, dynamic> toApi() => {
        'clientScanId': clientScanId,
        'examId': examId,
        'roll': roll,
        'setIndex': setIndex,
        'answers': answers,
        'reviewedCount': reviewedCount,
        'scannedAt': scannedAt.toUtc().toIso8601String(),
      };

  Map<String, dynamic> toJson() => {
        ...toApi(),
        'state': state.name,
        'status': status,
        'reason': reason,
        'studentName': studentName,
        'score': score,
        'maxScore': maxScore,
        'error': error,
      };

  factory SiteScan.fromJson(Map<String, dynamic> j) => SiteScan(
        clientScanId: j['clientScanId'] as String,
        examId: j['examId'] as String,
        roll: j['roll'] as String,
        setIndex: j['setIndex'] as int?,
        answers: (j['answers'] as List).cast<int?>(),
        reviewedCount: j['reviewedCount'] as int? ?? 0,
        scannedAt: DateTime.tryParse(j['scannedAt'] as String? ?? '') ?? DateTime.now(),
        state: SiteScanState.values.firstWhere((s) => s.name == j['state'], orElse: () => SiteScanState.pending),
        status: j['status'] as String?,
        reason: j['reason'] as String?,
        studentName: j['studentName'] as String?,
        score: (j['score'] as num?)?.toDouble(),
        maxScore: (j['maxScore'] as num?)?.toDouble(),
        error: j['error'] as String?,
      );

  /// Applies one entry of the website's reply.
  void applyOutcome(Map<String, dynamic> o) {
    if (o['ok'] == true) {
      state = SiteScanState.sent;
      status = o['status'] as String?;
      reason = o['reason'] as String?;
      studentName = o['studentName'] as String?;
      score = (o['score'] as num?)?.toDouble();
      maxScore = (o['maxScore'] as num?)?.toDouble();
      error = null;
    } else if (o['error'] == 'SERVER_ERROR') {
      // try again later
      state = SiteScanState.pending;
    } else {
      state = SiteScanState.refused;
      error = o['message'] as String? ?? o['error'] as String?;
    }
  }

  /// Short Bengali line on what happened to this sheet.
  String get statusText {
    switch (state) {
      case SiteScanState.pending:
        return 'পাঠানো বাকি';
      case SiteScanState.refused:
        return 'ওয়েবসাইট নেয়নি: ${error ?? ''}';
      case SiteScanState.sent:
        break;
    }
    switch (status) {
      case 'APPLIED':
        return 'রেজাল্টে উঠেছে${studentName == null ? '' : ': $studentName'}';
      case 'UNMATCHED':
        return reason == 'AMBIGUOUS_ROLL'
            ? 'এই রোল দুজনের, ওয়েবসাইটে ছাত্র বেছে দিন'
            : 'এই রোলে ব্যাচে কেউ নেই, ওয়েবসাইটে ঠিক করুন';
      case 'HELD':
        switch (reason) {
          case 'NO_ANSWER_KEY':
            return 'ওয়েবসাইটে এই সেটের উত্তর দেওয়া নেই';
          case 'RESULTS_PUBLISHED':
            return 'রেজাল্ট প্রকাশিত, নম্বর বদলায়নি';
          case 'NEWER_SCAN_EXISTS':
          case 'REPLACED_BY_NEWER_SCAN':
            return 'এই ছাত্রের নতুন স্ক্যান আছে';
          default:
            return 'ওয়েবসাইটে দেখে নিন';
        }
      case 'DISCARDED':
        return 'ওয়েবসাইটে বাদ দেওয়া হয়েছে';
      default:
        return 'পাঠানো হয়েছে';
    }
  }

  bool get needsAttention =>
      state == SiteScanState.refused || (state == SiteScanState.sent && status != 'APPLIED');
}
