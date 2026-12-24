import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';

import '../core/centre_code.dart';

class CentreLookupException implements Exception {
  final String message;
  const CentreLookupException(this.message);
  @override
  String toString() => message;
}

/// Asks Effy Tech's website which coaching centre a code belongs to.
Future<Centre> lookupCentre(String code) async {
  final client = HttpClient()..connectionTimeout = const Duration(seconds: 15);
  try {
    final uri = Uri(scheme: 'https', host: centreLookupHost, path: '/api/omr/centre/$code');
    final req = await client.getUrl(uri).timeout(const Duration(seconds: 20));
    req.headers.set(HttpHeaders.acceptHeader, 'application/json');
    final resp = await req.close().timeout(const Duration(seconds: 20));
    final text = await resp.transform(utf8.decoder).join();
    if (resp.statusCode == 404) throw const CentreLookupException('এই কোডে কোনো কোচিং পাওয়া যায়নি। কোডটা আবার দেখুন।');
    Map<String, dynamic> json = const {};
    try {
      final decoded = jsonDecode(text);
      if (decoded is Map<String, dynamic>) json = decoded;
    } catch (_) {}
    final centre = resp.statusCode == 200 ? parseCentreAnswer(code, json) : null;
    if (centre == null) throw const CentreLookupException('কোচিংয়ের কোড এখন যাচাই করা যাচ্ছে না। একটু পরে আবার চেষ্টা করুন।');
    return centre;
  } on CentreLookupException {
    rethrow;
  } catch (e) {
    debugPrint('centre lookup failed: $e');
    throw const CentreLookupException('কোড যাচাই করা যায়নি। ইন্টারনেট দেখে আবার চেষ্টা করুন।');
  } finally {
    client.close(force: true);
  }
}
