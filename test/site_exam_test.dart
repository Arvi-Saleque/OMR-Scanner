import 'package:flutter_test/flutter_test.dart';
import 'package:omr_scanner/core/grading.dart';
import 'package:omr_scanner/core/sheet_layout.dart';
import 'package:omr_scanner/models/site_exam.dart';
import 'package:omr_scanner/services/site_state.dart';

/// An exam as the website's GET /api/omr/v1/exams sends it.
Map<String, dynamic> siteJson({int sets = 2, int rollDigits = 3, int questions = 40}) => {
      'id': '0b7b1c1e-2f6f-4c55-9f0e-1d6a2b3c4d5e',
      'sheetCode': 'K7QM3X',
      'name': 'Weekly MCQ',
      'batch': {'id': 'b1', 'name': 'HSC 2027', 'code': 'H27'},
      'subject': 'Physics',
      'examDate': '2026-12-20',
      'totalMarks': 40,
      'questionCount': questions,
      'optionCount': 4,
      'setCount': sets,
      'rollDigits': rollDigits,
      'marksPerQuestion': 1,
      'negativeMarks': 0.25,
      'answerKeys': [
        for (var s = 0; s < sets; s++) [for (var q = 0; q < questions; q++) q == 0 ? null : (q + s) % 4],
      ],
      'scanningOpen': true,
      'layoutVersion': 1,
      'updatedAt': '2026-12-11T06:00:00Z',
    };

void main() {
  test('website exam becomes the sheet the website prints', () {
    final e = SiteExam.fromJson(siteJson(sets: 4));
    final c = e.sheetConfig;
    expect(c.subjectCodeDigits, 0);
    expect(c.setCount, 4);
    expect(c.rollDigits, 3);
    expect(c.examId, 'K7QM3X');
    expect(e.readable, isTrue);
    expect(SiteExam.fromJson(siteJson(sets: 1)).sheetConfig.setCount, 0);
  });

  test('layout matches the numbers the website was tested with', () {
    // Same expectations as Shifats-Tale's tests/omr-bridge.test.ts.
    final l = SheetLayout(SiteExam.fromJson(siteJson(sets: 4)).sheetConfig);
    final roll = l.groupsOf(FieldKind.roll).toList();
    expect(roll.length, 3);
    expect(roll[0].bubbles[0].center.x, closeTo(26, 1e-9));
    expect(roll[0].bubbles[0].center.y, closeTo(60, 1e-9));
    expect(roll[2].bubbles[9].center.x, closeTo(38, 1e-9));
    expect(roll[2].bubbles[9].center.y, closeTo(105, 1e-9));
    final set = l.groupsOf(FieldKind.setCode).single;
    expect(set.bubbles[3].center.x, closeTo(59, 1e-9));
    expect(set.bubbles[3].center.y, closeTo(75, 1e-9));
    expect(l.groupsOf(FieldKind.subjectCode), isEmpty);
    final qs = l.groupsOf(FieldKind.question).toList();
    final q0 = qs.firstWhere((g) => g.index == 0);
    final q20 = qs.firstWhere((g) => g.index == 20);
    expect(q0.bubbles[0].center.x, closeTo(59.6, 1e-9));
    expect(q0.bubbles[0].center.y, closeTo(124, 1e-9));
    expect(q20.bubbles[0].center.x, closeTo(147.6, 1e-9));
    expect(l.timingMarks.length, 30);
  });

  test('marks like the website: uncounted questions are skipped', () {
    final e = SiteExam.fromJson(siteJson(sets: 2, questions: 5));
    // set 0 key: [null, 1, 2, 3, 0]
    final g = e.grade(0, [2, 1, 3, null, invalidAnswer])!;
    expect(g.correct, 1);
    expect(g.wrong, 1);
    expect(g.score, closeTo(0.75, 1e-9));
    expect(g.maxScore, 4);
    expect(e.grade(null, [0, 0, 0, 0, 0]), isNull);
    final one = SiteExam.fromJson(siteJson(sets: 1, questions: 5));
    expect(one.grade(null, [0, 1, 2, 3, 0])!.correct, 4);
  });

  test('scan round-trips and reads the website reply', () {
    final s = SiteScan(
      clientScanId: SiteState.newScanId(),
      examId: 'x',
      roll: '002',
      setIndex: 1,
      answers: [0, null, invalidAnswer],
      reviewedCount: 1,
      scannedAt: DateTime.utc(2026, 12, 11, 6),
    );
    expect(s.clientScanId, matches(RegExp(r'^[0-9a-f]{24}$')));
    expect(s.toApi()['scannedAt'], '2026-12-11T06:00:00.000Z');
    final back = SiteScan.fromJson(s.toJson());
    expect(back.answers, [0, null, invalidAnswer]);
    expect(back.state, SiteScanState.pending);

    s.applyOutcome({'clientScanId': s.clientScanId, 'ok': true, 'status': 'APPLIED', 'studentName': 'Rafi', 'score': 3});
    expect(s.state, SiteScanState.sent);
    expect(s.needsAttention, isFalse);
    s.applyOutcome({'ok': false, 'error': 'SERVER_ERROR'});
    expect(s.state, SiteScanState.pending);
    s.applyOutcome({'ok': false, 'error': 'SCANNING_CLOSED', 'message': 'closed'});
    expect(s.state, SiteScanState.refused);
    expect(s.needsAttention, isTrue);
  });

  test('website address must be https', () {
    expect(SiteState.normalizeUrl('shifatstale.com/'), 'https://shifatstale.com');
    expect(SiteState.normalizeUrl(' https://a.example.com/teacher/omr '), 'https://a.example.com');
    expect(SiteState.normalizeUrl('http://a.example.com'), isNull);
    expect(SiteState.normalizeUrl(''), isNull);
  });
}
