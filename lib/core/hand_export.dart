import 'dart:typed_data';

import '../models/hand_exam.dart';
import 'xlsx_writer.dart';

String _time(DateTime t) {
  String two(int v) => v.toString().padLeft(2, '0');
  return '${t.year}-${two(t.month)}-${two(t.day)} ${two(t.hour)}:${two(t.minute)}';
}

/// The Excel file for a handwritten-marks exam: one row per roll, sorted by
/// roll. Roll is written as text so leading zeros stay.
Uint8List buildHandXlsx(HandExam exam) {
  final records = [...exam.records]..sort((a, b) => compareRolls(a.roll, b.roll));
  final counts = <String, int>{};
  for (final r in records) {
    counts[r.roll] = (counts[r.roll] ?? 0) + 1;
  }
  final rows = <List<Object?>>[
    ['ক্রম', 'রোল', 'নম্বর', 'স্ক্যানের সময়', 'হাতে ঠিক করা ঘর', 'মন্তব্য'],
    for (var i = 0; i < records.length; i++)
      [
        i + 1,
        records[i].roll,
        records[i].marks,
        _time(records[i].scannedAt),
        records[i].editedCells,
        [
          if ((counts[records[i].roll] ?? 0) > 1) 'একই রোল একাধিকবার',
          if (exam.fullMarks != null && records[i].marks > exam.fullMarks!) 'পূর্ণমানের বেশি',
        ].join(', '),
      ],
  ];
  return buildXlsx([
    XlsxSheet('নম্বর', rows, columnWidths: const [7, 12, 9, 18, 15, 24]),
  ]);
}

/// File-safe name for the exam's files.
String handFileName(HandExam exam) {
  final t = exam.title.replaceAll(RegExp(r'[\\/:*?"<>|\s]+'), '_').replaceAll(RegExp(r'_+'), '_');
  return 'নম্বর_${t.isEmpty ? exam.id : t}';
}
