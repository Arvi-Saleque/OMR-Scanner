import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';

import '../models/self_exam.dart';
import 'site_state.dart' show SiteState;
import 'analytics.dart';

/// Student mode ("আমি ছাত্র"): a student signs in with their Shifat's Tale
/// account, sees the self exams their batch was given, scans the answer
/// sheet from the PDF's last page and gets the marks and right answers from
/// the website at once. Teacher mode is untouched; the two never share a
/// sign-in. A sheet that could not be sent waits on the phone and is sent
/// again on the next refresh.
class StudentState extends ChangeNotifier {
  StudentState._();
  static final instance = StudentState._();

  /// Whether the app opens in student mode.
  bool studentMode = false;
  String? siteUrl;
  String? name;
  String? code;
  String? _token;
  final List<SelfExam> exams = [];
  final List<PendingSheet> pending = [];
  DateTime? lastSync;
  bool syncing = false;
  String? syncError;
  File? _file;

  bool get signedIn => _token != null && siteUrl != null;

  Future<void> load() async {
    try {
      final dir = await getApplicationDocumentsDirectory();
      _file = File('${dir.path}/omr_student.json');
      if (await _file!.exists()) {
        final j = jsonDecode(await _file!.readAsString()) as Map<String, dynamic>;
        studentMode = j['studentMode'] as bool? ?? false;
        siteUrl = j['siteUrl'] as String?;
        name = j['name'] as String?;
        code = j['code'] as String?;
        _token = j['token'] as String?;
        lastSync = DateTime.tryParse(j['lastSync'] as String? ?? '');
        for (final e in j['exams'] as List? ?? const []) {
          try {
            exams.add(SelfExam.fromJson(e as Map<String, dynamic>));
          } catch (err) {
            debugPrint('skipping saved self exam: $err');
          }
        }
        for (final p in j['pending'] as List? ?? const []) {
          try {
            pending.add(PendingSheet.fromJson(p as Map<String, dynamic>));
          } catch (err) {
            debugPrint('skipping saved sheet: $err');
          }
        }
      }
    } catch (e) {
      debugPrint('could not load student data: $e');
    }
    notifyListeners();
    if (studentMode && signedIn) unawaited(refresh());
  }

  Future<void> _save() async {
    final f = _file;
    if (f == null) return;
    final tmp = File('${f.path}.tmp');
    await tmp.writeAsString(jsonEncode({
      'version': 1,
      'studentMode': studentMode,
      'siteUrl': siteUrl,
      'name': name,
      'code': code,
      'token': _token,
      'lastSync': lastSync?.toIso8601String(),
      'exams': [for (final e in exams) e.toJson()],
      'pending': [for (final p in pending) p.toJson()],
    }));
    await tmp.rename(f.path);
  }

  void _changed() {
    notifyListeners();
    _save();
  }

  void setStudentMode(bool on) {
    studentMode = on;
    _changed();
    if (on && signedIn) unawaited(refresh());
  }

  /// The address to offer on the sign-in screen: the last one used, or the
  /// website this phone is paired with in teacher mode.
  String get suggestedSite => siteUrl ?? SiteState.instance.siteUrl ?? '';

  /// [login] is the student's site email or student ID. The website turns an
  /// ID into the account's email. `email` is sent too when it is one, so a
  /// website that has not got ID sign-in yet still takes it.
  Future<void> signIn(String url, String login, String password, String deviceName) async {
    final base = SiteState.normalizeUrl(url);
    if (base == null) throw const StudentException('ওয়েবসাইটের ঠিকানা ঠিক নেই (https:// দিয়ে)।');
    final id = login.trim();
    final res = await _request('POST', base, '/api/omr/v1/student/login', body: {
      'login': id,
      if (id.contains('@')) 'email': id,
      'password': password,
      'deviceName': deviceName.trim(),
    });
    if (res.status != 200) {
      throw StudentException(switch (res.status) {
        404 => 'এই ওয়েবসাইটে এখনো ছাত্র মোড নেই।',
        429 => res.message ?? 'অনেকবার চেষ্টা হয়েছে, কিছুক্ষণ পরে আবার চেষ্টা করো।',
        _ => res.message ?? 'লগইন করা যায়নি।',
      });
    }
    final token = res.json['token'];
    if (token is! String) throw const StudentException('ওয়েবসাইটের উত্তর বোঝা যায়নি।');
    if (siteUrl != base) {
      exams.clear();
      pending.clear();
    }
    siteUrl = base;
    _token = token;
    final s = res.json['student'] as Map?;
    name = s?['name'] as String?;
    code = s?['code'] as String?;
    syncError = null;
    _changed();
    Analytics.event('student_signed_in');
    await refresh();
  }

  /// Ends this phone's sign-in on the website too (best effort) and forgets
  /// the exams. Sheets not yet sent are lost, so the screen asks first.
  Future<void> signOut() async {
    final base = siteUrl, token = _token;
    _token = null;
    name = null;
    code = null;
    exams.clear();
    pending.clear();
    lastSync = null;
    syncError = null;
    _changed();
    if (base != null && token != null) {
      try {
        await _request('POST', base, '/api/omr/v1/student/logout', token: token);
      } on StudentException {
        // offline: the token expires on its own after a long idle time
      }
    }
  }

  SelfExam? examById(String id) {
    for (final e in exams) {
      if (e.id == id) return e;
    }
    return null;
  }

  List<PendingSheet> pendingOf(String examId) => pending.where((p) => p.examId == examId).toList();

  void _signedOutByServer() {
    _token = null;
    syncError = 'লগইন শেষ হয়ে গেছে। আবার লগইন করো।';
  }

  /// Downloads the self exams, then sends sheets that are waiting.
  Future<void> refresh() async {
    final base = siteUrl, token = _token;
    if (base == null || token == null || syncing) return;
    syncing = true;
    syncError = null;
    notifyListeners();
    try {
      final res = await _request('GET', base, '/api/omr/v1/student/self-exams', token: token);
      if (res.status == 401) {
        _signedOutByServer();
      } else if (res.status != 200) {
        syncError = res.message ?? 'সেলফ পরীক্ষার তালিকা আনা যায়নি।';
      } else {
        final fresh = <SelfExam>[];
        for (final e in res.json['exams'] as List? ?? const []) {
          try {
            fresh.add(SelfExam.fromJson(e as Map<String, dynamic>));
          } catch (err) {
            debugPrint('skipping self exam: $err');
          }
        }
        exams
          ..clear()
          ..addAll(fresh);
        lastSync = DateTime.now();
      }
    } on StudentException catch (e) {
      syncError = e.message;
    } finally {
      syncing = false;
      _changed();
    }
    if (signedIn) await sendPending();
  }

  /// One exam from a scanned QR, fetched when it isn't on the list yet.
  Future<SelfExam> fetchExam(String id) async {
    final base = siteUrl, token = _token;
    if (base == null || token == null) throw const StudentException('আগে লগইন করো।');
    final res = await _request('GET', base, '/api/omr/v1/student/self-exams/$id', token: token);
    if (res.status == 401) {
      _signedOutByServer();
      _changed();
      throw StudentException(syncError!);
    }
    if (res.status != 200) throw StudentException(res.message ?? 'সেলফ পরীক্ষাটা পাওয়া যায়নি।');
    final exam = SelfExam.fromJson(res.json['exam'] as Map<String, dynamic>);
    exams
      ..removeWhere((e) => e.id == exam.id)
      ..insert(0, exam);
    _changed();
    return exam;
  }

  static String newClientId() {
    final r = Random.secure();
    return List.generate(24, (_) => r.nextInt(16).toRadixString(16)).join();
  }

  /// Keeps the sheet on the phone, sends it, and returns the marked result.
  /// Throws [StudentOffline] when the website can't be reached (the sheet
  /// waits and goes on the next refresh) and [StudentException] when the
  /// website refused it.
  Future<SelfResult> submit(SelfExam exam, List<int> answers) async {
    final sheet = PendingSheet(clientId: newClientId(), examId: exam.id, examTitle: exam.title, answers: answers);
    pending.insert(0, sheet);
    _changed();
    Analytics.event('self_exam_submitted');
    return _send(sheet, exam.title);
  }

  Future<SelfResult> _send(PendingSheet sheet, String examTitle) async {
    final base = siteUrl, token = _token;
    if (base == null || token == null) throw const StudentException('আগে লগইন করো।');
    final _Response res;
    try {
      res = await _request('POST', base, '/api/omr/v1/student/self-exams/${sheet.examId}/attempts',
          token: token, body: {'clientId': sheet.clientId, 'answers': sheet.answers});
    } on StudentException {
      throw const StudentOffline();
    }
    if (res.status == 401) {
      _signedOutByServer();
      _changed();
      throw StudentException(syncError!);
    }
    if (res.status == 400 || res.status == 404 || res.status == 409) {
      sheet.refused = res.message ?? 'ওয়েবসাইট এই শিট নেয়নি।';
      _changed();
      throw StudentException(sheet.refused!);
    }
    if (res.status != 200) throw const StudentOffline();
    final result = SelfResult.fromJson(res.json, examTitle: examTitle);
    pending.remove(sheet);
    _changed();
    unawaited(_refreshQuietly());
    return result;
  }

  Future<void> _refreshQuietly() async {
    try {
      await refresh();
    } catch (_) {}
  }

  bool _sending = false;

  /// Sends every waiting sheet; refused ones stay until removed.
  Future<void> sendPending() async {
    if (_sending) return;
    _sending = true;
    try {
      for (final p in List.of(pending)) {
        if (p.refused != null) continue;
        try {
          await _send(p, p.examTitle);
        } on StudentOffline {
          return;
        } on StudentException {
          if (!signedIn) return;
        }
      }
    } finally {
      _sending = false;
    }
  }

  void removePending(PendingSheet p) {
    pending.remove(p);
    _changed();
  }

  /// A sheet sent earlier, with its right answers.
  Future<SelfResult> attempt(String attemptId, String examTitle) async {
    final base = siteUrl, token = _token;
    if (base == null || token == null) throw const StudentException('আগে লগইন করো।');
    final res = await _request('GET', base, '/api/omr/v1/student/attempts/$attemptId', token: token);
    if (res.status == 401) {
      _signedOutByServer();
      _changed();
      throw StudentException(syncError!);
    }
    if (res.status != 200) throw StudentException(res.message ?? 'ফলাফল আনা যায়নি।');
    return SelfResult.fromJson(res.json, examTitle: examTitle);
  }

  Future<_Response> _request(String method, String base, String path,
      {String? token, Map<String, dynamic>? body}) async {
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 15);
    try {
      final req = await client.openUrl(method, Uri.parse('$base$path')).timeout(const Duration(seconds: 20));
      req.headers.set(HttpHeaders.acceptHeader, 'application/json');
      if (token != null) req.headers.set(HttpHeaders.authorizationHeader, 'Bearer $token');
      if (body != null) {
        req.headers.contentType = ContentType.json;
        req.add(utf8.encode(jsonEncode(body)));
      }
      final resp = await req.close().timeout(const Duration(seconds: 60));
      final text = await resp.transform(utf8.decoder).join();
      Map<String, dynamic> json = const {};
      try {
        final decoded = jsonDecode(text);
        if (decoded is Map<String, dynamic>) json = decoded;
      } catch (_) {}
      return _Response(resp.statusCode, json);
    } catch (e) {
      debugPrint('student request failed: $e');
      throw const StudentException('ওয়েবসাইটে পৌঁছানো যায়নি। ইন্টারনেট দেখে আবার চেষ্টা করো।');
    } finally {
      client.close();
    }
  }
}

class _Response {
  final int status;
  final Map<String, dynamic> json;
  const _Response(this.status, this.json);
  String? get message => json['message'] as String?;
}

class StudentException implements Exception {
  final String message;
  const StudentException(this.message);
  @override
  String toString() => message;
}

/// The website could not be reached; the sheet waits on the phone.
class StudentOffline extends StudentException {
  const StudentOffline() : super('ইন্টারনেট পাওয়া যায়নি। শিটটা ফোনে রাখা আছে, ইন্টারনেট পেলে আবার পাঠাবে।');
}
