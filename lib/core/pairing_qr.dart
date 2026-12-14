/// The pairing QR that the website's "Scanner phones" panel shows:
///
///   omrscanner://pair?site=https%3A%2F%2Fexample.com&code=ABCD2345
///
/// It carries the website's address and the one-time pairing code, so the
/// teacher types neither. The website builds it in
/// `src/lib/omr/pairing-qr.ts`; change both together.
library;

class PairingQr {
  final String site;
  final String code;
  const PairingQr(this.site, this.code);

  /// "ABCD2345" -> "ABCD-2345", as the website shows it.
  String get formattedCode => code.length == 8 ? '${code.substring(0, 4)}-${code.substring(4)}' : code;
}

const pairingCodeLength = 8;

/// The site and code from a scanned QR, or null when it is not a pairing QR.
PairingQr? parsePairingQr(String? raw) {
  if (raw == null) return null;
  final uri = Uri.tryParse(raw.trim());
  if (uri == null || uri.scheme != 'omrscanner' || uri.host != 'pair') return null;
  final site = uri.queryParameters['site']?.trim() ?? '';
  final code = (uri.queryParameters['code'] ?? '').toUpperCase().replaceAll(RegExp(r'[^A-Z0-9]'), '');
  final siteUri = Uri.tryParse(site);
  if (siteUri == null || siteUri.scheme != 'https' || siteUri.host.isEmpty) return null;
  if (code.length != pairingCodeLength) return null;
  return PairingQr(site, code);
}
