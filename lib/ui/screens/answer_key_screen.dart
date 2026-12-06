import 'package:material_ui/material_ui.dart';

import '../../core/grading.dart';
import '../../core/sheet_config.dart';
import '../../models/exam.dart';
import '../../services/app_state.dart';

/// Teacher taps the correct option for every question, per set.
class AnswerKeyScreen extends StatefulWidget {
  final Exam exam;
  const AnswerKeyScreen({super.key, required this.exam});
  @override
  State<AnswerKeyScreen> createState() => _AnswerKeyScreenState();
}

class _AnswerKeyScreenState extends State<AnswerKeyScreen> {
  int _set = 0;

  List<int?> _draft(int set) {
    final e = widget.exam;
    return e.draftKeys.putIfAbsent(set, () {
      final k = e.keys[set];
      return List.generate(e.config.questionCount,
          (q) => k == null || k.correct[q].isEmpty ? null : k.correct[q].first);
    });
  }

  void _pick(int q, int o) {
    final e = widget.exam;
    final d = _draft(_set);
    setState(() => d[q] = o);
    if (d.every((x) => x != null)) {
      e.keys[_set] = AnswerKey.single(d.cast<int>());
    } else {
      e.keys.remove(_set);
    }
    AppState.instance.changed();
  }

  @override
  Widget build(BuildContext context) {
    final e = widget.exam;
    final d = _draft(_set);
    final done = d.where((x) => x != null).length;
    final scheme = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(title: const Text('সঠিক উত্তর')),
      body: Column(
        children: [
          if (e.config.setCount > 0)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
              child: SegmentedButton<int>(
                segments: [
                  for (var s = 0; s < e.config.setCount; s++)
                    ButtonSegment(
                      value: s,
                      label: Text('সেট ${banglaOptions[s]}'),
                      icon: e.keys.containsKey(s) ? const Icon(Icons.check, size: 16) : null,
                    ),
                ],
                selected: {_set},
                onSelectionChanged: (v) => setState(() => _set = v.first),
              ),
            ),
          Padding(
            padding: const EdgeInsets.all(12),
            child: Text(
                '${toBanglaNumber(done)} / ${toBanglaNumber(e.config.questionCount)} প্রশ্নের উত্তর দেওয়া হয়েছে'),
          ),
          Expanded(
            child: ListView.builder(
              itemCount: e.config.questionCount,
              itemBuilder: (context, q) => Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 2),
                child: Row(
                  children: [
                    SizedBox(
                      width: 44,
                      child: Text(toBanglaNumber(q + 1),
                          style: const TextStyle(fontWeight: FontWeight.bold)),
                    ),
                    for (var o = 0; o < e.config.optionCount; o++)
                      Padding(
                        padding: const EdgeInsets.only(right: 10),
                        child: InkWell(
                          customBorder: const CircleBorder(),
                          onTap: () => _pick(q, o),
                          child: CircleAvatar(
                            radius: 20,
                            backgroundColor:
                                d[q] == o ? scheme.primary : scheme.surfaceContainerHighest,
                            child: Text(banglaOptions[o],
                                style: TextStyle(
                                    color: d[q] == o ? scheme.onPrimary : scheme.onSurface)),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
