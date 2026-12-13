import '../core/cq/cq_strip_layout.dart';
import 'site_exam.dart' show SiteScanState;

/// An exam with CQ strips on the Shifat's Tale website, as its API sends it
/// (GET /api/omr/v1/cq-exams). Kept on the phone so scanning works offline.
class SiteCqExam {
  final String id;

  /// The number in the strip's code cells (set 0), also put on the exam's
  /// handwritten stickers (set 1).
  final int stripCode;
  final String name;
  final String batchName;
  final String? subject;
  final DateTime? examDate;
  final double totalMarks;

  /// Full marks of the written (CQ) part: marks above it are held back.
  final double cqFullMarks;
  final int rollDigits;
  final bool scanningOpen;
  final int layoutVersion;
  final CqStripLayout layout;

  const SiteCqExam({
    required this.id,
    required this.stripCode,
    required this.name,
    required this.batchName,
    required this.subject,
    required this.examDate,
    required this.totalMarks,
    required this.cqFullMarks,
    required this.rollDigits,
    required this.scanningOpen,
    required this.layoutVersion,
    required this.layout,
  });

  /// Strips of a layout this app reads (newer ones need a newer app).
  bool get readable => layout.version == 1;

  factory SiteCqExam.fromJson(Map<String, dynamic> j) {
    final batch = j['batch'];
    return SiteCqExam(
      id: j['id'] as String,
      stripCode: (j['stripCode'] as num).toInt(),
      name: j['name'] as String? ?? '',
      batchName: batch is Map ? (batch['name'] as String? ?? '') : (j['batchName'] as String? ?? ''),
      subject: j['subject'] as String?,
      examDate: DateTime.tryParse(j['examDate'] as String? ?? ''),
      totalMarks: (j['totalMarks'] as num?)?.toDouble() ?? 0,
      cqFullMarks: (j['cqFullMarks'] as num?)?.toDouble() ?? 0,
      rollDigits: (j['rollDigits'] as num?)?.toInt() ?? 6,
      scanningOpen: j['scanningOpen'] as bool? ?? false,
      layoutVersion: (j['layoutVersion'] as num?)?.toInt() ?? 1,
      layout: CqStripLayout.fromJson(j['layout'] as Map<String, dynamic>),
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'stripCode': stripCode,
        'name': name,
        'batchName': batchName,
        'subject': subject,
        'examDate': examDate?.toIso8601String(),
        'totalMarks': totalMarks,
        'cqFullMarks': cqFullMarks,
        'rollDigits': rollDigits,
        'scanningOpen': scanningOpen,
        'layoutVersion': layoutVersion,
        'layout': layout.json,
      };
}

/// Where the marks of a CQ scan were read from.
enum CqSource { strip, sticker }

/// One scanned CQ answer script waiting to go to the website, or already sent
/// (POST /api/omr/v1/cq-scans).
class SiteCqScan {
  final String clientScanId;
  final String examId;

  /// The code read from the strip or sticker; null for a plain sticker (the
  /// teacher picked the exam).
  final int? stripCode;
  final String roll;
  final double marks;
  final int reviewedCount;
  final DateTime scannedAt;
  final CqSource source;

  SiteScanState state;
  String? status;
  String? reason;
  String? studentName;
  double? score;
  double? maxScore;
  String? error;

  SiteCqScan({
    required this.clientScanId,
    required this.examId,
    required this.stripCode,
    required this.roll,
    required this.marks,
    required this.reviewedCount,
    required this.scannedAt,
    required this.source,
    this.state = SiteScanState.pending,
    this.status,
    this.reason,
    this.studentName,
    this.score,
    this.maxScore,
    this.error,
  });

  Map<String, dynamic> toApi() => {
        'clientScanId': clientScanId,
        'examId': examId,
        if (stripCode != null) 'stripCode': stripCode,
        'roll': roll,
        'marks': marks,
        'reviewedCount': reviewedCount,
        'scannedAt': scannedAt.toUtc().toIso8601String(),
      };

  Map<String, dynamic> toJson() => {
        ...toApi(),
        'stripCode': stripCode,
        'source': source.name,
        'state': state.name,
        'status': status,
        'reason': reason,
        'studentName': studentName,
        'score': score,
        'maxScore': maxScore,
        'error': error,
      };

  factory SiteCqScan.fromJson(Map<String, dynamic> j) => SiteCqScan(
        clientScanId: j['clientScanId'] as String,
        examId: j['examId'] as String,
        stripCode: (j['stripCode'] as num?)?.toInt(),
        roll: j['roll'] as String,
        marks: (j['marks'] as num).toDouble(),
        reviewedCount: j['reviewedCount'] as int? ?? 0,
        scannedAt: DateTime.tryParse(j['scannedAt'] as String? ?? '') ?? DateTime.now(),
        source: CqSource.values.firstWhere((s) => s.name == j['source'], orElse: () => CqSource.strip),
        state: SiteScanState.values.firstWhere((s) => s.name == j['state'], orElse: () => SiteScanState.pending),
        status: j['status'] as String?,
        reason: j['reason'] as String?,
        studentName: j['studentName'] as String?,
        score: (j['score'] as num?)?.toDouble(),
        maxScore: (j['maxScore'] as num?)?.toDouble(),
        error: j['error'] as String?,
      );

  void applyOutcome(Map<String, dynamic> o) {
    if (o['ok'] == true) {
      state = SiteScanState.sent;
      status = o['status'] as String?;
      reason = o['reason'] as String?;
      studentName = o['studentName'] as String?;
      score = (o['score'] as num?)?.toDouble();
      maxScore = (o['maxScore'] as num?)?.toDouble();
      error = null;
    } else if (o['error'] == 'SERVER_ERROR') {
      state = SiteScanState.pending;
    } else {
      state = SiteScanState.refused;
      error = o['message'] as String? ?? o['error'] as String?;
    }
  }

  String get statusText {
    switch (state) {
      case SiteScanState.pending:
        return 'পাঠানো বাকি';
      case SiteScanState.refused:
        return 'ওয়েবসাইট নেয়নি: ${error ?? ''}';
      case SiteScanState.sent:
        break;
    }
    switch (status) {
      case 'APPLIED':
        return 'রেজাল্টে উঠেছে${studentName == null ? '' : ': $studentName'}';
      case 'UNMATCHED':
        return reason == 'AMBIGUOUS_ROLL'
            ? 'এই রোল দুজনের, ওয়েবসাইটে ছাত্র বেছে দিন'
            : 'এই রোলে ব্যাচে কেউ নেই, ওয়েবসাইটে ঠিক করুন';
      case 'HELD':
        switch (reason) {
          case 'OVER_CQ_FULL':
            return 'নম্বর CQ পূর্ণমানের বেশি, ওয়েবসাইটে দেখে নিন';
          case 'RESULTS_PUBLISHED':
            return 'রেজাল্ট প্রকাশিত, নম্বর বদলায়নি';
          case 'NEWER_SCAN_EXISTS':
          case 'REPLACED_BY_NEWER_SCAN':
            return 'এই ছাত্রের নতুন স্ক্যান আছে';
          default:
            return 'ওয়েবসাইটে দেখে নিন';
        }
      case 'DISCARDED':
        return 'ওয়েবসাইটে বাদ দেওয়া হয়েছে';
      default:
        return 'পাঠানো হয়েছে';
    }
  }

  bool get needsAttention =>
      state == SiteScanState.refused || (state == SiteScanState.sent && status != 'APPLIED');
}

/// "12.5" / "12" for marks.
String formatMarks(double m) => m == m.roundToDouble() ? m.round().toString() : m.toStringAsFixed(1);
