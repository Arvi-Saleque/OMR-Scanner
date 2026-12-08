import '../core/paper/paper_layout.dart';

/// An exam made on the Effy Tech website (question set generator), as the
/// app downloads it: one answer key and printed layout per set.
class OnlineExam {
  final String id;

  /// Printed in the code strip of every paper.
  final int code;
  final String title, subject, className;
  final int questionCount, setCount;

  /// ready: scanning open · closed: the teacher stopped scanning on the website.
  final String status;
  final DateTime createdAt;
  final List<OnlineSet> sets;

  const OnlineExam({
    required this.id,
    required this.code,
    required this.title,
    required this.subject,
    required this.className,
    required this.questionCount,
    required this.setCount,
    required this.status,
    required this.createdAt,
    required this.sets,
  });

  bool get open => status == 'ready';

  OnlineSet? set(int index) {
    for (final s in sets) {
      if (s.index == index) return s;
    }
    return null;
  }

  /// From a `qs_exams` row with its `qs_exam_sets` embedded.
  factory OnlineExam.fromRow(Map<String, dynamic> r) => OnlineExam(
        id: r['id'] as String,
        code: r['code'] as int,
        title: r['title'] as String? ?? '',
        subject: r['subject'] as String? ?? '',
        className: r['class_name'] as String? ?? '',
        questionCount: r['question_count'] as int,
        setCount: r['set_count'] as int,
        status: r['status'] as String,
        createdAt: DateTime.tryParse(r['created_at'] as String? ?? '') ?? DateTime.now(),
        sets: [
          for (final s in (r['qs_exam_sets'] as List? ?? []).cast<Map<String, dynamic>>())
            if (s['layout'] != null) OnlineSet.fromRow(s),
        ]..sort((a, b) => a.index.compareTo(b.index)),
      );

  Map<String, dynamic> toRow() => {
        'id': id,
        'code': code,
        'title': title,
        'subject': subject,
        'class_name': className,
        'question_count': questionCount,
        'set_count': setCount,
        'status': status,
        'created_at': createdAt.toIso8601String(),
        'qs_exam_sets': [for (final s in sets) s.toRow()],
      };
}

class OnlineSet {
  final int index;
  final String label;

  /// One entry per question: ক খ গ ঘ, or '' when the teacher gave no answer.
  final List<String> key;
  final PaperLayout layout;

  const OnlineSet(this.index, this.label, this.key, this.layout);

  factory OnlineSet.fromRow(Map<String, dynamic> s) => OnlineSet(
        s['set_index'] as int,
        s['set_label'] as String,
        (s['answer_key'] as List).cast<String>(),
        PaperLayout.fromJson(s['layout'] as Map<String, dynamic>),
      );

  Map<String, dynamic> toRow() => {
        'set_index': index,
        'set_label': label,
        'answer_key': key,
        'layout': layout.toJson(),
      };
}

const paperLetters = ['ক', 'খ', 'গ', 'ঘ'];

/// Stored answer values, as the website's `qs_results.answers` uses them.
const answerBlank = -1;
const answerInvalid = 9;

enum UploadState { pending, uploaded, failed }

/// One scanned question paper, kept on the phone until it is uploaded.
class PaperResult {
  final String examId;
  final String roll;
  final int setIndex;

  /// Per question: 0-3 = ক-ঘ, [answerBlank], [answerInvalid].
  final List<int> answers;
  final int reviewed;
  final DateTime scannedAt;
  UploadState state;
  String? error;

  PaperResult({
    required this.examId,
    required this.roll,
    required this.setIndex,
    required this.answers,
    required this.reviewed,
    DateTime? scannedAt,
    this.state = UploadState.pending,
    this.error,
  }) : scannedAt = scannedAt ?? DateTime.now();

  Map<String, dynamic> toJson() => {
        'examId': examId,
        'roll': roll,
        'setIndex': setIndex,
        'answers': answers,
        'reviewed': reviewed,
        'scannedAt': scannedAt.toIso8601String(),
        'state': state.name,
        'error': error,
      };

  factory PaperResult.fromJson(Map<String, dynamic> j) => PaperResult(
        examId: j['examId'] as String,
        roll: j['roll'] as String,
        setIndex: j['setIndex'] as int,
        answers: (j['answers'] as List).cast<int>(),
        reviewed: j['reviewed'] as int? ?? 0,
        scannedAt: DateTime.tryParse(j['scannedAt'] as String? ?? ''),
        state: UploadState.values.asNameMap()[j['state']] ?? UploadState.pending,
        error: j['error'] as String?,
      );
}

/// Correct answers with the set's current key ('' in the key = not counted).
({int correct, int total}) scorePaper(List<int> answers, List<String> key) {
  var correct = 0, total = 0;
  for (var i = 0; i < key.length && i < answers.length; i++) {
    if (key[i].isEmpty) continue;
    total++;
    final a = answers[i];
    if (a >= 0 && a < 4 && paperLetters[a] == key[i]) correct++;
  }
  return (correct: correct, total: total);
}
