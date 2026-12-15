import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';

import '../models/site_cq_exam.dart';
import '../models/site_exam.dart';
import 'analytics.dart';

/// The API version of the website that this app understands.
const siteApiVersion = 1;

/// Shifat's Tale mode: the phone is paired with the website once (a code the
/// teacher makes on the site), downloads the exams set up for OMR, and sends
/// each scanned sheet back. The app never talks to the website's database;
/// it only calls the website's /api/omr/v1 routes with the device token.
/// Scans wait on the phone until they are sent, and are retried every minute.
class SiteState extends ChangeNotifier {
  SiteState._();
  static final instance = SiteState._();

  String? siteUrl;
  String? deviceName;
  String? teacherName;
  String? _token;
  final List<SiteExam> exams = [];
  final List<SiteScan> scans = [];

  /// Exams with CQ strips (empty on a website without them).
  final List<SiteCqExam> cqExams = [];
  final List<SiteCqScan> cqScans = [];
  DateTime? lastSync;
  bool syncing = false;
  String? syncError;
  File? _file;
  Timer? _retry;

  bool get paired => _token != null && siteUrl != null;

  Future<void> load() async {
    try {
      final dir = await getApplicationDocumentsDirectory();
      _file = File('${dir.path}/omr_site.json');
      if (await _file!.exists()) {
        final j = jsonDecode(await _file!.readAsString()) as Map<String, dynamic>;
        siteUrl = j['siteUrl'] as String?;
        deviceName = j['deviceName'] as String?;
        teacherName = j['teacherName'] as String?;
        _token = j['token'] as String?;
        lastSync = DateTime.tryParse(j['lastSync'] as String? ?? '');
        for (final e in j['exams'] as List? ?? []) {
          try {
            exams.add(SiteExam.fromJson(e as Map<String, dynamic>));
          } catch (err) {
            debugPrint('skipping saved site exam: $err');
          }
        }
        scans.addAll([for (final s in j['scans'] as List? ?? []) SiteScan.fromJson(s as Map<String, dynamic>)]);
        for (final e in j['cqExams'] as List? ?? []) {
          try {
            cqExams.add(SiteCqExam.fromJson(e as Map<String, dynamic>));
          } catch (err) {
            debugPrint('skipping saved CQ exam: $err');
          }
        }
        cqScans.addAll(
            [for (final s in j['cqScans'] as List? ?? []) SiteCqScan.fromJson(s as Map<String, dynamic>)]);
      }
    } catch (e) {
      debugPrint('could not load site data: $e');
    }
    notifyListeners();
    if (paired) unawaited(refresh());
  }

  Future<void> _save() async {
    final f = _file;
    if (f == null) return;
    final tmp = File('${f.path}.tmp');
    await tmp.writeAsString(jsonEncode({
      'version': 1,
      'siteUrl': siteUrl,
      'deviceName': deviceName,
      'teacherName': teacherName,
      'token': _token,
      'lastSync': lastSync?.toIso8601String(),
      'exams': [for (final e in exams) e.toJson()],
      'scans': [for (final s in scans) s.toJson()],
      'cqExams': [for (final e in cqExams) e.toJson()],
      'cqScans': [for (final s in cqScans) s.toJson()],
    }));
    await tmp.rename(f.path);
  }

  void _changed() {
    notifyListeners();
    _save();
  }

  /// "shifatstale.com" -> "https://shifatstale.com". Only https is accepted,
  /// because the device token travels with every request.
  static String? normalizeUrl(String input) {
    var s = input.trim();
    if (s.isEmpty) return null;
    if (!s.contains('://')) s = 'https://$s';
    final u = Uri.tryParse(s);
    if (u == null || u.scheme != 'https' || u.host.isEmpty) return null;
    return Uri(scheme: 'https', host: u.host, port: u.hasPort ? u.port : null).toString();
  }

  /// Pairs this phone with the code shown on the website's OMR Scanner page.
  Future<void> pair(String url, String code, String name) async {
    final base = normalizeUrl(url);
    if (base == null) throw const SiteException('ওয়েবসাইটের ঠিকানা ঠিক নেই (https:// দিয়ে)।');
    final res = await _request('POST', base, '/api/omr/v1/pair', body: {
      'code': code.trim(),
      'deviceName': name.trim().isEmpty ? 'OMR phone' : name.trim(),
    });
    if (res.status != 200) {
      throw SiteException(res.status == 429
          ? 'অনেকবার চেষ্টা হয়েছে, কয়েক মিনিট পরে আবার চেষ্টা করুন।'
          : res.status == 400
              ? 'কোডটা ভুল বা মেয়াদ শেষ। ওয়েবসাইটে নতুন কোড বানান।'
              : (res.message ?? 'জোড়া লাগানো যায়নি।'));
    }
    final token = res.json['token'];
    if (token is! String) throw const SiteException('ওয়েবসাইটের উত্তর বোঝা যায়নি।');
    if (siteUrl != base) {
      // another website: its exams and scans are not this one's
      exams.clear();
      scans.clear();
      cqExams.clear();
      cqScans.clear();
    }
    siteUrl = base;
    _token = token;
    deviceName = (res.json['device'] as Map?)?['name'] as String? ?? name;
    teacherName = res.json['teacherName'] as String?;
    syncError = null;
    _changed();
    Analytics.event('site_paired');
    await refresh();
  }

  /// Forgets the pairing and everything from the website on this phone.
  void unpair() {
    _retry?.cancel();
    _token = null;
    teacherName = null;
    exams.clear();
    scans.clear();
    cqExams.clear();
    cqScans.clear();
    lastSync = null;
    syncError = null;
    _changed();
  }

  int get pendingCount =>
      scans.where((s) => s.state == SiteScanState.pending).length +
      cqScans.where((s) => s.state == SiteScanState.pending).length;

  List<SiteCqScan> cqScansOf(SiteCqExam e) => cqScans.where((s) => s.examId == e.id).toList()
    ..sort((a, b) {
      final x = int.tryParse(a.roll), y = int.tryParse(b.roll);
      return x != null && y != null ? x.compareTo(y) : a.roll.compareTo(b.roll);
    });

  List<SiteScan> scansOf(SiteExam e) => scans.where((s) => s.examId == e.id).toList()
    ..sort((a, b) {
      final x = int.tryParse(a.roll), y = int.tryParse(b.roll);
      return x != null && y != null ? x.compareTo(y) : a.roll.compareTo(b.roll);
    });

  /// Downloads the exams and sends scans that are waiting.
  Future<void> refresh() async {
    final base = siteUrl, token = _token;
    if (base == null || token == null || syncing) return;
    syncing = true;
    syncError = null;
    notifyListeners();
    try {
      final res = await _request('GET', base, '/api/omr/v1/exams', token: token);
      if (res.status == 401) {
        syncError = 'ওয়েবসাইটে এই ফোনটা সরিয়ে দেওয়া হয়েছে। আবার জোড়া লাগান।';
      } else if (res.status != 200) {
        syncError = 'পরীক্ষার তালিকা আনা যায়নি।';
      } else {
        final fresh = <SiteExam>[];
        for (final e in res.json['exams'] as List? ?? []) {
          try {
            fresh.add(SiteExam.fromJson(e as Map<String, dynamic>));
          } catch (err) {
            debugPrint('skipping site exam: $err');
          }
        }
        exams
          ..clear()
          ..addAll(fresh);
        lastSync = DateTime.now();
        await _refreshCq(base, token);
      }
    } on SiteException catch (e) {
      syncError = e.message;
    } finally {
      syncing = false;
      _changed();
    }
    await uploadPending();
  }

  /// CQ exams; a website from before CQ strips answers 404, which is fine.
  Future<void> _refreshCq(String base, String token) async {
    final res = await _request('GET', base, '/api/omr/v1/cq-exams', token: token);
    if (res.status == 404) {
      cqExams.clear();
      return;
    }
    if (res.status != 200) {
      syncError = 'CQ পরীক্ষার তালিকা আনা যায়নি।';
      return;
    }
    final fresh = <SiteCqExam>[];
    for (final e in res.json['exams'] as List? ?? []) {
      try {
        fresh.add(SiteCqExam.fromJson(e as Map<String, dynamic>));
      } catch (err) {
        debugPrint('skipping CQ exam: $err');
      }
    }
    cqExams
      ..clear()
      ..addAll(fresh);
  }

  static String newScanId() {
    final r = Random.secure();
    return List.generate(24, (_) => r.nextInt(16).toRadixString(16)).join();
  }

  /// Keeps a scanned sheet on the phone, then tries to send it.
  void submit(SiteScan s) {
    scans.insert(0, s);
    _changed();
    Analytics.event('sheet_scanned', {'mode': 'site_omr'});
    unawaited(uploadPending());
  }

  void deleteScan(SiteScan s) {
    scans.remove(s);
    _changed();
  }

  /// Keeps a scanned CQ script on the phone, then tries to send it.
  void submitCq(SiteCqScan s) {
    cqScans.insert(0, s);
    _changed();
    Analytics.event('sheet_scanned', {'mode': 'site_cq'});
    unawaited(uploadPending());
  }

  void deleteCqScan(SiteCqScan s) {
    cqScans.remove(s);
    _changed();
  }

  bool _uploading = false;

  /// Sends every waiting scan, 50 at a time. A scan the website already has
  /// is not counted twice: each one carries its own id.
  Future<void> uploadPending() async {
    final base = siteUrl, token = _token;
    if (base == null || token == null || _uploading) return;
    _uploading = true;
    var offline = false;
    try {
      offline = !await _uploadAll<SiteScan>(base, token, '/api/omr/v1/scans', scans, (s) => s.state,
          (s) => s.clientScanId, (s) => s.toApi(), (s, o) => s.applyOutcome(o));
      if (!offline && syncError == null) {
        offline = !await _uploadAll<SiteCqScan>(base, token, '/api/omr/v1/cq-scans', cqScans, (s) => s.state,
            (s) => s.clientScanId, (s) => s.toApi(), (s, o) => s.applyOutcome(o));
      }
    } finally {
      _uploading = false;
    }
    _retry?.cancel();
    if (offline || (paired && pendingCount > 0 && syncError == null)) {
      _retry = Timer(const Duration(minutes: 1), uploadPending);
    }
    notifyListeners();
  }

  /// One kind of scan to one route; false when the website could not be
  /// reached or saved nothing (try again later).
  Future<bool> _uploadAll<T>(
    String base,
    String token,
    String path,
    List<T> all,
    SiteScanState Function(T) stateOf,
    String Function(T) idOf,
    Map<String, dynamic> Function(T) toApi,
    void Function(T, Map<String, dynamic>) apply,
  ) async {
    while (true) {
      final batch = all.where((s) => stateOf(s) == SiteScanState.pending).take(50).toList();
      if (batch.isEmpty) return true;
      final _Response res;
      try {
        res = await _request('POST', base, path, token: token, body: {'scans': [for (final s in batch) toApi(s)]});
      } on SiteException {
        return false;
      }
      if (res.status == 401) {
        syncError = 'ওয়েবসাইটে এই ফোনটা সরিয়ে দেওয়া হয়েছে। আবার জোড়া লাগান।';
        return true;
      }
      if (res.status != 200) return false;
      final byId = {for (final s in batch) idOf(s): s};
      var progressed = false;
      for (final o in res.json['results'] as List? ?? []) {
        if (o is! Map<String, dynamic>) continue;
        final s = byId[o['clientScanId']];
        if (s == null) continue;
        apply(s, o);
        if (stateOf(s) != SiteScanState.pending) progressed = true;
      }
      _changed();
      if (!progressed) return false;
    }
  }

  /// Sends refused scans again (after the teacher opened scanning, say).
  Future<void> retryRefused() async {
    for (final s in scans) {
      if (s.state == SiteScanState.refused) s.state = SiteScanState.pending;
    }
    for (final s in cqScans) {
      if (s.state == SiteScanState.refused) s.state = SiteScanState.pending;
    }
    _changed();
    await uploadPending();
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
      final version = int.tryParse(resp.headers.value('x-omr-api-version') ?? '');
      if (resp.statusCode == 200 && version != null && version > siteApiVersion) {
        throw const SiteException('ওয়েবসাইট নতুন হয়েছে, অ্যাপের নতুন APK নিন।');
      }
      return _Response(resp.statusCode, json);
    } on SiteException {
      rethrow;
    } catch (e) {
      debugPrint('site request failed: $e');
      throw const SiteException('ওয়েবসাইটে পৌঁছানো যায়নি। ইন্টারনেট দেখে আবার চেষ্টা করুন।');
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

class SiteException implements Exception {
  final String message;
  const SiteException(this.message);
  @override
  String toString() => message;
}
