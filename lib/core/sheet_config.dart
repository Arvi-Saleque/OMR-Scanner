/// Everything needed to print an answer sheet and to read it back.
///
/// The same [SheetConfig] always produces the same [SheetLayout], so the
/// printed sheet and the scanner can never disagree about bubble positions.
class SheetConfig {
  /// Bump this when the geometry in sheet_layout.dart changes, so old printed
  /// sheets can still be read with the layout they were printed with.
  static const int layoutVersion = 1;

  static const int maxQuestions = 100;

  final String examId;
  final String institution;
  final String examTitle;
  final String subject;
  final String className;

  final int questionCount;
  final int optionCount;
  final int rollDigits;
  final int subjectCodeDigits;

  /// Number of question sets (ক খ গ ঘ). 0 means no set code on the sheet.
  final int setCount;

  const SheetConfig({
    required this.examId,
    this.institution = '',
    this.examTitle = '',
    this.subject = '',
    this.className = '',
    required this.questionCount,
    this.optionCount = 4,
    this.rollDigits = 6,
    this.subjectCodeDigits = 3,
    this.setCount = 4,
  })  : assert(questionCount >= 1 && questionCount <= maxQuestions),
        assert(optionCount >= 2 && optionCount <= 5),
        assert(rollDigits >= 1 && rollDigits <= 10),
        assert(subjectCodeDigits >= 0 && subjectCodeDigits <= 4),
        assert(setCount >= 0 && setCount <= 4);

  Map<String, dynamic> toJson() => {
        'examId': examId,
        'institution': institution,
        'examTitle': examTitle,
        'subject': subject,
        'className': className,
        'questionCount': questionCount,
        'optionCount': optionCount,
        'rollDigits': rollDigits,
        'subjectCodeDigits': subjectCodeDigits,
        'setCount': setCount,
      };

  factory SheetConfig.fromJson(Map<String, dynamic> j) => SheetConfig(
        examId: j['examId'] as String,
        institution: j['institution'] as String? ?? '',
        examTitle: j['examTitle'] as String? ?? '',
        subject: j['subject'] as String? ?? '',
        className: j['className'] as String? ?? '',
        questionCount: j['questionCount'] as int,
        optionCount: j['optionCount'] as int? ?? 4,
        rollDigits: j['rollDigits'] as int? ?? 6,
        subjectCodeDigits: j['subjectCodeDigits'] as int? ?? 3,
        setCount: j['setCount'] as int? ?? 4,
      );

  /// Compact payload printed in the sheet's QR code.
  String toQrPayload() => [
        'OMR$layoutVersion',
        examId,
        questionCount,
        optionCount,
        rollDigits,
        subjectCodeDigits,
        setCount,
      ].join(';');

  /// Rebuilds the geometry-relevant part of a config from a QR payload.
  static SheetConfig? fromQrPayload(String payload) {
    final p = payload.split(';');
    if (p.length != 7 || p[0] != 'OMR$layoutVersion') return null;
    final n = p.skip(2).map(int.tryParse).toList();
    if (n.any((v) => v == null)) return null;
    return SheetConfig(
      examId: p[1],
      questionCount: n[0]!,
      optionCount: n[1]!,
      rollDigits: n[2]!,
      subjectCodeDigits: n[3]!,
      setCount: n[4]!,
    );
  }
}

const List<String> banglaOptions = ['ক', 'খ', 'গ', 'ঘ', 'ঙ'];
const List<String> banglaDigits = ['০', '১', '২', '৩', '৪', '৫', '৬', '৭', '৮', '৯'];

String toBanglaNumber(int n) =>
    n.toString().split('').map((c) => banglaDigits[int.parse(c)]).join();
