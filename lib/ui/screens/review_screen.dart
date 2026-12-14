import 'dart:ui' as ui;

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/grading.dart';
import '../../core/scan/omr_scanner.dart';
import '../../core/sheet_config.dart';
import '../../core/sheet_layout.dart';
import '../../models/exam.dart';
import '../../services/app_state.dart';
import '../../services/scan_service.dart';

/// Shows what was read, lets the teacher fix flagged answers, then saves.
class ReviewScreen extends StatefulWidget {
  final Exam exam;
  final SheetReading reading;

  /// Saves the result somewhere other than this phone's own exams (the
  /// website, say). Returns a message to show, or null.
  final String? Function(ScanRecord record)? onSave;

  /// Score line for the chosen set and answers, when [onSave] marks
  /// differently from [Exam]'s keys. Null when there is no key yet.
  final String? Function(int? setIndex, List<int?> answers)? scoreText;

  /// False for a sheet whose roll isn't needed (a student's self exam):
  /// the roll box is hidden and not checked.
  final bool askRoll;

  /// Label of the save button (default: সেভ করে পরের খাতা).
  final String? saveLabel;

  const ReviewScreen({
    super.key,
    required this.exam,
    required this.reading,
    this.onSave,
    this.scoreText,
    this.askRoll = true,
    this.saveLabel,
  });
  @override
  State<ReviewScreen> createState() => _ReviewScreenState();
}

class _ReviewScreenState extends State<ReviewScreen> {
  ui.Image? _image;
  late final TextEditingController _roll;
  late final TextEditingController _subjectCode;
  int? _set;

  /// Teacher decisions for flagged questions: question index -> option or
  /// null (= cancel the question for this student).
  final Map<int, int?> _overrides = {};

  late final List<GroupReading> _flagged;

  @override
  void initState() {
    super.initState();
    final r = widget.reading;
    _roll = TextEditingController(text: r.roll.replaceAll('?', ''));
    _subjectCode = TextEditingController(text: r.subjectCode.replaceAll('?', ''));
    _set = r.setIndex;
    _flagged = r.of(FieldKind.question).where((g) => g.needsReview).toList();
    grayToUiImage(r.warped).then((img) {
      if (mounted) setState(() => _image = img);
    });
  }

  @override
  void dispose() {
    _roll.dispose();
    _subjectCode.dispose();
    _image?.dispose();
    super.dispose();
  }

  bool get _rollUnclear => widget.askRoll && widget.reading.roll.contains('?');

  /// Unclear single marks whose likely answer can be accepted in one tap.
  /// Multiple marks are left for the teacher.
  List<GroupReading> get _acceptable => _flagged
      .where((g) =>
          g.status == GroupStatus.uncertain &&
          g.bestGuess != null &&
          !_overrides.containsKey(g.group.index))
      .toList();

  String _guessDigits(FieldKind k) => widget.reading
      .of(k)
      .map((g) => g.value ?? (g.bestGuess == null ? null : g.group.bubbles[g.bestGuess!].value))
      .map((v) => v?.toString() ?? '')
      .join();

  void _acceptAll() {
    setState(() {
      for (final g in _acceptable) {
        _overrides[g.group.index] = g.group.bubbles[g.bestGuess!].value;
      }
      if (_set == null) {
        final s = widget.reading.of(FieldKind.setCode);
        if (s.isNotEmpty && s.first.bestGuess != null) {
          _set = s.first.group.bubbles[s.first.bestGuess!].value;
        }
      }
      if (widget.askRoll && _roll.text.length < widget.exam.config.rollDigits) {
        _roll.text = _guessDigits(FieldKind.roll);
      }
      if (_subjectCode.text.length < widget.exam.config.subjectCodeDigits) {
        _subjectCode.text = _guessDigits(FieldKind.subjectCode);
      }
    });
  }

  bool get _anythingToAccept {
    final s = widget.reading.of(FieldKind.setCode);
    return _acceptable.isNotEmpty ||
        (_set == null && s.isNotEmpty && s.first.bestGuess != null) ||
        (_rollUnclear && _roll.text.length < widget.exam.config.rollDigits);
  }
  bool get _needsSet => widget.exam.config.setCount > 0;

  GradeResult? _grade() {
    final key = widget.exam.keyFor(_set);
    if (key == null) return null;
    return grade(widget.reading, key, overrides: _overrides);
  }

  /// Final answer per question after the teacher's decisions.
  List<int?> _answers() => <int?>[
        for (final g in widget.reading.of(FieldKind.question))
          if (_overrides.containsKey(g.group.index))
            _overrides[g.group.index] ?? invalidAnswer
          else if (g.value != null)
            g.value
          else
            g.status == GroupStatus.blank ? null : invalidAnswer,
      ];

  void _save() {
    final roll = _roll.text.trim();
    if (widget.askRoll && (roll.isEmpty || roll.length != widget.exam.config.rollDigits)) {
      _toast('রোল নম্বর ঠিক করে লিখুন');
      return;
    }
    if (_needsSet && _set == null) {
      _toast('সেট কোড বেছে নিন');
      return;
    }
    final record = ScanRecord(
      roll: roll,
      subjectCode: _subjectCode.text.trim(),
      setIndex: _set,
      answers: _answers(),
      reviewedCount: _flagged.length + (_rollUnclear ? 1 : 0),
    );
    final onSave = widget.onSave;
    if (onSave != null) {
      final message = onSave(record);
      if (message != null) _toast(message);
      Navigator.pop(context, true);
      return;
    }
    final replaced = AppState.instance.saveResult(widget.exam, record);
    if (replaced) _toast('রোল $roll এর আগের ফলাফল বদলে দেওয়া হলো');
    Navigator.pop(context, true);
  }

  void _toast(String m) =>
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(m)));

  @override
  Widget build(BuildContext context) {
    final cfg = widget.exam.config;
    final scoreText = widget.scoreText;
    final g = scoreText == null ? _grade() : null;
    final String scoreLine;
    if (scoreText != null) {
      scoreLine = scoreText(_set, _answers()) ?? 'এই সেটের সঠিক উত্তর এখনো দেওয়া হয়নি, তাই নম্বর হিসাব হয়নি।';
    } else if (g == null) {
      scoreLine = 'এই সেটের সঠিক উত্তর এখনো দেওয়া হয়নি, তাই নম্বর হিসাব হয়নি।';
    } else {
      scoreLine = 'নম্বর: ${_fmt(g.score)} / ${_fmt(g.maxScore)}   '
          '(সঠিক ${toBanglaNumber(g.count(AnswerOutcome.correct))}, '
          'ভুল ${toBanglaNumber(g.count(AnswerOutcome.wrong))})';
    }
    final pending = _flagged.where((f) => !_overrides.containsKey(f.group.index)).length;
    return Scaffold(
      appBar: AppBar(title: const Text('যাচাই করুন')),
      body: Column(
        children: [
          Expanded(
            flex: 5,
            child: _image == null
                ? const Center(child: CircularProgressIndicator())
                : InteractiveViewer(
                    maxScale: 6,
                    child: Center(
                      child: AspectRatio(
                        aspectRatio: SheetLayout.pageW / SheetLayout.pageH,
                        child: CustomPaint(
                          painter: _SheetPainter(_image!, widget.reading, _overrides),
                        ),
                      ),
                    ),
                  ),
          ),
          const Divider(height: 1),
          Expanded(
            flex: 4,
            child: ListView(
              padding: const EdgeInsets.all(12),
              children: [
                if (widget.askRoll || cfg.subjectCodeDigits > 0) Row(children: [
                  if (widget.askRoll) Expanded(
                    child: TextField(
                      controller: _roll,
                      keyboardType: TextInputType.number,
                      inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                      maxLength: cfg.rollDigits,
                      decoration: InputDecoration(
                        labelText: 'রোল',
                        counterText: '',
                        border: const OutlineInputBorder(),
                        helperText: _rollUnclear ? 'রোল পুরোটা পড়া যায়নি, ঠিক করে দিন' : null,
                        helperStyle: const TextStyle(color: Colors.deepOrange),
                      ),
                    ),
                  ),
                  if (cfg.subjectCodeDigits > 0) ...[
                    const SizedBox(width: 12),
                    SizedBox(
                      width: 110,
                      child: TextField(
                        controller: _subjectCode,
                        keyboardType: TextInputType.number,
                        maxLength: cfg.subjectCodeDigits,
                        decoration: const InputDecoration(
                            labelText: 'বিষয় কোড', counterText: '', border: OutlineInputBorder()),
                      ),
                    ),
                  ],
                ]),
                if (_needsSet) ...[
                  const SizedBox(height: 12),
                  Row(children: [
                    Text('সেট: ',
                        style: TextStyle(color: _set == null ? Colors.deepOrange : null)),
                    Expanded(
                      child: SegmentedButton<int>(
                        emptySelectionAllowed: true,
                        segments: [
                          for (var s = 0; s < cfg.setCount; s++)
                            ButtonSegment(value: s, label: Text(banglaOptions[s])),
                        ],
                        selected: {?_set},
                        onSelectionChanged: (v) =>
                            setState(() => _set = v.isEmpty ? null : v.first),
                      ),
                    ),
                  ]),
                ],
                const SizedBox(height: 12),
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(12),
                    child: Text(
                      scoreLine,
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                  ),
                ),
                if (_anythingToAccept) ...[
                  const SizedBox(height: 8),
                  FilledButton.tonalIcon(
                    onPressed: _acceptAll,
                    icon: const Icon(Icons.done_all),
                    label: const Text('সব সম্ভাব্য উত্তর মেনে নিন'),
                  ),
                ],
                if (_flagged.isNotEmpty) ...[
                  const SizedBox(height: 8),
                  Text(
                    pending > 0
                        ? '${toBanglaNumber(pending)}টি প্রশ্ন দেখে দিন (ছবিতে কমলা):'
                        : 'সব সন্দেহজনক প্রশ্ন দেখা হয়েছে',
                    style: const TextStyle(fontWeight: FontWeight.bold),
                  ),
                  for (final f in _flagged) _flagRow(f, cfg),
                ],
              ],
            ),
          ),
        ],
      ),
      bottomNavigationBar: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 0, 12, 8),
          child: Row(children: [
            Expanded(
              child: OutlinedButton(
                onPressed: () => Navigator.pop(context, false),
                child: const Text('বাতিল'),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              flex: 2,
              child: FilledButton.icon(
                onPressed: _save,
                icon: const Icon(Icons.check),
                label: Text(widget.saveLabel ?? 'সেভ করে পরের খাতা'),
              ),
            ),
          ]),
        ),
      ),
    );
  }

  Widget _flagRow(GroupReading f, SheetConfig cfg) {
    final q = f.group.index;
    final why = f.status != GroupStatus.multiple
        ? 'অস্পষ্ট দাগ'
        : (f.marked.length > 1 ? 'একাধিক ভরাট\n(বাতিল)' : 'পাশের ঘরে দাগ\n(বাতিল)');
    final chosen = _overrides.containsKey(q);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(children: [
        SizedBox(
          width: 84,
          child: Text('প্রশ্ন ${toBanglaNumber(q + 1)}\n$why',
              style: const TextStyle(fontSize: 12)),
        ),
        Expanded(
          child: Wrap(spacing: 6, children: [
            for (var o = 0; o < cfg.optionCount; o++)
              ChoiceChip(
                label: Text(banglaOptions[o]),
                selected: chosen && _overrides[q] == o,
                onSelected: (_) => setState(() => _overrides[q] = o),
              ),
            ChoiceChip(
              label: const Text('বাতিল'),
              selected: chosen && _overrides[q] == null,
              onSelected: (_) => setState(() => _overrides[q] = null),
            ),
          ]),
        ),
      ]),
    );
  }

  static String _fmt(double s) =>
      s == s.roundToDouble() ? toBanglaNumber(s.round()) : s.toStringAsFixed(1);
}

class _SheetPainter extends CustomPainter {
  final ui.Image image;
  final SheetReading reading;
  final Map<int, int?> overrides;
  _SheetPainter(this.image, this.reading, this.overrides);

  @override
  void paint(Canvas canvas, Size size) {
    final src = Rect.fromLTWH(0, 0, image.width.toDouble(), image.height.toDouble());
    canvas.drawImageRect(image, src, Offset.zero & size, Paint()..filterQuality = FilterQuality.medium);
    final k = size.width / SheetLayout.pageW; // screen px per mm
    final ring = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 0.5 * k;
    for (final g in reading.groups) {
      final isQ = g.group.kind == FieldKind.question;
      final q = g.group.index;
      final overridden = isQ && overrides.containsKey(q);
      for (var i = 0; i < g.centers.length; i++) {
        final c = Offset(g.centers[i].x * k, g.centers[i].y * k);
        final Color? color;
        if (overridden) {
          color = overrides[q] == g.group.bubbles[i].value ? Colors.purple : null;
        } else if (g.marked.contains(i) ||
            (g.needsReview && (g.bestGuess == i || g.touched.contains(i)))) {
          color = g.needsReview ? Colors.orange : Colors.green;
        } else {
          color = null;
        }
        if (color != null) {
          canvas.drawCircle(c, 2.9 * k, ring..color = color);
        }
      }
      if (g.needsReview && !overridden) {
        // Highlight the whole row / column so it is easy to find.
        final xs = g.centers.map((c) => c.x), ys = g.centers.map((c) => c.y);
        final r = Rect.fromLTRB(
          (xs.reduce((a, b) => a < b ? a : b) - 3.2) * k,
          (ys.reduce((a, b) => a < b ? a : b) - 3.2) * k,
          (xs.reduce((a, b) => a > b ? a : b) + 3.2) * k,
          (ys.reduce((a, b) => a > b ? a : b) + 3.2) * k,
        );
        canvas.drawRect(r, Paint()..color = Colors.orange.withValues(alpha: 0.15));
      }
    }
  }

  @override
  bool shouldRepaint(_SheetPainter old) => true;
}
