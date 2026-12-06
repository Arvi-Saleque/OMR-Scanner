// Dumps the bubble geometry as JSON (used by the synthetic photo generator).
//   dart run tool/dump_layout.dart <questions> > layout.json
import 'dart:convert';

import 'package:omr_scanner/core/sheet_config.dart';
import 'package:omr_scanner/core/sheet_layout.dart';

void main(List<String> args) {
  final n = args.isNotEmpty ? int.parse(args[0]) : 40;
  final layout = SheetLayout(SheetConfig(examId: 'DEMO01', questionCount: n));
  // ignore: avoid_print
  print(jsonEncode({
    'bubbleRadius': SheetLayout.bubbleRadius,
    'groups': [
      for (final g in layout.groups)
        {
          'kind': g.kind.name,
          'index': g.index,
          'bubbles': [
            for (final b in g.bubbles) [b.center.x, b.center.y, b.value]
          ],
        }
    ],
  }));
}
