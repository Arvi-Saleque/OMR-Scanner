import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/sheet_config.dart';
import '../../../models/self_exam.dart';
import '../../theme/app_tokens.dart';
import '../../widgets/kit.dart';

/// A marked sheet: the score, then every question with the student's answer
/// and the right one.
class SelfExamResultScreen extends StatefulWidget {
  final SelfResult result;
  const SelfExamResultScreen({super.key, required this.result});
  @override
  State<SelfExamResultScreen> createState() => _SelfExamResultScreenState();
}

class _SelfExamResultScreenState extends State<SelfExamResultScreen> {
  bool _onlyMistakes = false;

  @override
  Widget build(BuildContext context) {
    final r = widget.result;
    final a = r.attempt;
    final t = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    final items = _onlyMistakes
        ? r.items.where((i) => i.status != SelfItemStatus.right && i.status != SelfItemStatus.noKey).toList()
        : r.items;
    return Scaffold(
      appBar: AppBar(title: Text(r.examTitle.isEmpty ? 'ফলাফল' : r.examTitle)),
      body: ListView(
        padding: const EdgeInsets.all(AppSpace.lg),
        children: [
          KitCard(
            child: Column(children: [
              Text('${toBanglaNumber(a.attemptNo)} নম্বর জমা', style: t.bodyMedium?.copyWith(color: scheme.onSurfaceVariant)),
              const SizedBox(height: AppSpace.xs),
              Text('${bnScore(a.score)} / ${bnScore(a.total)}',
                  style: t.displaySmall?.copyWith(color: scheme.primary, fontWeight: FontWeight.w700)),
              const SizedBox(height: AppSpace.md),
              Wrap(spacing: AppSpace.sm, runSpacing: AppSpace.sm, alignment: WrapAlignment.center, children: [
                StatusChip('সঠিক ${toBanglaNumber(a.correct)}', tone: ChipTone.success, icon: Icons.check),
                StatusChip('ভুল ${toBanglaNumber(a.wrong)}', tone: ChipTone.urgent, icon: Icons.close),
                StatusChip('খালি ${toBanglaNumber(a.blank)}', tone: ChipTone.info),
              ]),
            ]),
          ),
          const SizedBox(height: AppSpace.md),
          Text('এই নম্বর শুধু তোমার অনুশীলনের জন্য, আসল পরীক্ষার ফলাফলে যোগ হয় না।',
              style: t.bodySmall?.copyWith(color: scheme.onSurfaceVariant), textAlign: TextAlign.center),
          if (r.webUrl.isNotEmpty) ...[
            const SizedBox(height: AppSpace.sm),
            OutlinedButton.icon(
              onPressed: () async {
                await Clipboard.setData(ClipboardData(text: r.webUrl));
                if (context.mounted) showSnack(context, 'লিংক কপি হয়েছে। ব্রাউজারে খুললে প্রশ্ন আর ব্যাখ্যাসহ দেখবে।', success: true);
              },
              icon: const Icon(Icons.link),
              label: const Text('প্রশ্নসহ দেখার লিংক কপি করো'),
            ),
          ],
          const SizedBox(height: AppSpace.lg),
          Row(children: [
            Expanded(child: Text('প্রশ্ন ধরে', style: t.titleMedium)),
            FilterChip(
              label: const Text('শুধু ভুল আর খালি'),
              selected: _onlyMistakes,
              onSelected: (v) => setState(() => _onlyMistakes = v),
            ),
          ]),
          const SizedBox(height: AppSpace.sm),
          if (items.isEmpty)
            Padding(
              padding: const EdgeInsets.all(AppSpace.xl),
              child: Text('সব ঠিক হয়েছে!', style: t.titleMedium, textAlign: TextAlign.center),
            ),
          for (final i in items) _ItemRow(i),
        ],
      ),
    );
  }
}

class _ItemRow extends StatelessWidget {
  final SelfItem item;
  const _ItemRow(this.item);

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final (String label, ChipTone tone) = switch (item.status) {
      SelfItemStatus.right => ('সঠিক', ChipTone.success),
      SelfItemStatus.wrong => ('ভুল', ChipTone.urgent),
      SelfItemStatus.multiple => ('একাধিক দাগ', ChipTone.urgent),
      SelfItemStatus.blank => ('খালি', ChipTone.info),
      SelfItemStatus.noKey => ('উত্তর নেই', ChipTone.warning),
    };
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: AppSpace.xs),
      child: Row(children: [
        SizedBox(width: 48, child: Text('${toBanglaNumber(item.no)}.', style: t.titleSmall)),
        Expanded(
          child: Text(
            item.status == SelfItemStatus.noKey
                ? 'তোমার: ${bnAnswer(item.given)} • ব্যাংকে সঠিক উত্তর দেওয়া নেই'
                : 'তোমার: ${bnAnswer(item.given)}   সঠিক: ${bnAnswer(item.correct)}',
            style: t.bodyLarge,
          ),
        ),
        StatusChip(label, tone: tone),
      ]),
    );
  }
}
