// Prints the sticker geometry (mm) as JSON for tool/synth/gen_sticker_photos.py.
//   dart run tool/dump_sticker_layout.dart [examCode] > sticker.json
import 'dart:convert';
import 'dart:io';

import 'package:omr_scanner/core/sheet_layout.dart';
import 'package:omr_scanner/core/sticker/sticker_layout.dart';

void main(List<String> args) {
  final code = args.isEmpty ? null : int.parse(args.first);
  List<double> r(RectMm b) => [b.x, b.y, b.w, b.h];
  final s = StickerLayout.strip;
  stdout.writeln(jsonEncode({
    'v': stickerLayoutVersion,
    'w': StickerLayout.w,
    'h': StickerLayout.h,
    'markers': [for (final m in StickerLayout.markerRects) r(m)],
    'strip': {'x0': s.x0, 'y': s.y, 'pitch': s.pitch, 'cell': s.cell, 'bits': StickerLayout.stripFor(code)},
    'roll': [for (final b in StickerLayout.roll) r(b)],
    'marks': [for (final b in StickerLayout.marks) r(b)],
    'boxGrey': StickerLayout.boxGrey,
    'boxLine': StickerLayout.boxLine,
    'text': [
      for (final l in StickerLayout.labels())
        [l.align == TextAlignMm.right ? l.anchor.x - l.text.length * l.sizeMm * 0.5 : l.anchor.x, l.anchor.y - l.sizeMm * 0.4, l.text.length * l.sizeMm * 0.5, l.sizeMm * 0.8],
      [StickerLayout.signLine.$1, StickerLayout.signLine.$2, StickerLayout.signLine.$3 - StickerLayout.signLine.$1, 0.2],
    ],
  }));
}
