import 'dart:io';

import 'package:flutter/services.dart';
import 'package:google_mlkit_document_scanner/google_mlkit_document_scanner.dart';

/// Google's document scanner (ML Kit, from Play services), the same kind of
/// flow as CamScanner: it finds the page's edges in the live view, takes the
/// photo by itself once the page is steady, straightens and crops it, and can
/// take photos from the gallery too. Several papers can be scanned in a row.
///
/// Returns each page as JPEG bytes, an empty list when the teacher backed
/// out, or null when the scanner is not available on this phone (no Play
/// services, or it failed to start): use the app's own camera then.
Future<List<Uint8List>?> scanDocuments({int pageLimit = 30}) async {
  if (!Platform.isAndroid) return null;
  final scanner = DocumentScanner(
    options: DocumentScannerOptions(
      documentFormats: const {DocumentFormat.jpeg},
      pageLimit: pageLimit,
      // crop and rotate only: filters (black and white, clean-up) could
      // lighten or wipe out a pupil's pen marks
      mode: ScannerMode.base,
      isGalleryImport: true,
    ),
  );
  try {
    final result = await scanner.scanDocument();
    final pages = <Uint8List>[];
    for (final path in result.images ?? const <String>[]) {
      final file = File(path.startsWith('file:') ? Uri.parse(path).toFilePath() : path);
      pages.add(await file.readAsBytes());
      try {
        await file.delete();
      } on FileSystemException {
        // left in the app's cache; Android clears it
      }
    }
    return pages;
  } on PlatformException catch (e) {
    if (e.message == 'Operation cancelled') return const [];
    return null;
  } on MissingPluginException {
    return null;
  } finally {
    await scanner.close();
  }
}
