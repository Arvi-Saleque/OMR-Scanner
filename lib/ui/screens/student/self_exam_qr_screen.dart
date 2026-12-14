import 'package:material_ui/material_ui.dart';
import 'package:mobile_scanner/mobile_scanner.dart';

import '../../../models/self_exam.dart';
import '../../theme/app_tokens.dart';

/// Camera view that reads the QR code on a self exam's answer sheet and
/// returns its text.
class SelfExamQrScreen extends StatefulWidget {
  const SelfExamQrScreen({super.key});
  @override
  State<SelfExamQrScreen> createState() => _SelfExamQrScreenState();
}

class _SelfExamQrScreenState extends State<SelfExamQrScreen> {
  final _controller = MobileScannerController(formats: const [BarcodeFormat.qrCode]);
  bool _done = false;
  bool _wrongQr = false;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _onDetect(BarcodeCapture capture) {
    if (_done) return;
    for (final b in capture.barcodes) {
      if (parseSelfExamQr(b.rawValue) != null) {
        _done = true;
        Navigator.pop(context, b.rawValue);
        return;
      }
    }
    if (capture.barcodes.isNotEmpty && !_wrongQr) setState(() => _wrongQr = true);
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final t = Theme.of(context).textTheme;
    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        title: const Text('শিটের QR স্ক্যান'),
        actions: [
          IconButton(
            tooltip: 'ফ্ল্যাশ',
            icon: const Icon(Icons.flashlight_on_outlined),
            onPressed: () => _controller.toggleTorch(),
          ),
        ],
      ),
      body: Stack(
        fit: StackFit.expand,
        children: [
          MobileScanner(
            controller: _controller,
            onDetect: _onDetect,
            errorBuilder: (context, error) => ColoredBox(
              color: scheme.surface,
              child: Center(
                child: Padding(
                  padding: const EdgeInsets.all(AppSpace.xxxl),
                  child: Text(
                    error.errorCode == MobileScannerErrorCode.permissionDenied
                        ? 'ক্যামেরার অনুমতি দেওয়া নেই। ফোনের সেটিংসে এই অ্যাপকে ক্যামেরার অনুমতি দাও।'
                        : 'ক্যামেরা চালু করা যায়নি।',
                    textAlign: TextAlign.center,
                    style: t.bodyLarge,
                  ),
                ),
              ),
            ),
          ),
          IgnorePointer(
            child: Center(
              child: Container(
                width: 240,
                height: 240,
                decoration: BoxDecoration(
                  border: Border.all(color: Colors.white, width: 3),
                  borderRadius: BorderRadius.circular(AppRadius.xl),
                ),
              ),
            ),
          ),
          Positioned(
            left: AppSpace.lg,
            right: AppSpace.lg,
            bottom: AppSpace.xxxl,
            child: SafeArea(
              top: false,
              child: Container(
                padding: const EdgeInsets.all(AppSpace.lg),
                decoration: BoxDecoration(
                  color: _wrongQr ? scheme.errorContainer : Colors.black.withValues(alpha: 0.7),
                  borderRadius: AppRadius.card,
                ),
                child: Text(
                  _wrongQr
                      ? 'এটা সেলফ পরীক্ষার QR না। PDF-এর শেষ পাতার OMR শিটের উপরের ডান কোণের QR-টা ধরো।'
                      : 'সেলফ পরীক্ষার OMR শিটের উপরের ডান কোণের QR-টা এই ঘরের মধ্যে ধরো।',
                  textAlign: TextAlign.center,
                  style: t.bodyLarge?.copyWith(
                    color: _wrongQr ? scheme.onErrorContainer : Colors.white,
                    height: 1.5,
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
