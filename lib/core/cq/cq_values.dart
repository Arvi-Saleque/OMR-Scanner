import '../paper/paper_scanner.dart' show QuestionReading, normalizeRoll;
import '../scan/bubble_reader.dart' show GroupStatus;
import '../sticker/sticker_values.dart' show StickerCell;

/// One row of a CQ strip on the review screen, as a [StickerCell]: the
/// filled bubble's digit, or null for a row with nothing filled.
StickerCell cqCell(QuestionReading q) => switch (q.status) {
      GroupStatus.ok => StickerCell(digit: q.marked.single),
      GroupStatus.blank => StickerCell.empty,
      _ => StickerCell(digit: q.bestGuess, unsure: true),
    };

/// The half-mark bubble on the review screen.
class HalfCell {
  /// null: the app is not sure.
  final bool? filled;
  final bool edited;
  const HalfCell(this.filled, {this.edited = false});
  bool get unsure => filled == null;
}

class CqResult {
  final String? roll;
  final double? marks;
  final List<String> problems;
  const CqResult(this.roll, this.marks, this.problems);
  bool get ok => problems.isEmpty;
}

String _m(double v) => v == v.roundToDouble() ? v.round().toString() : v.toString();

/// Checks a CQ strip's rows, the way the website reads them: every roll row
/// has one bubble; marks are hundreds·100 + tens·10 + units (+ ½), a place
/// with nothing filled counting as 0, and nothing filled at all is no marks.
/// Marks above [fullMarks] are held back here; rolls not in the batch are the
/// website's to hold.
CqResult checkCq(List<StickerCell> roll, List<StickerCell> marks, HalfCell half,
    {double? fullMarks, Set<String> takenRolls = const {}, bool allowDuplicate = false}) {
  final problems = <String>[];
  final unsure = [...roll, ...marks].any((c) => c.unsure) || half.unsure;
  if (unsure) problems.add('লাল সারিগুলো দেখে ঠিক করুন।');
  final emptyRows = [for (var i = 0; i < roll.length; i++) if (!roll[i].unsure && roll[i].isEmpty) i + 1];
  if (emptyRows.isNotEmpty) {
    problems.add('রোলের ${emptyRows.join(', ')} নম্বর সারিতে কোনো বৃত্ত ভরাট নেই।');
  }
  String? rollText;
  if (!roll.any((c) => c.unsure || c.isEmpty)) rollText = roll.map((c) => c.digit).join();

  double? value;
  if (!marks.any((c) => c.unsure) && !half.unsure) {
    if (marks.every((c) => c.isEmpty) && half.filled != true) {
      problems.add('নম্বরের কোনো বৃত্ত ভরাট নেই।');
    } else {
      value = (marks[0].digit ?? 0) * 100 + (marks[1].digit ?? 0) * 10 + (marks[2].digit ?? 0) +
          (half.filled == true ? 0.5 : 0);
    }
  }
  if (value != null && fullMarks != null && fullMarks > 0 && value > fullMarks) {
    problems.add('নম্বর ${_m(value)}, কিন্তু CQ পূর্ণমান ${_m(fullMarks)}। সারিগুলো দেখে ঠিক করুন।');
  }
  if (rollText != null && !allowDuplicate && takenRolls.contains(normalizeRoll(rollText))) {
    problems.add('রোল $rollText আগেই স্ক্যান হয়েছে।');
  }
  return CqResult(rollText, value, problems);
}
