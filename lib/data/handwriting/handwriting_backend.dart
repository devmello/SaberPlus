import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:saber/data/handwriting/handwriting_recognizer.dart';
import 'package:saber/data/handwriting/mlkit_recognizer.dart';

/// Picks the [HandwritingRecognizer] for the current platform.
abstract final class HandwritingBackend {
  static HandwritingRecognizer? _current;

  static HandwritingRecognizer get current => _current ??= _forPlatform();

  /// Replaces the recognizer, e.g. with a mock in tests.
  /// Pass null to go back to the platform default.
  @visibleForTesting
  static set current(HandwritingRecognizer? recognizer) =>
      _current = recognizer;

  static bool get isAvailable => current.isAvailable;

  static HandwritingRecognizer _forPlatform() {
    // ML Kit also supports iOS, but iOS needs extra Xcode setup
    // (linker flags and a resource bundle) that hasn't been tested yet.
    if (Platform.isAndroid) return MlKitHandwritingRecognizer();
    return const UnsupportedHandwritingRecognizer();
  }
}
