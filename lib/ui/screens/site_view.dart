import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/pairing_qr.dart';
import '../../core/sheet_config.dart';
import '../../models/site_cq_exam.dart';
import '../../models/site_exam.dart';
import '../../services/device_name.dart';
import '../../services/centre_lookup.dart';
import '../../services/site_state.dart';
import '../theme/app_tokens.dart';
import '../widgets/centre_site_resolver.dart';
import 'pair_qr_scan_screen.dart';
import 'site_cq_exam_screen.dart';
import 'site_exam_screen.dart';

/// Home tab for exams set up for OMR on the Shifat's Tale website.
class SiteView extends StatelessWidget {
  const SiteView({super.key});

  @override
  Widget build(BuildContext context) {
    final state = SiteState.instance;
    return ListenableBuilder(
      listenable: state,
      builder: (context, _) {
        if (!state.paired) {
          return Center(
            child: Padding(
              padding: const EdgeInsets.all(32),
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                const Icon(Icons.link, size: 48),
                const SizedBox(height: 12),
                const Text(
                  'ওয়েবসাইটের OMR Scanner পাতায় "Pair a phone" চাপলে একটা QR আসবে। '
                  'অ্যাপ দিয়ে সেটা স্ক্যান করলেই ফোনটা জোড়া লেগে যাবে।',
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 16),
                FilledButton.icon(
                  onPressed: () =>
                      Navigator.push(context, MaterialPageRoute(builder: (_) => const SitePairScreen())),
                  icon: const Icon(Icons.qr_code_2),
                  label: const Text('ফোন জোড়া লাগান'),
                ),
              ]),
            ),
          );
        }
        return RefreshIndicator(
          onRefresh: state.refresh,
          child: ListView(
            padding: const EdgeInsets.only(bottom: 32),
            children: [
              ListTile(
                leading: const Icon(Icons.school_outlined),
                title: Text(state.teacherName ?? Uri.parse(state.siteUrl!).host),
                subtitle: Text(state.syncing
                    ? 'হালনাগাদ হচ্ছে...'
                    : state.syncError ??
                        (state.pendingCount > 0
                            ? 'পাঠানো বাকি: ${toBanglaNumber(state.pendingCount)}টা খাতা'
                            : 'সব খাতা ওয়েবসাইটে গেছে')),
                trailing: IconButton(
                  tooltip: 'হালনাগাদ',
                  onPressed: state.syncing ? null : state.refresh,
                  icon: const Icon(Icons.sync),
                ),
              ),
              const Divider(height: 1),
              if (state.exams.isEmpty && state.cqExams.isEmpty)
                const _Message('কোনো পরীক্ষা নেই। ওয়েবসাইটে পরীক্ষার "OMR sheet" পাতায় প্রশ্ন সংখ্যা আর উত্তর '
                    'দিয়ে সেভ করুন, তারপর এখানে টেনে হালনাগাদ করুন।'),
              for (final e in state.exams) _ExamTile(e),
              if (state.cqExams.isNotEmpty) ...[
                const Divider(height: 24),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  child: Text('CQ খাতা (রোল আর নম্বর)', style: Theme.of(context).textTheme.titleMedium),
                ),
                for (final e in state.cqExams) _CqExamTile(e),
              ],
            ],
          ),
        );
      },
    );
  }
}

class _ExamTile extends StatelessWidget {
  final SiteExam exam;
  const _ExamTile(this.exam);

  @override
  Widget build(BuildContext context) {
    final mine = SiteState.instance.scansOf(exam).length;
    return ListTile(
      leading: const Icon(Icons.assignment_outlined),
      title: Text(exam.name),
      subtitle: Text([
        if (exam.batchName.isNotEmpty) exam.batchName,
        if (exam.subject.isNotEmpty) exam.subject,
        '${toBanglaNumber(exam.questionCount)} প্রশ্ন',
        'রোল ${toBanglaNumber(exam.rollDigits)} অঙ্ক',
        if (mine > 0) 'এই ফোনে ${toBanglaNumber(mine)}টা স্ক্যান',
        if (!exam.scanningOpen) 'স্ক্যান বন্ধ',
      ].join(' • ')),
      trailing: const Icon(Icons.chevron_right),
      onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => SiteExamScreen(examId: exam.id))),
    );
  }
}

class _CqExamTile extends StatelessWidget {
  final SiteCqExam exam;
  const _CqExamTile(this.exam);

  @override
  Widget build(BuildContext context) {
    final mine = SiteState.instance.cqScansOf(exam).length;
    return ListTile(
      leading: const Icon(Icons.edit_note_outlined),
      title: Text(exam.name),
      subtitle: Text([
        if (exam.batchName.isNotEmpty) exam.batchName,
        if (exam.subject != null && exam.subject!.isNotEmpty) exam.subject!,
        'CQ পূর্ণমান ${formatMarks(exam.cqFullMarks)}',
        if (mine > 0) 'এই ফোনে ${toBanglaNumber(mine)}টা স্ক্যান',
        if (!exam.scanningOpen) 'স্ক্যান বন্ধ',
      ].join(' • ')),
      trailing: const Icon(Icons.chevron_right),
      onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => SiteCqExamScreen(examId: exam.id))),
    );
  }
}

class _Message extends StatelessWidget {
  final String text;
  const _Message(this.text);
  @override
  Widget build(BuildContext context) =>
      Padding(padding: const EdgeInsets.all(32), child: Text(text, textAlign: TextAlign.center));
}

/// Website address, pairing code and a name for this phone.
class SitePairScreen extends StatefulWidget {
  const SitePairScreen({super.key});
  @override
  State<SitePairScreen> createState() => _SitePairScreenState();
}

class _SitePairScreenState extends State<SitePairScreen> {
  late final TextEditingController _url;
  final _code = TextEditingController();
  late final TextEditingController _name;
  bool _busy = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    final s = SiteState.instance;
    _url = TextEditingController(text: s.siteUrl ?? '');
    _name = TextEditingController(text: s.deviceName ?? '');
    if (_name.text.isEmpty) {
      defaultDeviceName().then((n) {
        if (mounted && _name.text.isEmpty && n.isNotEmpty) _name.text = n;
      });
    }
  }

  Future<void> _scanQr() async {
    final qr = await Navigator.push<PairingQr>(
      context,
      MaterialPageRoute(builder: (_) => const PairQrScanScreen()),
    );
    if (qr == null || !mounted) return;
    _url.text = qr.site;
    _code.text = qr.formattedCode;
    await _pair();
  }

  @override
  void dispose() {
    _url.dispose();
    _code.dispose();
    _name.dispose();
    super.dispose();
  }

  Future<void> _pair() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final site = await resolveSiteInput(context, _url.text);
      if (site == null || !mounted) return;
      _url.text = site;
      await SiteState.instance.pair(site, _code.text, _name.text);
      if (!mounted) return;
      Navigator.pop(context);
    } on SiteException catch (e) {
      if (mounted) setState(() => _error = e.message);
    } on CentreLookupException catch (e) {
      if (mounted) setState(() => _error = e.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: const Text('ফোন জোড়া লাগান')),
        body: ListView(
          padding: const EdgeInsets.all(AppSpace.lg),
          children: [
            FilledButton.icon(
              style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(56)),
              onPressed: _busy ? null : _scanQr,
              icon: const Icon(Icons.qr_code_scanner),
              label: const Text('QR স্ক্যান করে জোড়া লাগান'),
            ),
            const SizedBox(height: AppSpace.sm),
            Text(
              'ওয়েবসাইটের OMR Scanner পাতায় "Pair a phone" চাপলে QR আসবে। স্ক্যান করলে ঠিকানা আর কোড নিজে থেকে বসে যাবে।',
              style: Theme.of(context).textTheme.bodyMedium?.copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant),
            ),
            if (_busy) ...[
              const SizedBox(height: AppSpace.lg),
              const LinearProgressIndicator(),
            ],
            if (_error != null) ...[
              const SizedBox(height: AppSpace.md),
              Text(_error!, style: TextStyle(color: Theme.of(context).colorScheme.error)),
            ],
            const SizedBox(height: AppSpace.xxl),
            Row(children: [
              const Expanded(child: Divider()),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: AppSpace.md),
                child: Text('অথবা হাতে লিখুন', style: Theme.of(context).textTheme.labelLarge),
              ),
              const Expanded(child: Divider()),
            ]),
            const SizedBox(height: AppSpace.lg),
            TextField(
              controller: _url,
              keyboardType: TextInputType.url,
              autocorrect: false,
              decoration: const InputDecoration(
                labelText: 'কোচিংয়ের কোড বা ওয়েবসাইট',
                hintText: 'যেমন: BASICMATH',
                helperText: 'কোচিংয়ের ছোট কোড লিখলেই হবে, পুরো ঠিকানা লাগবে না',
                border: OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _code,
              autocorrect: false,
              textCapitalization: TextCapitalization.characters,
              inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[A-Za-z0-9\- ]'))],
              decoration: const InputDecoration(
                labelText: 'জোড়া লাগানোর কোড',
                hintText: 'XXXX-XXXX',
                helperText: 'ওয়েবসাইট → OMR Scanner → Pair a phone (১০ মিনিট চলে)',
                border: OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _name,
              maxLength: 60,
              decoration: const InputDecoration(
                labelText: 'ফোনের নাম',
                hintText: 'যেমন: অফিসের ফোন',
                helperText: 'ওয়েবসাইটের ফোনের তালিকায় এই নামে দেখাবে',
                border: OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: AppSpace.lg),
            OutlinedButton(
              style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(48)),
              onPressed: _busy ? null : _pair,
              child: _busy
                  ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2))
                  : const Text('জোড়া লাগান'),
            ),
          ],
        ),
      );
}
