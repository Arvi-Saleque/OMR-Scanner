import 'package:flutter_test/flutter_test.dart';
import 'package:omr_scanner/core/centre_code.dart';

void main() {
  test('a code is told apart from a website address', () {
    expect(centreCodeOf('basicmath'), 'BASICMATH');
    expect(centreCodeOf(' Basic-Math '), 'BASICMATH');
    expect(centreCodeOf('SHIFAT'), 'SHIFAT');
    expect(centreCodeOf('basicmathkhl.com'), isNull);
    expect(centreCodeOf('https://www.shifatstales.com'), isNull);
    expect(centreCodeOf('ab'), isNull);
    expect(centreCodeOf(''), isNull);
  });

  test('only a matching, plain https answer is trusted', () {
    final ok = parseCentreAnswer('BASICMATH', {
      'ok': true,
      'centre': {'code': 'BASICMATH', 'name': 'Basic Math', 'site': 'https://www.basicmathkhl.com'},
    });
    expect(ok?.site, 'https://www.basicmathkhl.com');
    expect(ok?.name, 'Basic Math');
    expect(ok?.host, 'www.basicmathkhl.com');
    Map<String, dynamic> answer(String code, String site) => {'ok': true, 'centre': {'code': code, 'name': 'X', 'site': site}};
    expect(parseCentreAnswer('BASICMATH', answer('SHIFAT', 'https://www.shifatstales.com')), isNull, reason: 'another code');
    expect(parseCentreAnswer('BASICMATH', answer('BASICMATH', 'http://www.basicmathkhl.com')), isNull, reason: 'not https');
    expect(parseCentreAnswer('BASICMATH', answer('BASICMATH', 'https://evil.test/login')), isNull, reason: 'a path');
    expect(parseCentreAnswer('BASICMATH', {'ok': false}), isNull);
  });
}
