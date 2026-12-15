import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../models/online_exam.dart';
import 'analytics.dart';

/// Effy Tech's Supabase project, given at build time:
///   flutter build apk --dart-define=SUPABASE_URL=... --dart-define=SUPABASE_ANON_KEY=...
/// The anon (publishable) key is public; every table is protected by RLS.
const supabaseUrl = String.fromEnvironment('SUPABASE_URL');
const supabaseAnonKey = String.fromEnvironment('SUPABASE_ANON_KEY');
bool get cloudConfigured => supabaseUrl.isNotEmpty && supabaseAnonKey.isNotEmpty;

/// Question-paper mode: the teacher's account, the exams made on the website
/// (kept on the phone so scanning works offline) and scanned results waiting
/// to be uploaded. Saved to a JSON file after every change.
class OnlineState extends ChangeNotifier {
  OnlineState._();
  static final instance = OnlineState._();

  String? teacherName;
  final List<OnlineExam> exams = [];
  final List<PaperResult> results = [];
  DateTime? lastSync;
  bool syncing = false;
  String? syncError;
  String _deviceId = '';
  File? _file;
  Timer? _retry;

  SupabaseClient? get _client => cloudConfigured ? Supabase.instance.client : null;
  bool get signedIn => _client?.auth.currentUser != null && teacherName != null;

  Future<void> load() async {
    if (cloudConfigured) {
      try {
        await Supabase.initialize(url: supabaseUrl, publishableKey: supabaseAnonKey);
      } catch (e) {
        debugPrint('supabase init failed: $e');
      }
    }
    try {
      final dir = await getApplicationDocumentsDirectory();
      _file = File('${dir.path}/omr_online.json');
      if (await _file!.exists()) {
        final j = jsonDecode(await _file!.readAsString()) as Map<String, dynamic>;
        teacherName = j['teacherName'] as String?;
        _deviceId = j['deviceId'] as String? ?? '';
        lastSync = DateTime.tryParse(j['lastSync'] as String? ?? '');
        exams.addAll([for (final e in j['exams'] as List? ?? []) OnlineExam.fromRow(e as Map<String, dynamic>)]);
        results.addAll([for (final r in j['results'] as List? ?? []) PaperResult.fromJson(r as Map<String, dynamic>)]);
      }
    } catch (e) {
      debugPrint('could not load online data: $e');
    }
    if (_deviceId.isEmpty) {
      final r = Random.secure();
      _deviceId = List.generate(16, (_) => r.nextInt(16).toRadixString(16)).join();
    }
    // a session can expire while the app is closed
    if (_client?.auth.currentUser == null) teacherName = null;
    notifyListeners();
    if (signedIn) unawaited(refresh());
  }

  Future<void> _save() async {
    final f = _file;
    if (f == null) return;
    final tmp = File('${f.path}.tmp');
    await tmp.writeAsString(jsonEncode({
      'version': 1,
      'teacherName': teacherName,
      'deviceId': _deviceId,
      'lastSync': lastSync?.toIso8601String(),
      'exams': [for (final e in exams) e.toRow()],
      'results': [for (final r in results) r.toJson()],
    }));
    await tmp.rename(f.path);
  }

  void _changed() {
    notifyListeners();
    _save();
  }

  /// Signs in with the same account as the website. Only teachers added to
  /// the question set tool get in.
  Future<void> signIn(String email, String password) async {
    final c = _client;
    if (c == null) throw const OnlineException('এই অ্যাপে অনলাইন সংযোগ সেট করা নেই।');
    try {
      await c.auth.signInWithPassword(email: email.trim(), password: password);
    } on AuthException {
      throw const OnlineException('ইমেইল বা পাসওয়ার্ড ঠিক নেই।');
    } catch (_) {
      throw const OnlineException('লগইন করা যায়নি। ইন্টারনেট দেখে আবার চেষ্টা করুন।');
    }
    final uid = c.auth.currentUser!.id;
    final Map<String, dynamic>? row;
    try {
      row = await c.from('qs_teachers').select('display_name, is_active').eq('user_id', uid).maybeSingle();
    } catch (_) {
      await c.auth.signOut();
      throw const OnlineException('লগইন করা যায়নি। ইন্টারনেট দেখে আবার চেষ্টা করুন।');
    }
    if (row == null || row['is_active'] != true) {
      await c.auth.signOut();
      throw const OnlineException('এই অ্যাকাউন্টটা প্রশ্ন সেট টুলে শিক্ষক হিসেবে যোগ করা নেই।');
    }
    teacherName = row['display_name'] as String;
    _changed();
    await refresh();
  }

  /// Signs out and forgets this teacher's exams and results on this phone
  /// (the screen warns first when some are not uploaded yet).
  Future<void> signOut() async {
    try {
      await _client?.auth.signOut();
    } catch (_) {}
    teacherName = null;
    exams.clear();
    results.clear();
    lastSync = null;
    _changed();
  }

  int get pendingCount => results.where((r) => r.state != UploadState.uploaded).length;

  /// Downloads the exams (open and closed) and uploads waiting results.
  Future<void> refresh() async {
    final c = _client;
    if (c == null || !signedIn || syncing) return;
    syncing = true;
    syncError = null;
    notifyListeners();
    try {
      final rows = await c
          .from('qs_exams')
          .select('id, code, title, subject, class_name, question_count, set_count, status, created_at, '
              'qs_exam_sets(set_index, set_label, answer_key, layout)')
          .inFilter('status', ['ready', 'closed'])
          .order('created_at', ascending: false)
          .limit(100);
      final fresh = <OnlineExam>[];
      for (final r in rows) {
        try {
          fresh.add(OnlineExam.fromRow(r));
        } catch (e) {
          debugPrint('skipping exam ${r['code']}: $e');
        }
      }
      exams
        ..clear()
        ..addAll(fresh);
      lastSync = DateTime.now();
    } on PostgrestException catch (e) {
      syncError = e.code == 'PGRST301' || e.code == '401'
          ? 'লগইনের মেয়াদ শেষ। আবার লগইন করুন।'
          : 'পরীক্ষার তালিকা আনা যায়নি।';
    } catch (_) {
      syncError = 'ইন্টারনেট নেই। আগের নামানো পরীক্ষা দিয়ে স্ক্যান করা যাবে।';
    } finally {
      syncing = false;
      _changed();
    }
    await uploadPending();
  }

  /// Saves a scanned paper on the phone, then tries to upload it. Replaces an
  /// earlier scan of the same roll in the same exam; returns true if it did.
  bool saveResult(PaperResult r) {
    final i = results.indexWhere((x) => x.examId == r.examId && x.roll == r.roll);
    if (i >= 0) {
      results[i] = r;
    } else {
      results.insert(0, r);
    }
    _changed();
    Analytics.event('sheet_scanned', {'mode': 'question_paper'});
    unawaited(uploadPending());
    return i >= 0;
  }

  void deleteResult(PaperResult r) {
    results.remove(r);
    _changed();
  }

  bool _uploading = false;

  /// Uploads every result not uploaded yet. Results that fail for lack of
  /// internet stay pending and are retried a minute later.
  Future<void> uploadPending() async {
    final c = _client;
    if (c == null || !signedIn || _uploading) return;
    _uploading = true;
    var offline = false;
    try {
      for (final r in results.where((r) => r.state != UploadState.uploaded).toList()) {
        final row = {
          'set_index': r.setIndex,
          'answers': r.answers,
          'reviewed_count': r.reviewed,
          'scanned_at': r.scannedAt.toUtc().toIso8601String(),
          'device_id': _deviceId,
        };
        try {
          try {
            await c.from('qs_results').insert({'exam_id': r.examId, 'roll': r.roll, ...row});
          } on PostgrestException catch (e) {
            if (e.code != '23505') rethrow;
            // this roll was scanned before (maybe on another phone): the newer scan wins
            await c.from('qs_results').update(row).eq('exam_id', r.examId).eq('roll', r.roll);
          }
          r
            ..state = UploadState.uploaded
            ..error = null;
        } on PostgrestException catch (e) {
          r
            ..state = UploadState.failed
            ..error = e.code == '23514' && e.message.contains('not open')
                ? 'ওয়েবসাইটে এই পরীক্ষার স্ক্যান বন্ধ করা আছে।'
                : 'আপলোড হয়নি (${e.code ?? 'error'})।';
        } on SocketException {
          offline = true;
          break;
        } catch (e) {
          offline = true;
          debugPrint('upload failed: $e');
          break;
        }
        _changed();
      }
    } finally {
      _uploading = false;
    }
    _retry?.cancel();
    if (offline || results.any((r) => r.state == UploadState.pending)) {
      _retry = Timer(const Duration(minutes: 1), uploadPending);
    }
    notifyListeners();
  }

  /// Tries failed uploads again (after the teacher reopened scanning, say).
  Future<void> retryFailed() async {
    for (final r in results) {
      if (r.state == UploadState.failed) r.state = UploadState.pending;
    }
    _changed();
    await uploadPending();
  }

  List<PaperResult> resultsOf(OnlineExam e) => results.where((r) => r.examId == e.id).toList()
    ..sort((a, b) {
      final x = int.tryParse(a.roll), y = int.tryParse(b.roll);
      return x != null && y != null ? x.compareTo(y) : a.roll.compareTo(b.roll);
    });
}

class OnlineException implements Exception {
  final String message;
  const OnlineException(this.message);
  @override
  String toString() => message;
}
