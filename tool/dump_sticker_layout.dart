// Prints the sticker geometry (mm) as JSON for tool/synth/gen_sticker_photos.py.
//   dart run tool/dump_sticker_layout.dart [examCode] > sticker.json        (layout 1, 99 x 38 mm)
//   dart run tool/dump_sticker_layout.dart v2 [rollDigits] [examCode] > sticker.json   (layout 2, 62 x 26 mm)
import 'dart:convert';
import 'dart:io';

import 'package:omr_scanner/core/sheet_layout.dart';
import 'package:omr_scanner/core/sticker/sticker_layout.dart';

List<double> r(RectMm b) => [b.x, b.y, b.w, b.h];

List<double> textBox(TextLabel l) {
  final w = l.text.length * l.sizeMm * 0.5;
  final x = switch (l.align) {
    TextAlignMm.left => l.anchor.x,
    TextAlignMm.center => l.anchor.x - w / 2,
    TextAlignMm.right => l.anchor.x - w,
  };
  return [x, l.anchor.y - l.sizeMm * 0.4, w, l.sizeMm * 0.8];
}

void main(List<String> args) {
  if (args.isNotEmpty && args.first == 'v2') {
    final digits = args.length > 1 ? int.parse(args[1]) : 6;
    final code = args.length > 2 ? int.parse(args[2]) : null;
    final s = StickerLayoutV2.strip;
    final (x1, y, x2) = StickerLayoutV2.signLine;
    stdout.writeln(
      jsonEncode({
        'v': 2,
        'w': StickerLayoutV2.w,
        'h': StickerLayoutV2.h,
        'markers': [for (final m in StickerLayoutV2.markerRects) r(m)],
        'strip': {'x0': s.x0, 'y': s.y, 'pitch': s.pitch, 'cell': s.cell, 'bits': StickerLayoutV2.stripFor(code)},
        'roll': [for (final b in StickerLayoutV2.roll) r(b)],
        'printedRoll': digits,
        'marks': [for (final b in StickerLayoutV2.marks) r(b)],
        'half': r(StickerLayoutV2.half),
        'boxGrey': StickerLayout.boxGrey,
        'boxLine': StickerLayout.boxLine,
        'text': [
          for (final l in StickerLayoutV2.labels(title: 'অধ্যায় ৬ ক্লাস টেস্ট', rollDigits: digits)) textBox(l),
          [x1, y, x2 - x1, 0.2],
        ],
      }),
    );
    return;
  }
  final code = args.isEmpty ? null : int.parse(args.first);
  final s = StickerLayout.strip;
  stdout.writeln(
    jsonEncode({
      'v': 1,
      'w': StickerLayout.w,
      'h': StickerLayout.h,
      'markers': [for (final m in StickerLayout.markerRects) r(m)],
      'strip': {'x0': s.x0, 'y': s.y, 'pitch': s.pitch, 'cell': s.cell, 'bits': StickerLayout.stripFor(code)},
      'roll': [for (final b in StickerLayout.roll) r(b)],
      'marks': [for (final b in StickerLayout.marks) r(b)],
      'boxGrey': StickerLayout.boxGrey,
      'boxLine': StickerLayout.boxLine,
      'text': [
        for (final l in StickerLayout.labels()) textBox(l),
        [
          StickerLayout.signLine.$1,
          StickerLayout.signLine.$2,
          StickerLayout.signLine.$3 - StickerLayout.signLine.$1,
          0.2,
        ],
      ],
    }),
  );
}
