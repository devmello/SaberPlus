import 'package:flutter/services.dart';
import 'package:google_mlkit_document_scanner/google_mlkit_document_scanner.dart'
    as scanner;
import 'package:google_mlkit_text_recognition/google_mlkit_text_recognition.dart'
    as ocr;
import 'package:logging/logging.dart';
import 'package:saber/data/scan/scan_backend.dart';

/// Scans pages with the Google ML Kit document scanner (Android only).
///
/// The scanner (camera, edge detection, crop, deskew, filters) runs in
/// Google Play services, which downloads it the first time it's used.
/// It works on the device, and the app doesn't need the camera permission.
///
/// This and [MlKitImageTextRecognizer] are the only code that uses these
/// ML Kit plugins, so a build without proprietary dependencies only needs
/// to drop this file and its use in `scan_backend.dart`.
class MlKitPageScanner implements PageScanner {
  static final log = Logger('MlKitPageScanner');

  /// The most pages one scan can have.
  static const maxPages = 20;

  @override
  bool get isAvailable => true;

  @override
  Future<List<String>> scanPages() async {
    final documentScanner = scanner.DocumentScanner(
      options: scanner.DocumentScannerOptions(
        documentFormats: const {scanner.DocumentFormat.jpeg},
        pageLimit: maxPages,
        mode: .full,
        isGalleryImport: true,
      ),
    );
    try {
      final result = await documentScanner.scanDocument();
      return result.images ?? const [];
    } on PlatformException catch (e, st) {
      if (e.message == _cancelled) return const [];
      log.warning('Scanning failed: ${e.code}: ${e.message}', e, st);
      throw ScanException(
        e.message == _couldNotStart ? .unavailable : .failed,
        cause: e,
      );
    } on MissingPluginException catch (e) {
      throw ScanException(.unavailable, cause: e);
    } finally {
      try {
        await documentScanner.close();
      } catch (e) {
        log.fine('Failed to close the scanner', e);
      }
    }
  }

  /// The plugin's error messages, see its `DocumentScanner.kt`
  /// (google_mlkit_document_scanner 0.7.2). It can't start without
  /// Google Play services, on devices with less than 1.7 GB of RAM, or
  /// if the scanner can't be downloaded.
  static const _cancelled = 'Operation cancelled';
  static const _couldNotStart = 'Failed to start document scanner';
}

/// Finds printed text (Latin script) with Google ML Kit text recognition.
///
/// The model is bundled with the app, so this works offline from the start.
class MlKitImageTextRecognizer implements ImageTextRecognizer {
  static final log = Logger('MlKitImageTextRecognizer');

  ocr.TextRecognizer? _recognizer;

  @override
  bool get isAvailable => true;

  @override
  Future<String> recognizeFile(String path) async {
    try {
      final recognizer = _recognizer ??= ocr.TextRecognizer(script: .latin);
      final result = await recognizer.processImage(
        ocr.InputImage.fromFilePath(path),
      );
      return result.text;
    } on PlatformException catch (e, st) {
      log.warning('Text recognition failed: ${e.code}: ${e.message}', e, st);
      throw ScanException(.failed, cause: e);
    } on MissingPluginException catch (e) {
      throw ScanException(.unavailable, cause: e);
    }
  }
}
