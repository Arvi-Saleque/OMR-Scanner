import 'package:material_ui/material_ui.dart';
import 'package:mobile_scanner/mobile_scanner.dart';

import '../../core/pairing_qr.dart';
import '../theme/app_tokens.dart';

/// Camera view that reads the pairing QR from the website's "Scanner phones"
/// panel and returns its [PairingQr].
class PairQrScanScreen extends StatefulWidget {
  const PairQrScanScreen({super.key});
  @override
  State<PairQrScanScreen> createState() => _PairQrScanScreenState();
}

class _PairQrScanScreenState extends State<PairQrScanScreen> {
  final _controller = MobileScannerController(formats: const [BarcodeFormat.qrCode]);
  bool _done = false;
  String? _wrongQr;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _onDetect(BarcodeCapture capture) {
    if (_done) return;
    for (final b in capture.barcodes) {
      final qr = parsePairingQr(b.rawValue);
      if (qr != null) {
        _done = true;
        Navigator.pop(context, qr);
        return;
      }
    }
    if (capture.barcodes.isNotEmpty && _wrongQr == null) {
      setState(() => _wrongQr = 'এটা ফোন জোড়া লাগানোর QR না। ওয়েবসাইটের "Pair a phone" চাপলে যে QR আসে সেটা ধরুন।');
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final t = Theme.of(context).textTheme;
    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        title: const Text('QR স্ক্যান করুন'),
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
            errorBuilder: (context, error) => _CameraError(error: error),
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
                  color: _wrongQr != null ? scheme.errorContainer : Colors.black.withValues(alpha: 0.7),
                  borderRadius: AppRadius.card,
                ),
                child: Text(
                  _wrongQr ?? 'কম্পিউটারে ওয়েবসাইটের OMR পাতায় "Pair a phone" চাপুন, তারপর QR-টা এই ঘরের মধ্যে ধরুন।',
                  textAlign: TextAlign.center,
                  style: t.bodyLarge?.copyWith(
                    color: _wrongQr != null ? scheme.onErrorContainer : Colors.white,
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

class _CameraError extends StatelessWidget {
  final MobileScannerException error;
  const _CameraError({required this.error});

  @override
  Widget build(BuildContext context) {
    final denied = error.errorCode == MobileScannerErrorCode.permissionDenied;
    return ColoredBox(
      color: Theme.of(context).colorScheme.surface,
      child: Center(
        child: Padding(
          padding: const EdgeInsets.all(AppSpace.xxxl),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Icon(Icons.no_photography_outlined, size: 48, color: Theme.of(context).colorScheme.primary),
            const SizedBox(height: AppSpace.lg),
            Text(
              denied
                  ? 'ক্যামেরার অনুমতি দেওয়া নেই। ফোনের সেটিংসে এই অ্যাপকে ক্যামেরার অনুমতি দিন, অথবা ফিরে গিয়ে কোড হাতে লিখুন।'
                  : 'ক্যামেরা চালু করা যায়নি। ফিরে গিয়ে কোড হাতে লিখুন।',
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.bodyLarge,
            ),
            const SizedBox(height: AppSpace.xl),
            FilledButton(
              style: FilledButton.styleFrom(minimumSize: const Size(160, 48)),
              onPressed: () => Navigator.pop(context),
              child: const Text('কোড হাতে লিখুন'),
            ),
          ]),
        ),
      ),
    );
  }
}
