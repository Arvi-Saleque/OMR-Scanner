// How the checked page colours each answer against the set's key.
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:omr_scanner/core/paper/paper_scanner.dart';
import 'package:omr_scanner/core/scan/bubble_reader.dart' show GroupStatus;
import 'package:omr_scanner/ui/screens/paper_review_screen.dart';

QuestionReading read(GroupStatus st, List<int> marked, {List<int>? touched, int? guess}) =>
    QuestionReading(0, const [0, 0, 0, 0], marked, touched ?? marked, st, guess);

void main() {
  test('right answer: green', () {
    expect(bubbleColors(read(GroupStatus.ok, [2]), false, null, 2), [null, null, Colors.green, null]);
  });

  test('wrong answer: red, and the right one green', () {
    expect(bubbleColors(read(GroupStatus.ok, [0]), false, null, 3), [Colors.red, null, null, Colors.green]);
  });

  test('unclear, several or not filled: orange, no right or wrong yet', () {
    expect(bubbleColors(read(GroupStatus.multiple, [0, 1]), false, null, 1), [Colors.orange, Colors.orange, null, null]);
    expect(bubbleColors(read(GroupStatus.uncertain, [], touched: [3]), false, null, 3), [null, null, null, Colors.orange]);
  });

  test("the teacher's choice is coloured the same way", () {
    expect(bubbleColors(read(GroupStatus.multiple, [0, 1]), true, 1, 1), [null, Colors.green, null, null]);
    expect(bubbleColors(read(GroupStatus.multiple, [0, 1]), true, 0, 1), [Colors.red, Colors.green, null, null]);
    expect(bubbleColors(read(GroupStatus.multiple, [0, 1]), true, null, 1), [null, null, null, null]);
  });

  test('blank stays empty; no key answer keeps the mark plain', () {
    expect(bubbleColors(read(GroupStatus.blank, []), false, null, 2), [null, null, null, null]);
    expect(bubbleColors(read(GroupStatus.ok, [1]), false, null, -1), [null, Colors.green, null, null]);
  });
}
