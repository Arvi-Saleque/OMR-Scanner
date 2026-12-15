import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:image/image.dart' as img;
import 'package:path_provider/path_provider.dart';

import '../core/scan/gray_image.dart';
import '../models/hand_exam.dart';
import 'analytics.dart';

/// Handwritten roll/marks exams, saved to their own JSON file after every
/// change (same pattern as [AppState]).
class HandState extends ChangeNotifier {
  HandState._();
  static final instance = HandState._();

  final List<HandExam> exams = [];
  File? _file;
  Directory? _images;
  final _rand = Random();

  Future<void> load() async {
    try {
      final dir = await getApplicationDocumentsDirectory();
      _file = File('${dir.path}/omr_hand.json');
      _images = Directory('${dir.path}/hand_stickers');
      if (await _file!.exists()) {
        final j = jsonDecode(await _file!.readAsString()) as Map<String, dynamic>;
        exams
          ..clear()
          ..addAll([for (final e in j['exams'] as List) HandExam.fromJson(e as Map<String, dynamic>)]);
      }
    } catch (e) {
      debugPrint('could not load handwritten exams: $e');
    }
    notifyListeners();
  }

  Future<void> _save() async {
    final f = _file;
    if (f == null) return;
    final tmp = File('${f.path}.tmp');
    await tmp.writeAsString(jsonEncode({
      'version': 1,
      'exams': [for (final e in exams) e.toJson()],
    }));
    await tmp.rename(f.path);
  }

  void changed() {
    notifyListeners();
    _save();
  }

  String newId() =>
      '${DateTime.now().millisecondsSinceEpoch.toRadixString(36)}${_rand.nextInt(1 << 20).toRadixString(36)}';

  HandExam createExam(String title, int? fullMarks) {
    final e = HandExam(id: newId(), title: title, fullMarks: fullMarks);
    exams.insert(0, e);
    changed();
    Analytics.event('exam_created', {'mode': 'handwritten'});
    return e;
  }

  void deleteExam(HandExam e) {
    exams.remove(e);
    for (final r in e.records) {
      _deleteImage(r);
    }
    changed();
  }

  /// Saves a scanned sticker. With [replace], earlier records of the same
  /// roll are removed. Returns the saved record.
  Future<HandRecord> saveRecord(HandExam exam,
      {required String roll, required int marks, required int editedCells, GrayImage? sticker, bool replace = false}) async {
    final id = newId();
    String? path;
    final dir = _images;
    if (sticker != null && dir != null) {
      try {
        await dir.create(recursive: true);
        final f = File('${dir.path}/$id.png');
        await f.writeAsBytes(encodeGrayPng(sticker), flush: true);
        path = f.path;
      } catch (e) {
        debugPrint('could not keep sticker picture: $e');
      }
    }
    if (replace) {
      for (final r in exam.records.where((r) => r.roll == roll).toList()) {
        exam.records.remove(r);
        _deleteImage(r);
      }
    }
    final rec = HandRecord(id: id, roll: roll, marks: marks, editedCells: editedCells, imagePath: path);
    exam.records.insert(0, rec);
    changed();
    Analytics.event('sheet_scanned', {'mode': 'handwritten'});
    return rec;
  }

  void updateRecord(HandRecord r, {required String roll, required int marks}) {
    if (r.roll != roll || r.marks != marks) r.editedCells += 1;
    r
      ..roll = roll
      ..marks = marks;
    changed();
  }

  void deleteRecord(HandExam exam, HandRecord r) {
    exam.records.remove(r);
    _deleteImage(r);
    changed();
  }

  void _deleteImage(HandRecord r) {
    final p = r.imagePath;
    if (p == null) return;
    File(p).delete().catchError((Object _) => File(p));
  }
}

/// PNG of a grayscale picture.
Uint8List encodeGrayPng(GrayImage g) {
  final im = img.Image.fromBytes(
      width: g.width, height: g.height, bytes: Uint8List.fromList(g.data).buffer, numChannels: 1, rowStride: g.width);
  return img.encodePng(im);
}
