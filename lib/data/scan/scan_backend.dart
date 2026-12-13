import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:saber/data/scan/mlkit_scan.dart';

/// Why scanning or finding text failed.
enum ScanErrorKind {
  /// This device can't do it, e.g. it has no Google Play services.
  unavailable,

  /// Something else went wrong.
  failed,
}

class const ScanException(final ScanErrorKind kind, {final Object? cause})
    implements Exception {
  @override
  String toString() => 'ScanException($kind, $cause)';
}

/// Scans paper pages with the camera.
abstract interface class PageScanner {
  bool get isAvailable;

  /// Lets the user scan pages.
  ///
  /// Returns the paths of the scanned pages (JPEG images) in order,
  /// or an empty list if the user cancelled.
  /// Throws a [ScanException] if scanning failed.
  Future<List<String>> scanPages();
}

/// Finds printed text in pictures.
abstract interface class ImageTextRecognizer {
  bool get isAvailable;

  /// The text in the image file at [path], one line of text per line,
  /// or an empty string if there is none.
  /// Throws a [ScanException] if recognition failed.
  Future<String> recognizeFile(String path);
}

class const UnsupportedPageScanner() implements PageScanner {
  @override
  bool get isAvailable => false;

  @override
  Future<List<String>> scanPages() =>
      Future.error(const ScanException(.unavailable));
}

class const UnsupportedImageTextRecognizer() implements ImageTextRecognizer {
  @override
  bool get isAvailable => false;

  @override
  Future<String> recognizeFile(String path) =>
      Future.error(const ScanException(.unavailable));
}

/// Picks the scanner and text recognizer for the current platform.
///
/// Both run on the device. They use Google ML Kit, so they're Android only:
/// ML Kit's document scanner doesn't support iOS, and its text recognition
/// would need the same untested Xcode setup as handwriting recognition.
abstract final class ScanBackend {
  static PageScanner? _scanner;
  static ImageTextRecognizer? _textRecognizer;

  static PageScanner get scanner => _scanner ??= Platform.isAndroid
      ? MlKitPageScanner()
      : const UnsupportedPageScanner();

  static ImageTextRecognizer get textRecognizer =>
      _textRecognizer ??= Platform.isAndroid
      ? MlKitImageTextRecognizer()
      : const UnsupportedImageTextRecognizer();

  /// Replaces the scanner, e.g. with a mock in tests.
  /// Pass null to go back to the platform default.
  @visibleForTesting
  static set scanner(PageScanner? scanner) => _scanner = scanner;

  /// Replaces the text recognizer, e.g. with a mock in tests.
  /// Pass null to go back to the platform default.
  @visibleForTesting
  static set textRecognizer(ImageTextRecognizer? recognizer) =>
      _textRecognizer = recognizer;
}
