import 'dart:ui' as ui;

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/paper/paper_scanner.dart';
import '../../core/scan/bubble_reader.dart' show GroupStatus;
import '../../core/sheet_config.dart';
import '../../core/sheet_layout.dart' show RectMm;
import '../../models/online_exam.dart';
import '../../services/online_state.dart';
import '../../services/scan_service.dart';

/// Shows what was read from a question paper, asks for the roll when the
/// handwriting was unclear, lets the teacher settle flagged questions, saves.
class PaperReviewScreen extends StatefulWidget {
  final OnlineExam exam;
  final PaperReading reading;
  const PaperReviewScreen({super.key, required this.exam, required this.reading});
  @override
  State<PaperReviewScreen> createState() => _PaperReviewScreenState();
}

class _PaperReviewScreenState extends State<PaperReviewScreen> {
  ui.Image? _page, _rollImage;
  late final TextEditingController _roll;

  /// Teacher decisions for flagged questions: option index, or null = cancel.
  final Map<int, int?> _overrides = {};
  late final List<QuestionReading> _flagged;

  @override
  void initState() {
    super.initState();
    final r = widget.reading;
    // When unsure, start from the best guess only if every written box gave a
    // fair reading; otherwise leave it for the teacher (a blank roll must
    // never come out as a number).
    final fair = r.rollDigits.where((d) => !d.empty).every((d) => d.confidence >= 0.6);
    final start = r.roll ?? (fair ? r.rollGuess : '');
    _roll = TextEditingController(text: start)
      ..selection = TextSelection(baseOffset: 0, extentOffset: start.length);
    _flagged = r.needsReview;
    grayToUiImage(r.warped).then((i) => mounted ? setState(() => _page = i) : i.dispose());
    grayToUiImage(r.rollImage).then((i) => mounted ? setState(() => _rollImage = i) : i.dispose());
  }

  @override
  void dispose() {
    _roll.dispose();
    _page?.dispose();
    _rollImage?.dispose();
    super.dispose();
  }

  bool get _rollUnclear => widget.reading.roll == null;
  OnlineSet get _set => widget.exam.set(widget.reading.code.setIndex)!;

  List<int> get _answers => [
        for (final q in widget.reading.questions)
          if (_overrides.containsKey(q.index))
            _overrides[q.index] ?? answerInvalid
          else if (q.value != null)
            q.value!
          else
            q.status == GroupStatus.blank ? answerBlank : answerInvalid,
      ];

  List<QuestionReading> get _acceptable =>
      _flagged.where((q) => q.status == GroupStatus.uncertain && q.bestGuess != null && !_overrides.containsKey(q.index)).toList();

  void _save() {
    final typed = _roll.text.trim();
    if (!RegExp(r'^[0-9]{1,8}$').hasMatch(typed)) {
      _toast('রোল নম্বর লিখুন (শুধু ইংরেজি অঙ্ক)');
      return;
    }
    final roll = normalizeRoll(typed);
    final replaced = OnlineState.instance.saveResult(PaperResult(
      examId: widget.exam.id,
      roll: roll,
      setIndex: widget.reading.code.setIndex,
      answers: _answers,
      reviewed: _flagged.length + (_rollUnclear ? 1 : 0),
    ));
    if (replaced) _toast('রোল $roll এর আগের স্ক্যান বদলে দেওয়া হলো');
    Navigator.pop(context, true);
  }

  void _toast(String m) => ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(m)));

  @override
  Widget build(BuildContext context) {
    final r = widget.reading;
    final s = scorePaper(_answers, _set.key);
    final pending = _flagged.where((f) => !_overrides.containsKey(f.index)).length;
    final warn = TextStyle(color: Colors.deepOrange.shade700, fontWeight: FontWeight.bold);
    return Scaffold(
      appBar: AppBar(title: Text('যাচাই করুন • সেট ${_set.label}')),
      body: Column(children: [
        Expanded(
          flex: 5,
          child: _page == null
              ? const Center(child: CircularProgressIndicator())
              : InteractiveViewer(
                  maxScale: 6,
                  child: Center(
                    child: AspectRatio(
                      aspectRatio: r.layout.pageW / r.layout.pageH,
                      child: CustomPaint(painter: _PagePainter(_page!, r, _overrides, _set.key)),
                    ),
                  ),
                ),
        ),
        const Divider(height: 1),
        Expanded(
          flex: 4,
          child: ListView(padding: const EdgeInsets.all(12), children: [
            if (_rollUnclear) ...[
              Text('রোল ভালোমতো পড়া যায়নি', style: warn),
              const Text('ছবিতে লেখা রোল দেখে নিচে টাইপ করুন।'),
              const SizedBox(height: 6),
            ],
            if (_rollImage != null)
              SizedBox(
                height: 64,
                child: Align(alignment: Alignment.centerLeft, child: RawImage(image: _rollImage, fit: BoxFit.contain)),
              ),
            const SizedBox(height: 6),
            TextField(
              controller: _roll,
              autofocus: _rollUnclear,
              keyboardType: TextInputType.number,
              inputFormatters: [FilteringTextInputFormatter.digitsOnly],
              maxLength: 8,
              decoration: InputDecoration(
                labelText: 'রোল',
                counterText: '',
                border: const OutlineInputBorder(),
                hintText: _rollUnclear && r.rollGuess.isEmpty ? 'ছবি দেখে রোল লিখুন' : null,
                helperText: _rollUnclear
                    ? (r.rollGuess.isNotEmpty ? 'অনুমান করা রোল, ছবির সাথে মিলিয়ে ঠিক করুন' : null)
                    : 'হাতের লেখা থেকে পড়া হয়েছে, ছবির সাথে মিলিয়ে নিন',
                helperStyle: _rollUnclear ? const TextStyle(color: Colors.deepOrange) : null,
              ),
            ),
            const SizedBox(height: 12),
            Card(
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Text('নম্বর: ${toBanglaNumber(s.correct)} / ${toBanglaNumber(s.total)}',
                    style: Theme.of(context).textTheme.titleMedium),
              ),
            ),
            if (_acceptable.isNotEmpty) ...[
              const SizedBox(height: 8),
              FilledButton.tonalIcon(
                onPressed: () => setState(() {
                  for (final q in _acceptable) {
                    _overrides[q.index] = q.bestGuess;
                  }
                }),
                icon: const Icon(Icons.done_all),
                label: const Text('সব সম্ভাব্য উত্তর মেনে নিন'),
              ),
            ],
            if (_flagged.isNotEmpty) ...[
              const SizedBox(height: 8),
              Text(
                pending > 0 ? '${toBanglaNumber(pending)}টি প্রশ্ন দেখে দিন (ছবিতে কমলা):' : 'সব সন্দেহজনক প্রশ্ন দেখা হয়েছে',
                style: const TextStyle(fontWeight: FontWeight.bold),
              ),
              for (final q in _flagged) _flagRow(q),
            ],
          ]),
        ),
      ]),
      bottomNavigationBar: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 0, 12, 8),
          child: Row(children: [
            Expanded(
              child: OutlinedButton(onPressed: () => Navigator.pop(context, false), child: const Text('বাতিল')),
            ),
            const SizedBox(width: 12),
            Expanded(
              flex: 2,
              child: FilledButton.icon(
                onPressed: _save,
                icon: const Icon(Icons.check),
                label: const Text('সেভ করে পরের খাতা'),
              ),
            ),
          ]),
        ),
      ),
    );
  }

  Widget _flagRow(QuestionReading q) {
    final why = q.status == GroupStatus.multiple
        ? (q.marked.length > 1 ? 'একাধিক ভরাট\n(বাতিল)' : 'পাশের ঘরে দাগ\n(বাতিল)')
        : (q.bestGuess == null ? 'ভরাট নয় এমন দাগ\n(বাতিল)' : 'অস্পষ্ট দাগ');
    final chosen = _overrides.containsKey(q.index);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(children: [
        SizedBox(
          width: 84,
          child: Text('প্রশ্ন ${toBanglaNumber(q.index + 1)}\n$why', style: const TextStyle(fontSize: 12)),
        ),
        Expanded(
          child: Wrap(spacing: 6, children: [
            for (var o = 0; o < 4; o++)
              ChoiceChip(
                label: Text(paperLetters[o]),
                selected: chosen && _overrides[q.index] == o,
                onSelected: (_) => setState(() => _overrides[q.index] = o),
              ),
            ChoiceChip(
              label: const Text('বাতিল'),
              selected: chosen && _overrides[q.index] == null,
              onSelected: (_) => setState(() => _overrides[q.index] = null),
            ),
          ]),
        ),
      ]),
    );
  }
}

class _PagePainter extends CustomPainter {
  final ui.Image image;
  final PaperReading reading;
  final Map<int, int?> overrides;
  final List<String> answerKey;
  _PagePainter(this.image, this.reading, this.overrides, this.answerKey);

  @override
  void paint(Canvas canvas, Size size) {
    final src = Rect.fromLTWH(0, 0, image.width.toDouble(), image.height.toDouble());
    canvas.drawImageRect(image, src, Offset.zero & size, Paint()..filterQuality = FilterQuality.medium);
    final k = size.width / reading.layout.pageW; // screen px per mm
    final ring = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 0.45 * k;
    for (final q in reading.questions) {
      final bubbles = reading.layout.questions[q.index].bubbles;
      final overridden = overrides.containsKey(q.index);
      final key = q.index < answerKey.length ? answerKey[q.index] : '';
      final colors = bubbleColors(q, overridden, overrides[q.index], paperLetters.indexOf(key));
      for (var i = 0; i < bubbles.length; i++) {
        final r = bubbles[i].rect;
        final b = RectMm(r.x + q.dx, r.y + q.dy, r.w, r.h); // where the row was found
        final color = colors[i];
        if (color != null) {
          canvas.drawOval(Rect.fromLTWH(b.x * k, b.y * k, b.w * k, b.h * k), ring..color = color);
        }
      }
      if (q.needsReview && !overridden) {
        final xs = bubbles.map((b) => b.rect.x + q.dx), ys = bubbles.map((b) => b.rect.y + q.dy);
        final xe = bubbles.map((b) => b.rect.x + b.rect.w + q.dx), ye = bubbles.map((b) => b.rect.y + b.rect.h + q.dy);
        canvas.drawRect(
          Rect.fromLTRB(
            (xs.reduce((a, b) => a < b ? a : b) - 1) * k,
            (ys.reduce((a, b) => a < b ? a : b) - 1) * k,
            (xe.reduce((a, b) => a > b ? a : b) + 1) * k,
            (ye.reduce((a, b) => a > b ? a : b) + 1) * k,
          ),
          Paint()..color = Colors.orange.withValues(alpha: 0.18),
        );
      }
    }
    // roll boxes
    final box = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 0.4 * k
      ..color = reading.roll == null ? Colors.deepOrange : Colors.blue;
    for (final b in reading.layout.roll) {
      canvas.drawRect(Rect.fromLTWH(b.x * k, b.y * k, b.w * k, b.h * k), box);
    }
  }

  @override
  bool shouldRepaint(_PagePainter old) => true;
}

/// The ring colour of each bubble on the checked page. [right] is the key's
/// bubble (-1 when the key has none). Read as an answer: right = green; wrong
/// = red, with the right bubble green beside it. Unclear, several or not
/// filled marks stay orange until the teacher decides. A teacher's choice
/// is coloured the same way (purple when the key has no answer).
@visibleForTesting
List<Color?> bubbleColors(QuestionReading q, bool overridden, int? chosen, int right) {
  final out = List<Color?>.filled(4, null);
  final int? answer;
  if (overridden) {
    answer = chosen;
  } else if (q.needsReview) {
    for (var i = 0; i < 4; i++) {
      if (q.marked.contains(i) || q.bestGuess == i || q.touched.contains(i)) out[i] = Colors.orange;
    }
    return out;
  } else {
    answer = q.value;
  }
  if (answer == null || answer < 0 || answer > 3) return out;
  if (right < 0) {
    out[answer] = overridden ? Colors.purple : Colors.green;
  } else if (answer == right) {
    out[answer] = Colors.green;
  } else {
    out[answer] = Colors.red;
    out[right] = Colors.green;
  }
  return out;
}

