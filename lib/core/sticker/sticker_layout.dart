/// The handwritten roll / marks sticker: a 99 x 38 mm label that goes on any
/// answer script (or is printed straight onto one). The student writes the
/// roll in six boxes, the examiner writes the marks in three, one English
/// digit per box. The app reads both from a photo.
///
///   ┌■ ▪▪▪▪▪▪▪▪ code strip ▪▪▪▪▪▪▪▪ ■┐
///   │ রোল                       title │
///   │ [ ][ ][ ][ ][ ][ ]   hint        │
///   │ প্রাপ্ত নম্বর                     │
///   │ [ ][ ][ ]      পরীক্ষকের সই ____ │
///   └■                              ■┘
///
/// 99 x 38 mm is the size of the common A4 label sheets with 14 labels
/// (2 x 7), so stickers can be printed on label paper or on plain paper and
/// cut out. The same geometry is printed by the Shifat's Tale website
/// (`src/lib/omr/sticker-layout.ts`); change both together and bump
/// [stickerLayoutVersion].
///
/// The code strip is the same 32-cell strip as the question paper's and the
/// CQ strip's (`code_strip.dart`):
/// * set 1 + an exam's CQ strip code = a Shifat's Tale exam (marks go there);
/// * set 3 + code 0xFFFFF = a plain sticker that belongs to no exam (the app's
///   own Excel mode reads any sticker).
library;

import '../paper/code_strip.dart';
import '../paper/paper_layout.dart' show StripLayout;
import '../sheet_layout.dart';

const stickerLayoutVersion = 1;

/// Strip set index of a sticker made for a Shifat's Tale exam.
const stickerExamSet = 1;

/// Strip code and set of a plain sticker (no exam).
const plainStickerCode = 0xFFFFF;
const plainStickerSet = 3;

const stickerRollBoxes = 6;
const stickerMarksBoxes = 3;

/// Whether a strip read from a sticker is a plain one.
bool isPlainSticker(StripCode c) => c.examCode == plainStickerCode && c.setIndex == plainStickerSet;

abstract final class StickerLayout {
  static const w = 99.0;
  static const h = 38.0;
  static const markerSize = 5.0;
  static const markerInset = 2.0;

  /// Printed box outline width and grey (0 = black, 255 = white). Boxes are
  /// light so the pen is clearly darker than the print.
  static const boxLine = 0.3;
  static const boxGrey = 0xB4;

  static const boxW = 8.4;
  static const boxH = 10.0;
  static const boxPitch = 9.8;
  static const boxX0 = 8.5;
  static const rollY = 10.2;
  static const marksY = 23.6;

  /// Corner squares: top-left, top-right, bottom-right, bottom-left.
  static const markerRects = [
    RectMm(markerInset, markerInset, markerSize, markerSize),
    RectMm(w - markerInset - markerSize, markerInset, markerSize, markerSize),
    RectMm(w - markerInset - markerSize, h - markerInset - markerSize, markerSize, markerSize),
    RectMm(markerInset, h - markerInset - markerSize, markerSize, markerSize),
  ];

  static final markers = [for (final r in markerRects) Pt(r.cx, r.cy)];

  /// The code strip between the top corner squares, on their centre line.
  static const strip = StripLayout(
    cells: 32,
    x0: w / 2 - 15.5 * 2.4,
    y: markerInset + markerSize / 2,
    pitch: 2.4,
    cell: 1.9,
  );

  static final roll = [
    for (var i = 0; i < stickerRollBoxes; i++) RectMm(boxX0 + i * boxPitch, rollY, boxW, boxH),
  ];

  static final marks = [
    for (var i = 0; i < stickerMarksBoxes; i++) RectMm(boxX0 + i * boxPitch, marksY, boxW, boxH),
  ];

  /// How far outside its printed box a digit is still read (a written digit
  /// often runs over the line). Less than half the gap to the next box.
  static const readGrow = 1.0;

  /// Examiner's signature line [x1, y, x2].
  static const signLine = (40.0, 32.4, 89.0);

  /// Printed labels. [title] is the exam's name on a Shifat's Tale sticker.
  static List<TextLabel> labels({String title = ''}) => [
        const TextLabel('রোল', Pt(boxX0, 8.6), 2.2, bold: true),
        TextLabel(title.isEmpty ? 'OMR · হাতে লেখা' : title, const Pt(90.5, 8.6), 2.2,
            align: TextAlignMm.right, width: 40),
        const TextLabel('ইংরেজি অঙ্কে লিখুন', Pt(68.5, 12.6), 2.0),
        const TextLabel('এক ঘরে একটা অঙ্ক', Pt(68.5, 15.6), 2.0),
        const TextLabel('0 1 2 3 4 5 6 7 8 9', Pt(68.5, 18.8), 2.2),
        const TextLabel('প্রাপ্ত নম্বর', Pt(boxX0, 22.0), 2.2, bold: true),
        const TextLabel('পরীক্ষকের সই', Pt(40, 27.6), 2.2),
      ];

  /// Strip bits for a sticker: an exam's code, or the plain sticker's.
  static List<int> stripFor(int? examCode) =>
      examCode == null ? stripBits(plainStickerCode, plainStickerSet) : stripBits(examCode, stickerExamSet);
}

/// A4 page of 14 stickers, placed like the common 2 x 7 label sheets
/// (99.1 x 38.1 mm labels, 4.65 mm side and 15.15 mm top margin, 2.5 mm
/// between the columns), so the same PDF prints on label paper or plain paper.
abstract final class StickerSheet {
  static const pageW = 210.0;
  static const pageH = 297.0;
  static const cols = 2;
  static const rows = 7;
  static const perPage = cols * rows;
  static const left = 4.65;
  static const top = 15.15;
  static const colPitch = 99.1 + 2.5;
  static const rowPitch = 38.1;

  /// Top-left corner of the k-th sticker on a page (k = 0..13, row by row).
  static Pt origin(int k) => Pt(left + (k % cols) * colPitch, top + (k ~/ cols) * rowPitch);
}
