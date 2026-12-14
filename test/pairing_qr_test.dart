import 'package:flutter_test/flutter_test.dart';
import 'package:omr_scanner/core/pairing_qr.dart';
import 'package:omr_scanner/services/device_name.dart';

void main() {
  group('pairing QR', () {
    test('reads the site and code the website puts in the QR', () {
      // Same text as the website's tests/pairing-qr.test.ts.
      final qr = parsePairingQr('omrscanner://pair?site=https%3A%2F%2Fexample.com&code=ABCD2345')!;
      expect(qr.site, 'https://example.com');
      expect(qr.code, 'ABCD2345');
      expect(qr.formattedCode, 'ABCD-2345');
    });

    test('tolerates a dashed or lower-case code', () {
      expect(parsePairingQr('omrscanner://pair?site=https://a.b&code=abcd-2345')!.code, 'ABCD2345');
    });

    test('refuses anything else', () {
      for (final raw in [
        null,
        '',
        'https://example.com',
        'omrscanner://pair?site=http%3A%2F%2Fexample.com&code=ABCD2345', // not https
        'omrscanner://pair?site=https%3A%2F%2Fexample.com&code=ABC', // short code
        'omrscanner://pair?code=ABCD2345', // no site
        'omrscanner://other?site=https%3A%2F%2Fexample.com&code=ABCD2345',
        'otherapp://pair?site=https%3A%2F%2Fexample.com&code=ABCD2345',
      ]) {
        expect(parsePairingQr(raw), isNull, reason: '$raw');
      }
    });
  });

  test('phone name from maker and model', () {
    expect(phoneName('samsung', 'SM-A155F'), 'Samsung SM-A155F');
    expect(phoneName('Xiaomi', 'Xiaomi 13'), 'Xiaomi 13');
    expect(phoneName('', 'Pixel 7'), 'Pixel 7');
    expect(phoneName('vivo', ''), 'Vivo');
    expect(phoneName('', ''), '');
  });
}
