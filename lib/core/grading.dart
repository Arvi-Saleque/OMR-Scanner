import 'scan/bubble_reader.dart';
import 'sheet_layout.dart';

/// Answer key for one set: correct option index per question. A question may
/// accept more than one option (e.g. after a disputed question).
class AnswerKey {
  final List<Set<int>> correct;
  const AnswerKey(this.correct);

  factory AnswerKey.single(List<int> options) =>
      AnswerKey([for (final o in options) {o}]);
}

enum AnswerOutcome { correct, wrong, blank, invalid }

/// Stored answer meaning "marked, but not countable" (multiple marks or an
/// unclear mark the teacher cancelled). `null` means left blank.
const int invalidAnswer = -1;

class GradeResult {
  final List<AnswerOutcome> outcomes;
  final double score;
  final double maxScore;
  const GradeResult(this.outcomes, this.score, this.maxScore);

  int count(AnswerOutcome o) => outcomes.where((x) => x == o).length;
}

/// Grades a reading. Multiple marks and ambiguous marks count as invalid
/// (no marks) unless the teacher resolved them via [overrides]
/// (question index -> option index, or null for "treat as blank").
GradeResult grade(
  SheetReading reading,
  AnswerKey key, {
  Map<int, int?> overrides = const {},
  double marksPerQuestion = 1,
  double negativePerWrong = 0,
}) {
  final outcomes = <AnswerOutcome>[];
  var score = 0.0;
  for (final g in reading.of(FieldKind.question)) {
    final q = g.group.index;
    final AnswerOutcome o;
    final int? answer = overrides.containsKey(q) ? overrides[q] : g.value;
    if (answer == null) {
      o = !overrides.containsKey(q) && g.status != GroupStatus.blank
          ? AnswerOutcome.invalid
          : AnswerOutcome.blank;
    } else {
      o = key.correct[q].contains(answer) ? AnswerOutcome.correct : AnswerOutcome.wrong;
    }
    if (o == AnswerOutcome.correct) score += marksPerQuestion;
    if (o == AnswerOutcome.wrong) score -= negativePerWrong;
    outcomes.add(o);
  }
  return GradeResult(outcomes, score, marksPerQuestion * outcomes.length);
}

/// Grades stored answers (option index, null = blank, [invalidAnswer]).
GradeResult gradeAnswers(
  List<int?> answers,
  AnswerKey key, {
  double marksPerQuestion = 1,
  double negativePerWrong = 0,
}) {
  final outcomes = <AnswerOutcome>[];
  var score = 0.0;
  for (var q = 0; q < answers.length; q++) {
    final a = answers[q];
    final AnswerOutcome o;
    if (a == null) {
      o = AnswerOutcome.blank;
    } else if (a == invalidAnswer) {
      o = AnswerOutcome.invalid;
    } else {
      o = q < key.correct.length && key.correct[q].contains(a)
          ? AnswerOutcome.correct
          : AnswerOutcome.wrong;
    }
    if (o == AnswerOutcome.correct) score += marksPerQuestion;
    if (o == AnswerOutcome.wrong) score -= negativePerWrong;
    outcomes.add(o);
  }
  return GradeResult(outcomes, score, marksPerQuestion * answers.length);
}
