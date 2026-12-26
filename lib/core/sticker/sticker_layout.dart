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

/// The layout this app prints. Stickers of every earlier layout still scan.
const stickerLayoutVersion = 2;

/// Strip set index of a sticker made for a Shifat's Tale exam.
const stickerExamSet = 1;

/// Strip code and set of a plain sticker (no exam).
const plainStickerCode = 0xFFFFF;
const plainStickerSet = 3;

const stickerRollBoxes = 6;
const stickerMarksBoxes = 3;

/// Strip set index of the small (layout 2) sticker, for an exam or plain.
const stickerV2Set = 2;

/// Whether a strip read from a sticker is a plain one (either layout).
bool isPlainSticker(StripCode c) =>
    c.examCode == plainStickerCode && (c.setIndex == plainStickerSet || c.setIndex == stickerV2Set);

/// Whether a sticker's strip belongs to the exam whose CQ strip code is [examCode].
bool isStickerOfExam(StripCode c, int examCode) =>
    c.examCode == examCode && (c.setIndex == stickerExamSet || c.setIndex == stickerV2Set);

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


/// What the scanner needs of one sticker layout: where the corner squares,
/// the code strip and the boxes are (mm from the sticker's top-left corner).
class StickerGeometry {
  final int version;
  final double w, h;
  final List<RectMm> markerRects;
  final StripLayout strip;

  /// Every roll box the layout can hold, left to right. A small sticker
  /// prints only the last few (the exam's roll length); the rest read empty.
  final List<RectMm> roll;

  /// The marks digit boxes, left to right.
  final List<RectMm> marks;

  /// The "½" tick box after the marks (null: whole marks only).
  final RectMm? half;

  final double readGrow;

  /// Strip set indexes a sticker of this layout carries.
  final Set<int> sets;

  const StickerGeometry({
    required this.version,
    required this.w,
    required this.h,
    required this.markerRects,
    required this.strip,
    required this.roll,
    required this.marks,
    required this.half,
    required this.readGrow,
    required this.sets,
  });

  List<Pt> get markers => [for (final r in markerRects) Pt(r.cx, r.cy)];
}

/// The 99 x 38 mm sticker (layout 1): still read from stickers printed before.
final stickerV1 = StickerGeometry(
  version: 1,
  w: StickerLayout.w,
  h: StickerLayout.h,
  markerRects: StickerLayout.markerRects,
  strip: StickerLayout.strip,
  roll: StickerLayout.roll,
  marks: StickerLayout.marks,
  half: null,
  readGrow: StickerLayout.readGrow,
  sets: const {stickerExamSet, plainStickerSet},
);

/// The small sticker (layout 2), 62 x 26 mm, 30 to an A4 page: roll boxes and
/// marks boxes on one line, smaller corner squares and code strip.
///
///   ┌■ ▪▪▪▪▪▪▪ code strip ▪▪▪▪▪▪▪ ■┐
///   │      রোল: ID-র শেষ ৩ অঙ্ক   নম্বর  ½ │
///   │         [ ][ ][ ]      [ ][ ] [ ]│
///   │ পরীক্ষকের সই ______  ইংরেজি অঙ্কে │
///   └■           exam name            ■┘
///
/// The six roll places are fixed; a sticker for an exam whose roll is three
/// digits prints only the last three boxes (the others read as empty, which
/// [readField] takes as leading blanks). The marks are two digit boxes and a
/// "½" box the examiner ticks for half a mark. The same geometry is printed
/// by the websites (`src/lib/omr/sticker-layout.ts`); change both together.
abstract final class StickerLayoutV2 {
  static const w = 62.0;
  static const h = 26.0;
  static const markerSize = 3.5;
  static const markerInset = 1.5;

  static const boxW = 5.6;
  static const boxH = 8.0;
  static const boxPitch = 6.6;
  static const rollX0 = 1.6;
  static const boxY = 7.8;
  static const marksX0 = 42.2;
  static const halfSize = 4.4;
  static const halfX = 55.6;
  static const rollPlaces = 6;
  static const marksBoxes = 2;

  static const markerRects = [
    RectMm(markerInset, markerInset, markerSize, markerSize),
    RectMm(w - markerInset - markerSize, markerInset, markerSize, markerSize),
    RectMm(w - markerInset - markerSize, h - markerInset - markerSize, markerSize, markerSize),
    RectMm(markerInset, h - markerInset - markerSize, markerSize, markerSize),
  ];

  static const strip = StripLayout(
    cells: 32,
    x0: w / 2 - 15.5 * 1.5,
    y: markerInset + markerSize / 2,
    pitch: 1.5,
    cell: 1.2,
  );

  static final roll = [for (var i = 0; i < rollPlaces; i++) RectMm(rollX0 + i * boxPitch, boxY, boxW, boxH)];

  static final marks = [for (var i = 0; i < marksBoxes; i++) RectMm(marksX0 + i * boxPitch, boxY, boxW, boxH)];

  static const half = RectMm(halfX, boxY + (boxH - halfSize) / 2, halfSize, halfSize);

  /// Less than the 1 mm gap between boxes, so a digit is not read twice.
  static const readGrow = 0.7;

  static const signLine = (17.5, 19.0, 35.0);

  /// Roll boxes printed for a roll of [digits] digits (the last ones).
  static List<RectMm> printedRoll(int digits) => roll.sublist(rollPlaces - digits.clamp(1, rollPlaces));

  /// "ID-র শেষ ৩ অঙ্ক" for a roll of [digits] digits taken from the end of the
  /// student ID; just "রোল" when the roll is the whole ID or not known.
  static String rollHint(int? digits) =>
      digits == null || digits >= rollPlaces ? 'রোল' : 'রোল: ID-র শেষ ${_bn(digits)} অঙ্ক';

  static List<TextLabel> labels({String title = '', int? rollDigits}) {
    final first = printedRoll(rollDigits ?? rollPlaces).first;
    return [
      TextLabel(rollHint(rollDigits), Pt(first.x, 6.5), 1.8, bold: true, width: 40),
      const TextLabel('নম্বর', Pt(marksX0, 6.5), 1.8, bold: true, width: 12),
      const TextLabel('½', Pt(halfX + halfSize / 2, 6.5), 2.0, bold: true, align: TextAlignMm.center, width: 6),
      const TextLabel('পরীক্ষকের সই', Pt(rollX0, 18.4), 1.8, width: 16),
      const TextLabel('ইংরেজি অঙ্কে লিখুন', Pt(w - 1.6, 18.4), 1.8, align: TextAlignMm.right, width: 22),
      TextLabel(
        title.isEmpty ? 'OMR · হাতে লেখা' : title,
        const Pt(w / 2, h - markerInset - markerSize / 2),
        1.9,
        align: TextAlignMm.center,
        width: 48,
      ),
    ];
  }

  /// Strip bits: an exam's code, or the plain sticker's.
  static List<int> stripFor(int? examCode) => stripBits(examCode ?? plainStickerCode, stickerV2Set);
}

String _bn(int n) => n.toString().split('').map((c) => '০১২৩৪৫৬৭৮৯'[int.parse(c)]).join();

final stickerV2 = StickerGeometry(
  version: 2,
  w: StickerLayoutV2.w,
  h: StickerLayoutV2.h,
  markerRects: StickerLayoutV2.markerRects,
  strip: StickerLayoutV2.strip,
  roll: StickerLayoutV2.roll,
  marks: StickerLayoutV2.marks,
  half: StickerLayoutV2.half,
  readGrow: StickerLayoutV2.readGrow,
  sets: const {stickerV2Set},
);

/// Every layout the scanner knows, newest first.
final stickerGeometries = [stickerV2, stickerV1];

/// A4 page of 30 small stickers, 3 across and 10 down, 4 mm between the
/// columns and 2 mm between the rows, for plain paper and scissors.
abstract final class StickerSheetV2 {
  static const pageW = 210.0;
  static const pageH = 297.0;
  static const cols = 3;
  static const rows = 10;
  static const perPage = cols * rows;
  static const colPitch = StickerLayoutV2.w + 4;
  static const rowPitch = StickerLayoutV2.h + 2;
  static const left = (pageW - cols * StickerLayoutV2.w - (cols - 1) * 4) / 2;
  static const top = (pageH - rows * StickerLayoutV2.h - (rows - 1) * 2) / 2;

  static Pt origin(int k) => Pt(left + (k % cols) * colPitch, top + (k ~/ cols) * rowPitch);
}
