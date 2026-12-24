import 'package:material_ui/material_ui.dart';

import '../../../models/self_exam.dart';
import '../../../services/device_name.dart';
import '../../../services/centre_lookup.dart';
import '../../../services/student_state.dart';
import '../../theme/app_tokens.dart';
import '../../widgets/centre_site_resolver.dart';
import 'self_exam_qr_screen.dart';

/// Student sign-in with the Shifat's Tale website account, by email or
/// student ID. The website's address can be typed or taken from a self-exam
/// sheet's QR code.
class StudentLoginView extends StatefulWidget {
  const StudentLoginView({super.key});
  @override
  State<StudentLoginView> createState() => _StudentLoginViewState();
}

class _StudentLoginViewState extends State<StudentLoginView> {
  late final TextEditingController _site;
  final _login = TextEditingController();
  final _password = TextEditingController();
  bool _busy = false;
  bool _hide = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _site = TextEditingController(text: StudentState.instance.suggestedSite);
  }

  @override
  void dispose() {
    _site.dispose();
    _login.dispose();
    _password.dispose();
    super.dispose();
  }

  Future<void> _siteFromQr() async {
    final raw = await Navigator.push<String>(context, MaterialPageRoute(builder: (_) => const SelfExamQrScreen()));
    final qr = parseSelfExamQr(raw);
    if (qr != null && mounted) setState(() => _site.text = qr.site);
  }

  Future<void> _submit() async {
    if (_busy) return;
    if (_site.text.trim().isEmpty || _login.text.trim().isEmpty || _password.text.isEmpty) {
      setState(() => _error = 'কোচিংয়ের কোড বা ওয়েবসাইট, ইমেইল বা আইডি আর পাসওয়ার্ড সব দাও।');
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final site = await resolveSiteInput(context, _site.text);
      if (site == null || !mounted) return;
      _site.text = site;
      await StudentState.instance.signIn(site, _login.text, _password.text, await defaultDeviceName());
    } on StudentException catch (e) {
      if (mounted) setState(() => _error = e.message);
    } on CentreLookupException catch (e) {
      if (mounted) setState(() => _error = e.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    return ListView(
      padding: const EdgeInsets.all(AppSpace.xl),
      children: [
        Icon(Icons.school_outlined, size: 48, color: scheme.primary),
        const SizedBox(height: AppSpace.md),
        Text('ছাত্র লগইন', style: t.titleLarge, textAlign: TextAlign.center),
        const SizedBox(height: AppSpace.sm),
        Text(
          'তোমার কোচিংয়ের কোড, ইমেইল বা স্টুডেন্ট আইডি আর পাসওয়ার্ড দাও। '
          'লগইন করলে স্যারের দেওয়া সেলফ পরীক্ষার শিট স্ক্যান করে সাথে সাথে নম্বর দেখতে পারবে।',
          style: t.bodyMedium?.copyWith(color: scheme.onSurfaceVariant, height: 1.5),
          textAlign: TextAlign.center,
        ),
        const SizedBox(height: AppSpace.xxl),
        TextField(
          controller: _site,
          keyboardType: TextInputType.url,
          decoration: InputDecoration(
            labelText: 'কোচিংয়ের কোড বা ওয়েবসাইট',
            hintText: 'যেমন: BASICMATH',
            border: const OutlineInputBorder(),
            suffixIcon: IconButton(
              tooltip: 'শিটের QR থেকে নাও',
              onPressed: _busy ? null : _siteFromQr,
              icon: const Icon(Icons.qr_code_scanner),
            ),
            helperText: 'কোড জানা না থাকলে ডানের বোতাম চেপে শিটের QR স্ক্যান করো',
          ),
        ),
        const SizedBox(height: AppSpace.md),
        TextField(
          controller: _login,
          keyboardType: TextInputType.emailAddress,
          autocorrect: false,
          autofillHints: const [AutofillHints.username, AutofillHints.email],
          decoration: const InputDecoration(
            labelText: 'ইমেইল বা স্টুডেন্ট আইডি',
            helperText: 'আইডি ওয়েবসাইটে তোমার প্রোফাইলে লেখা আছে',
            border: OutlineInputBorder(),
          ),
        ),
        const SizedBox(height: AppSpace.md),
        TextField(
          controller: _password,
          obscureText: _hide,
          autofillHints: const [AutofillHints.password],
          onSubmitted: (_) => _submit(),
          decoration: InputDecoration(
            labelText: 'পাসওয়ার্ড',
            border: const OutlineInputBorder(),
            suffixIcon: IconButton(
              tooltip: _hide ? 'পাসওয়ার্ড দেখাও' : 'পাসওয়ার্ড লুকাও',
              onPressed: () => setState(() => _hide = !_hide),
              icon: Icon(_hide ? Icons.visibility_outlined : Icons.visibility_off_outlined),
            ),
          ),
        ),
        if (_error != null) ...[
          const SizedBox(height: AppSpace.md),
          Text(_error!, style: t.bodyMedium?.copyWith(color: scheme.error)),
        ],
        const SizedBox(height: AppSpace.xl),
        FilledButton(
          style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(48)),
          onPressed: _busy ? null : _submit,
          child: _busy
              ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2))
              : const Text('লগইন'),
        ),
      ],
    );
  }
}
