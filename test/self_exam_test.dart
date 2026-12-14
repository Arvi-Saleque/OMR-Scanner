import 'package:flutter_test/flutter_test.dart';
import 'package:omr_scanner/core/grading.dart';
import 'package:omr_scanner/models/self_exam.dart';

void main() {
  group('self exam QR', () {
    test('reads the site and exam id the website prints', () {
      // Same link as the website's selfExamUrl in src/lib/practice/self-exam.ts.
      final qr = parseSelfExamQr('https://shifatstale.com/student/self-exams/00000000-0000-4000-8000-000000000007')!;
      expect(qr.site, 'https://shifatstale.com');
      expect(qr.id, '00000000-0000-4000-8000-000000000007');
    });

    test('refuses other QR codes', () {
      for (final raw in [
        null,
        '',
        'omrscanner://pair?site=https%3A%2F%2Fa.b&code=ABCD2345',
        'http://shifatstale.com/student/self-exams/00000000-0000-4000-8000-000000000007',
        'https://shifatstale.com/student/practice/00000000-0000-4000-8000-000000000007',
        'https://shifatstale.com/student/self-exams/not-an-id',
        'https://shifatstale.com/student/self-exams/00000000-0000-4000-8000-000000000007/attempts/x',
      ]) {
        expect(parseSelfExamQr(raw), isNull, reason: raw);
      }
    });
  });

  test('answers go to the website as 0-3, -1 blank, -2 more than one', () {
    expect(answersForApi([0, 3, null, invalidAnswer]), [0, 3, apiBlank, apiMultiple]);
  });

  test('scores and answers read in Bangla', () {
    expect(bnScore(7.5), '৭.৫');
    expect(bnScore(10), '১০');
    expect(bnScore(-1.25), '-১.২৫');
    expect(bnAnswer(1), 'খ');
    expect(bnAnswer(apiBlank), 'খালি');
    expect(bnAnswer(apiMultiple), 'একাধিক');
  });

  test('a self exam from the website gives the sheet the scanner reads', () {
    final exam = SelfExam.fromJson({
      'id': 'x1',
      'title': 'ভেক্টর',
      'questionCount': 30,
      'marksPerQuestion': 1,
      'negativeMarks': 0.25,
      'maxAttempts': 2,
      'open': true,
      'attempts': [
        {'id': 'a1', 'attemptNo': 1, 'score': 20.5, 'total': 30, 'correct': 22, 'wrong': 6, 'blank': 2, 'submittedAt': '2026-12-14T10:00:00Z'},
      ],
      'best': 20.5,
      'sheet': {'layoutVersion': 1, 'questionCount': 30, 'optionCount': 4, 'rollDigits': 3, 'subjectCodeDigits': 0, 'setCount': 0},
    });
    expect(exam.readable, isTrue);
    expect(exam.attemptsLeft, isTrue);
    final c = exam.sheetConfig;
    expect(c.questionCount, 30);
    expect(c.rollDigits, 3);
    expect(c.setCount, 0);
    expect(c.subjectCodeDigits, 0);
    final again = SelfExam.fromJson(exam.toJson());
    expect(again.attempts.single.score, 20.5);
    expect(again.sheetConfig.toQrPayload(), c.toQrPayload());
    expect(SelfExam.fromJson({...exam.toJson(), 'sheet': {'layoutVersion': 2, 'questionCount': 30}}).readable, isFalse);
  });

  test('a marked sheet lists every question with its right answer', () {
    final r = SelfResult.fromJson({
      'attempt': {'id': 'a1', 'attemptNo': 2, 'score': 1.5, 'total': 3, 'correct': 2, 'wrong': 1, 'blank': 0},
      'items': [
        {'no': 1, 'given': 0, 'correct': 0, 'status': 'RIGHT'},
        {'no': 2, 'given': -2, 'correct': 1, 'status': 'MULTIPLE'},
        {'no': 3, 'given': 2, 'correct': -1, 'status': 'NO_KEY'},
      ],
      'webUrl': 'https://shifatstale.com/student/self-exams/x1/attempts/a1',
    }, examTitle: 'ভেক্টর');
    expect(r.examTitle, 'ভেক্টর');
    expect(r.attempt.attemptNo, 2);
    expect(r.items.map((i) => i.status), [SelfItemStatus.right, SelfItemStatus.multiple, SelfItemStatus.noKey]);
  });
}
