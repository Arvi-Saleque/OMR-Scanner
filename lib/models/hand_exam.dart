/// Handwritten roll/marks mode: an exam is just a name, an optional full
/// mark and the stickers scanned for it. No student list is needed, so the
/// same sticker works on any answer script.
class HandExam {
  final String id;
  String title;

  /// Marks above this are held back on the review screen (null: no limit).
  int? fullMarks;
  final DateTime createdAt;
  final List<HandRecord> records;

  HandExam({required this.id, required this.title, this.fullMarks, DateTime? createdAt, List<HandRecord>? records})
      : createdAt = createdAt ?? DateTime.now(),
        records = records ?? [];

  Set<String> get rolls => {for (final r in records) r.roll};

  Map<String, dynamic> toJson() => {
        'id': id,
        'title': title,
        if (fullMarks != null) 'fullMarks': fullMarks,
        'createdAt': createdAt.toIso8601String(),
        'records': [for (final r in records) r.toJson()],
      };

  factory HandExam.fromJson(Map<String, dynamic> j) => HandExam(
        id: j['id'] as String,
        title: j['title'] as String? ?? '',
        fullMarks: j['fullMarks'] as int?,
        createdAt: DateTime.tryParse(j['createdAt'] as String? ?? ''),
        records: [for (final r in (j['records'] as List? ?? const [])) HandRecord.fromJson(r as Map<String, dynamic>)],
      );
}

/// One scanned sticker.
class HandRecord {
  final String id;
  String roll;
  int marks;
  final DateTime scannedAt;

  /// Boxes the teacher set by hand on the review screen (0: all read by
  /// the app). A record changed later from the list counts as edited too.
  int editedCells;

  /// The straightened sticker picture (PNG in app storage), if kept.
  final String? imagePath;

  HandRecord({
    required this.id,
    required this.roll,
    required this.marks,
    DateTime? scannedAt,
    this.editedCells = 0,
    this.imagePath,
  }) : scannedAt = scannedAt ?? DateTime.now();

  Map<String, dynamic> toJson() => {
        'id': id,
        'roll': roll,
        'marks': marks,
        'scannedAt': scannedAt.toIso8601String(),
        'editedCells': editedCells,
        if (imagePath != null) 'imagePath': imagePath,
      };

  factory HandRecord.fromJson(Map<String, dynamic> j) => HandRecord(
        id: j['id'] as String,
        roll: j['roll'] as String,
        marks: j['marks'] as int,
        scannedAt: DateTime.tryParse(j['scannedAt'] as String? ?? ''),
        editedCells: j['editedCells'] as int? ?? 0,
        imagePath: j['imagePath'] as String?,
      );
}

/// Sorts rolls as numbers ("9" before "10"); non-numbers last.
int compareRolls(String a, String b) {
  final x = int.tryParse(a), y = int.tryParse(b);
  if (x != null && y != null) return x.compareTo(y);
  if (x != null) return -1;
  if (y != null) return 1;
  return a.compareTo(b);
}
