import 'dart:io';

import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:share_plus/share_plus.dart';

import '../core/result_export.dart';
import '../models/exam.dart';
import '../ui/text_rasterizer.dart';

String _baseName(Exam e) {
  final t = '${e.config.examTitle}_${e.config.subject}'
      .replaceAll(RegExp(r'[\\/:*?"<>|\s]+'), '_')
      .replaceAll(RegExp(r'_+'), '_');
  return 'ফলাফল_${t}_${e.config.examId}';
}

Future<File> _write(String name, Uint8List bytes) async {
  final dir = await getTemporaryDirectory();
  final f = File('${dir.path}/$name');
  await f.writeAsBytes(bytes, flush: true);
  return f;
}

/// Builds the result file and opens the share sheet (WhatsApp, Drive,
/// Files/Downloads, email ...).
Future<void> shareResults(Exam exam, {required bool pdf}) async {
  final File file;
  if (pdf) {
    final regular = pw.Font.ttf(await rootBundle.load('assets/fonts/NotoSansBengali-Regular.ttf'));
    final bold = pw.Font.ttf(await rootBundle.load('assets/fonts/NotoSansBengali-Bold.ttf'));
    file = await _write('${_baseName(exam)}.pdf',
        await buildResultPdf(exam, regular: regular, bold: bold, rasterize: rasterizeLabel));
  } else {
    file = await _write('${_baseName(exam)}.xlsx', buildResultXlsx(exam));
  }
  await SharePlus.instance.share(ShareParams(
    files: [XFile(file.path)],
    subject: '${exam.config.examTitle} ফলাফল',
  ));
}
