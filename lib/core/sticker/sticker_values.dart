import '../paper/digit_reader.dart';
import '../paper/paper_scanner.dart' show normalizeRoll;

/// One box on the review screen: what is in it and whether the teacher still
/// has to look at it.
class StickerCell {
  /// The digit, or null for an empty box.
  final int? digit;

  /// The app is not sure of [digit] (or that the box is empty): shown in red
  /// until the teacher taps it.
  final bool unsure;

  /// The teacher set this box by hand.
  final bool edited;

  const StickerCell({this.digit, this.unsure = false, this.edited = false});

  static const empty = StickerCell();

  bool get isEmpty => digit == null;

  factory StickerCell.fromReading(DigitReading r) =>
      r.empty ? StickerCell.empty : StickerCell(digit: r.value ?? r.guess, unsure: r.value == null);

  StickerCell setByTeacher(int? d) => StickerCell(digit: d, edited: true);
}

enum FieldProblem {
  /// Nothing written.
  empty,

  /// An empty box between written ones (a digit too faint, or a stray mark).
  gap,

  /// At least one box the app is not sure of.
  unsure,
}

/// The digits written in a row of boxes, read left to right. Leading and
/// trailing empty boxes are fine (a 4-digit roll in 6 boxes, "45" in the
/// right or left two marks boxes).
class FieldValue {
  final String digits;
  final FieldProblem? problem;
  const FieldValue(this.digits, this.problem);

  bool get ok => problem == null;
}

FieldValue readField(List<StickerCell> cells) {
  final first = cells.indexWhere((c) => !c.isEmpty);
  if (first < 0) {
    return FieldValue('', cells.any((c) => c.unsure) ? FieldProblem.unsure : FieldProblem.empty);
  }
  final last = cells.lastIndexWhere((c) => !c.isEmpty);
  final inner = cells.sublist(first, last + 1);
  final digits = inner.where((c) => !c.isEmpty).map((c) => c.digit).join();
  if (cells.any((c) => c.unsure)) return FieldValue(digits, FieldProblem.unsure);
  if (inner.any((c) => c.isEmpty)) return FieldValue(digits, FieldProblem.gap);
  return FieldValue(digits, null);
}

/// What the review screen saves: roll and marks, or why it can't yet.
class StickerResult {
  final String? roll;
  final int? marks;
  final List<String> problems;
  const StickerResult(this.roll, this.marks, this.problems);

  bool get ok => problems.isEmpty;
}

/// Checks a sticker's boxes. [fullMarks] (when known) holds back marks above
/// it; [takenRolls] are rolls already saved for this exam (normalised), so a
/// second scan of the same roll is pointed out; [maxRollDigits] (a website
/// exam's roll length) holds back a longer roll.
StickerResult checkSticker(List<StickerCell> roll, List<StickerCell> marks,
    {num? fullMarks, Set<String> takenRolls = const {}, bool allowDuplicate = false, int? maxRollDigits}) {
  final problems = <String>[];
  final r = readField(roll), m = readField(marks);
  switch (r.problem) {
    case FieldProblem.empty:
      problems.add('রোল লেখা নেই।');
    case FieldProblem.gap:
      problems.add('রোলের মাঝে একটা ঘর ফাঁকা পড়েছে, দেখে ঠিক করুন।');
    case FieldProblem.unsure:
      problems.add('লাল ঘরগুলো দেখে ঠিক করুন।');
    case null:
  }
  switch (m.problem) {
    case FieldProblem.empty:
      problems.add('নম্বর লেখা নেই।');
    case FieldProblem.gap:
      problems.add('নম্বরের মাঝে একটা ঘর ফাঁকা পড়েছে, দেখে ঠিক করুন।');
    case FieldProblem.unsure:
      if (r.problem != FieldProblem.unsure) problems.add('লাল ঘরগুলো দেখে ঠিক করুন।');
    case null:
  }
  final rollText = r.ok ? normalizeRoll(r.digits) : null;
  final marksValue = m.ok ? int.parse(m.digits) : null;
  if (marksValue != null && fullMarks != null && marksValue > fullMarks) {
    problems.add('নম্বর $marksValue, কিন্তু পূর্ণমান ${_num(fullMarks)}। ঘরগুলো দেখে ঠিক করুন।');
  }
  if (rollText != null && maxRollDigits != null && rollText.length > maxRollDigits) {
    problems.add('রোল $rollText, কিন্তু এই পরীক্ষায় রোল $maxRollDigits অঙ্কের। ঘরগুলো দেখে ঠিক করুন।');
  }
  if (rollText != null && !allowDuplicate && takenRolls.contains(rollText)) {
    problems.add('রোল $rollText আগেই স্ক্যান হয়েছে।');
  }
  return StickerResult(rollText, marksValue, problems);
}

String _num(num n) => n == n.roundToDouble() ? n.round().toString() : n.toString();
