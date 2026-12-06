import 'dart:math' as math;

import 'sheet_config.dart';

/// A point on the page, in millimetres from the top-left corner.
class Pt {
  final double x, y;
  const Pt(this.x, this.y);
  @override
  String toString() => 'Pt(${x.toStringAsFixed(2)}, ${y.toStringAsFixed(2)})';
}

/// A rectangle on the page, in millimetres.
class RectMm {
  final double x, y, w, h;
  const RectMm(this.x, this.y, this.w, this.h);
  double get cx => x + w / 2;
  double get cy => y + h / 2;
}

enum FieldKind { roll, subjectCode, setCode, question }

class Bubble {
  final Pt center;

  /// Digit (0-9) for roll / subject code, option index for set code and questions.
  final int value;

  /// Text printed lightly inside the bubble.
  final String label;

  const Bubble(this.center, this.value, this.label);
}

/// One decision on the sheet: one digit column of the roll number, the set
/// code, or one question. At most one bubble in a group should be filled.
class BubbleGroup {
  final FieldKind kind;

  /// Digit position (0 = leftmost) for roll / subject code, question index
  /// (0-based) for questions, 0 for the set code.
  final int index;
  final List<Bubble> bubbles;

  /// Index into [SheetLayout.timingMarks] of the mark on the same row as the
  /// bubbles, or null for vertical groups (digit columns).
  final int? timingMark;

  const BubbleGroup(this.kind, this.index, this.bubbles, {this.timingMark});
}

enum TextAlignMm { left, center, right }

class TextLabel {
  final String text;
  /// Left edge, centre or right edge of the text (per [align]), at its
  /// vertical middle.
  final Pt anchor;
  final double sizeMm;
  final bool bold;
  final TextAlignMm align;
  final double width;
  const TextLabel(this.text, this.anchor, this.sizeMm,
      {this.bold = false, this.align = TextAlignMm.left, this.width = 60});
}

/// The complete geometry of one answer sheet (A4 portrait, millimetres).
///
/// Both the PDF generator and the scanner are driven from this class.
class SheetLayout {
  static const double pageW = 210;
  static const double pageH = 297;

  static const double markerSize = 12;
  static const double markerInset = 6;

  static const double bubbleRadius = 2.1;
  static const double idColPitch = 6.0;
  static const double idRowPitch = 5.0;
  static const double qRowPitch = 6.0;
  static const double qOptionPitch = 6.6;
  static const double maxRowsPerColumn = 25;

  static const double timingMarkX = 9.5;
  static const double timingMarkW = 4.0;
  static const double timingMarkH = 1.6;

  final SheetConfig config;
  final List<RectMm> markers;
  final List<RectMm> timingMarks;
  final List<BubbleGroup> groups;
  final List<RectMm> frames;
  final List<TextLabel> labels;
  final RectMm qrRect;

  SheetLayout._(this.config, this.markers, this.timingMarks, this.groups,
      this.frames, this.labels, this.qrRect);

  /// Marker centres in the order top-left, top-right, bottom-right, bottom-left.
  List<Pt> get markerCenters => markers.map((r) => Pt(r.cx, r.cy)).toList();

  Iterable<BubbleGroup> groupsOf(FieldKind kind) =>
      groups.where((g) => g.kind == kind);

  factory SheetLayout(SheetConfig c) {
    const s = markerSize, i = markerInset;
    final markers = [
      const RectMm(i, i, s, s),
      const RectMm(pageW - i - s, i, s, s),
      const RectMm(pageW - i - s, pageH - i - s, s, s),
      const RectMm(i, pageH - i - s, s, s),
    ];

    final timing = <RectMm>[];
    int addTiming(double y) {
      timing.add(RectMm(timingMarkX, y - timingMarkH / 2, timingMarkW, timingMarkH));
      return timing.length - 1;
    }

    final groups = <BubbleGroup>[];
    final frames = <RectMm>[];
    final labels = <TextLabel>[];

    // ---- Header -------------------------------------------------------
    const headerCx = 95.0;
    labels.add(TextLabel(c.institution, const Pt(headerCx, 15), 5.0,
        bold: true, align: TextAlignMm.center, width: 140));
    labels.add(TextLabel(c.examTitle, const Pt(headerCx, 21.5), 3.8,
        bold: true, align: TextAlignMm.center, width: 140));
    final sub = [
      if (c.subject.isNotEmpty) 'বিষয়: ${c.subject}',
      if (c.className.isNotEmpty) 'শ্রেণি: ${c.className}',
      'প্রশ্ন: ${toBanglaNumber(c.questionCount)}',
    ].join('     ');
    labels.add(TextLabel(sub, const Pt(headerCx, 27), 3.2,
        align: TextAlignMm.center, width: 140));
    const qrRect = RectMm(172, 19, 22, 22);

    // Student info (handwritten, not scanned).
    frames.add(const RectMm(20, 32, 146, 13));
    labels.add(const TextLabel('শিক্ষার্থীর নাম:', Pt(23, 36), 3.2));
    labels.add(const TextLabel('শাখা:', Pt(23, 41.5), 3.2));
    labels.add(const TextLabel('স্বাক্ষর:', Pt(95, 41.5), 3.2));

    // ---- Identity block (roll, subject code, set code) -----------------
    const idTop = 50.0;
    const firstRowY = idTop + 10;
    final idRowY = [for (var r = 0; r < 10; r++) firstRowY + r * idRowPitch];
    for (var r = 0; r < 10; r++) {
      addTiming(idRowY[r]);
    }
    final idBottom = firstRowY + 9 * idRowPitch + 4;

    var x = 20.0;
    void digitSection(String title, FieldKind kind, int digits) {
      if (digits == 0) return;
      final w = math.max(digits * idColPitch + 6, 22.0);
      frames.add(RectMm(x, idTop, w, idBottom - idTop));
      labels.add(TextLabel(title, Pt(x + w / 2, idTop + 3.6), 3.0,
          bold: true, align: TextAlignMm.center, width: w));
      final x0 = x + (w - digits * idColPitch) / 2 + idColPitch / 2;
      for (var d = 0; d < digits; d++) {
        groups.add(BubbleGroup(kind, d, [
          for (var v = 0; v < 10; v++)
            Bubble(Pt(x0 + d * idColPitch, idRowY[v]), v, banglaDigits[v]),
        ]));
      }
      x += w + 4;
    }

    digitSection('রোল নম্বর', FieldKind.roll, c.rollDigits);
    digitSection('বিষয় কোড', FieldKind.subjectCode, c.subjectCodeDigits);
    if (c.setCount > 0) {
      const w = 22.0;
      frames.add(RectMm(x, idTop, w, idBottom - idTop));
      labels.add(TextLabel('সেট কোড', Pt(x + w / 2, idTop + 3.6), 3.0,
          bold: true, align: TextAlignMm.center, width: w));
      groups.add(BubbleGroup(FieldKind.setCode, 0, [
        for (var v = 0; v < c.setCount; v++)
          Bubble(Pt(x + w / 2, idRowY[v]), v, banglaOptions[v]),
      ]));
      x += w + 4;
    }

    // Instructions next to the identity block.
    final instrX = x + 2;
    const instr = [
      'নির্দেশনা:',
      '• শুধু কালো/নীল বলপেন ব্যবহার করো।',
      '• বৃত্ত সম্পূর্ণ ভরাট করো।',
      '• প্রতি প্রশ্নে একটি মাত্র বৃত্ত।',
      '• শিট ভাঁজ করবে না।',
    ];
    for (var k = 0; k < instr.length; k++) {
      labels.add(TextLabel(instr[k], Pt(instrX, idTop + 6 + k * 5.5), 3.0,
          bold: k == 0, width: 196 - instrX));
    }

    // ---- Questions ------------------------------------------------------
    final qTop = idBottom + 6;
    final cols = (c.questionCount / maxRowsPerColumn).ceil();
    final rows = (c.questionCount / cols).ceil();
    const qLeft = 20.0, qRight = 196.0;
    final colW = (qRight - qLeft) / cols;
    final optSpan = (c.optionCount - 1) * qOptionPitch;
    final firstQY = qTop + 9;
    final qRowTiming = <int>[];
    for (var r = 0; r < rows; r++) {
      qRowTiming.add(addTiming(firstQY + r * qRowPitch));
    }
    final qBottom = firstQY + (rows - 1) * qRowPitch + 5;
    frames.add(RectMm(qLeft, qTop, qRight - qLeft, qBottom - qTop));

    for (var col = 0; col < cols; col++) {
      // Number column 9mm wide, then the options, centred in the column.
      final blockW = 11 + optSpan + 2 * bubbleRadius;
      final bx = qLeft + col * colW + (colW - blockW) / 2;
      final opt0 = bx + 11 + bubbleRadius;
      for (var o = 0; o < c.optionCount; o++) {
        labels.add(TextLabel(banglaOptions[o], Pt(opt0 + o * qOptionPitch, qTop + 4), 3.0,
            bold: true, align: TextAlignMm.center, width: 6));
      }
      for (var r = 0; r < rows; r++) {
        final q = col * rows + r;
        if (q >= c.questionCount) break;
        final y = firstQY + r * qRowPitch;
        labels.add(TextLabel(toBanglaNumber(q + 1), Pt(opt0 - bubbleRadius - 1.2, y), 3.2,
            bold: true, align: TextAlignMm.right, width: 10));
        groups.add(BubbleGroup(
          FieldKind.question,
          q,
          [
            for (var o = 0; o < c.optionCount; o++)
              Bubble(Pt(opt0 + o * qOptionPitch, y), o, banglaOptions[o]),
          ],
          timingMark: qRowTiming[r],
        ));
      }
    }

    return SheetLayout._(c, markers, timing, groups, frames, labels, qrRect);
  }
}
