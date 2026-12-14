import '../core/grading.dart';
import '../core/sheet_config.dart';

/// Shifat's Tale self exams, as the website's student API sends them
/// (`/api/omr/v1/student/*`). The student prints the PDF's last page, fills
/// it, and the app sends the answers; the website marks them.

/// How one answer travels to and from the website: 0-3 = ক-ঘ.
const int apiBlank = -1;
const int apiMultiple = -2;

/// The review screen's answers (null = blank, [invalidAnswer] = more than
/// one mark) in the website's numbers.
List<int> answersForApi(List<int?> answers) => [
      for (final a in answers)
        if (a == null)
          apiBlank
        else if (a == invalidAnswer || a < 0)
          apiMultiple
        else
          a,
    ];

/// The website and exam id in a self-exam sheet's QR:
/// `https://site/student/self-exams/<uuid>`. Null for any other QR.
({String site, String id})? parseSelfExamQr(String? raw) {
  if (raw == null) return null;
  final uri = Uri.tryParse(raw.trim());
  if (uri == null || uri.scheme != 'https' || uri.host.isEmpty) return null;
  final seg = uri.pathSegments.where((s) => s.isNotEmpty).toList();
  if (seg.length != 3 || seg[0] != 'student' || seg[1] != 'self-exams') return null;
  final id = seg[2].toLowerCase();
  if (!RegExp(r'^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$').hasMatch(id)) return null;
  final site = Uri(scheme: 'https', host: uri.host, port: uri.hasPort ? uri.port : null).toString();
  return (site: site, id: id);
}

/// "৭.৫", "-১", "১০"
String bnScore(num n) {
  final r = (n * 100).round() / 100;
  var s = r == r.roundToDouble() ? r.round().toString() : r.toStringAsFixed(2);
  if (s.contains('.')) s = s.replaceFirst(RegExp(r'0+$'), '');
  return s.split('').map((c) {
    final d = int.tryParse(c);
    return d == null ? c : banglaDigits[d];
  }).join();
}

String bnAnswer(int v) {
  if (v == apiBlank) return 'খালি';
  if (v == apiMultiple) return 'একাধিক';
  return v >= 0 && v < banglaOptions.length ? banglaOptions[v] : '?';
}

double _num(Object? v, [double fallback = 0]) => v is num ? v.toDouble() : fallback;
int _int(Object? v, [int fallback = 0]) => v is num ? v.toInt() : fallback;

class SelfAttempt {
  final String id;
  final int attemptNo;
  final double score;
  final double total;
  final int correct;
  final int wrong;
  final int blank;
  final DateTime? submittedAt;

  const SelfAttempt({
    required this.id,
    required this.attemptNo,
    required this.score,
    required this.total,
    required this.correct,
    required this.wrong,
    required this.blank,
    this.submittedAt,
  });

  factory SelfAttempt.fromJson(Map<String, dynamic> j) => SelfAttempt(
        id: j['id'] as String,
        attemptNo: _int(j['attemptNo'], 1),
        score: _num(j['score']),
        total: _num(j['total']),
        correct: _int(j['correct']),
        wrong: _int(j['wrong']),
        blank: _int(j['blank']),
        submittedAt: DateTime.tryParse(j['submittedAt'] as String? ?? '')?.toLocal(),
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'attemptNo': attemptNo,
        'score': score,
        'total': total,
        'correct': correct,
        'wrong': wrong,
        'blank': blank,
        'submittedAt': submittedAt?.toUtc().toIso8601String(),
      };
}

class SelfExam {
  final String id;
  final String title;
  final String senderName;
  final String note;
  final String subject;
  final String chapters;
  final int questionCount;
  final double marksPerQuestion;
  final double negativeMarks;
  final int? durationMinutes;
  final int? maxAttempts;
  final DateTime? closesAt;
  final bool open;
  final List<SelfAttempt> attempts;
  final double? best;
  final String webUrl;

  /// The answer sheet's layout fields, as printed on the PDF.
  final int layoutVersion;
  final int optionCount;
  final int rollDigits;
  final int subjectCodeDigits;
  final int setCount;

  const SelfExam({
    required this.id,
    required this.title,
    this.senderName = '',
    this.note = '',
    this.subject = '',
    this.chapters = '',
    required this.questionCount,
    this.marksPerQuestion = 1,
    this.negativeMarks = 0,
    this.durationMinutes,
    this.maxAttempts,
    this.closesAt,
    this.open = true,
    this.attempts = const [],
    this.best,
    this.webUrl = '',
    this.layoutVersion = 1,
    this.optionCount = 4,
    this.rollDigits = 3,
    this.subjectCodeDigits = 0,
    this.setCount = 0,
  });

  factory SelfExam.fromJson(Map<String, dynamic> j) {
    final sheet = j['sheet'] as Map<String, dynamic>? ?? const {};
    return SelfExam(
      id: j['id'] as String,
      title: j['title'] as String? ?? '',
      senderName: j['senderName'] as String? ?? '',
      note: j['note'] as String? ?? '',
      subject: j['subject'] as String? ?? '',
      chapters: j['chapters'] as String? ?? '',
      questionCount: _int(j['questionCount']),
      marksPerQuestion: _num(j['marksPerQuestion'], 1),
      negativeMarks: _num(j['negativeMarks']),
      durationMinutes: j['durationMinutes'] is num ? (j['durationMinutes'] as num).toInt() : null,
      maxAttempts: j['maxAttempts'] is num ? (j['maxAttempts'] as num).toInt() : null,
      closesAt: DateTime.tryParse(j['closesAt'] as String? ?? '')?.toLocal(),
      open: j['open'] as bool? ?? true,
      attempts: [
        for (final a in j['attempts'] as List? ?? const [])
          if (a is Map<String, dynamic>) SelfAttempt.fromJson(a),
      ],
      best: j['best'] is num ? (j['best'] as num).toDouble() : null,
      webUrl: j['webUrl'] as String? ?? '',
      layoutVersion: _int(sheet['layoutVersion'], 1),
      optionCount: _int(sheet['optionCount'], 4),
      rollDigits: _int(sheet['rollDigits'], 3),
      subjectCodeDigits: _int(sheet['subjectCodeDigits']),
      setCount: _int(sheet['setCount']),
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'title': title,
        'senderName': senderName,
        'note': note,
        'subject': subject,
        'chapters': chapters,
        'questionCount': questionCount,
        'marksPerQuestion': marksPerQuestion,
        'negativeMarks': negativeMarks,
        'durationMinutes': durationMinutes,
        'maxAttempts': maxAttempts,
        'closesAt': closesAt?.toUtc().toIso8601String(),
        'open': open,
        'attempts': [for (final a in attempts) a.toJson()],
        'best': best,
        'webUrl': webUrl,
        'sheet': {
          'layoutVersion': layoutVersion,
          'questionCount': questionCount,
          'optionCount': optionCount,
          'rollDigits': rollDigits,
          'subjectCodeDigits': subjectCodeDigits,
          'setCount': setCount,
        },
      };

  /// This app reads the sheet only when it was printed with a layout it knows.
  bool get readable =>
      layoutVersion == SheetConfig.layoutVersion &&
      questionCount >= 1 &&
      questionCount <= SheetConfig.maxQuestions &&
      optionCount >= 2 &&
      optionCount <= 5 &&
      rollDigits >= 1 &&
      rollDigits <= 10 &&
      subjectCodeDigits >= 0 &&
      subjectCodeDigits <= 4 &&
      setCount >= 0 &&
      setCount <= 4;

  bool get attemptsLeft => maxAttempts == null || attempts.length < maxAttempts!;

  SheetConfig get sheetConfig => SheetConfig(
        examId: 'SELF',
        examTitle: title,
        subject: subject,
        questionCount: questionCount,
        optionCount: optionCount,
        rollDigits: rollDigits,
        subjectCodeDigits: subjectCodeDigits,
        setCount: setCount,
      );
}

enum SelfItemStatus { right, wrong, blank, multiple, noKey }

class SelfItem {
  final int no;
  final int given;
  final int correct;
  final SelfItemStatus status;
  const SelfItem(this.no, this.given, this.correct, this.status);

  factory SelfItem.fromJson(Map<String, dynamic> j) => SelfItem(
        _int(j['no']),
        _int(j['given'], apiBlank),
        _int(j['correct'], apiBlank),
        switch (j['status']) {
          'RIGHT' => SelfItemStatus.right,
          'WRONG' => SelfItemStatus.wrong,
          'BLANK' => SelfItemStatus.blank,
          'MULTIPLE' => SelfItemStatus.multiple,
          _ => SelfItemStatus.noKey,
        },
      );
}

/// One marked sheet, with every question's right answer.
class SelfResult {
  final String examTitle;
  final SelfAttempt attempt;
  final List<SelfItem> items;
  final String webUrl;
  const SelfResult({required this.examTitle, required this.attempt, required this.items, required this.webUrl});

  factory SelfResult.fromJson(Map<String, dynamic> j, {String examTitle = ''}) => SelfResult(
        examTitle: j['examTitle'] as String? ?? examTitle,
        attempt: SelfAttempt.fromJson(j['attempt'] as Map<String, dynamic>),
        items: [
          for (final i in j['items'] as List? ?? const [])
            if (i is Map<String, dynamic>) SelfItem.fromJson(i),
        ],
        webUrl: j['webUrl'] as String? ?? '',
      );
}

/// A scanned sheet kept on the phone until the website has it.
class PendingSheet {
  final String clientId;
  final String examId;
  final String examTitle;
  final List<int> answers;
  final DateTime scannedAt;

  /// Why the website would not take it (closed, no tries left); null while
  /// it simply waits for the internet.
  String? refused;

  PendingSheet({
    required this.clientId,
    required this.examId,
    required this.examTitle,
    required this.answers,
    DateTime? scannedAt,
    this.refused,
  }) : scannedAt = scannedAt ?? DateTime.now();

  factory PendingSheet.fromJson(Map<String, dynamic> j) => PendingSheet(
        clientId: j['clientId'] as String,
        examId: j['examId'] as String,
        examTitle: j['examTitle'] as String? ?? '',
        answers: [for (final a in j['answers'] as List) (a as num).toInt()],
        scannedAt: DateTime.tryParse(j['scannedAt'] as String? ?? ''),
        refused: j['refused'] as String?,
      );

  Map<String, dynamic> toJson() => {
        'clientId': clientId,
        'examId': examId,
        'examTitle': examTitle,
        'answers': answers,
        'scannedAt': scannedAt.toIso8601String(),
        'refused': refused,
      };
}
