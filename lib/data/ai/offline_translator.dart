import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:saber/data/ai/mlkit_translator.dart';

/// Translates on the device, without an AI assistant.
///
/// Implementations must not throw anything except [OfflineTranslationException].
abstract interface class OfflineTranslator {
  /// Whether this works on the current device.
  bool get isAvailable;

  /// Approximate size of one language model in megabytes.
  int get approximateModelSizeMb;

  Future<bool> isModelDownloaded(String languageCode);

  Future<void> downloadModel(String languageCode);

  /// Translates [text] line by line, keeping its line breaks.
  Future<String> translate(
    String text, {
    required String from,
    required String to,
  });
}

class OfflineTranslationException implements Exception {
  const new([this.cause]);

  final Object? cause;

  @override
  String toString() => 'OfflineTranslationException: $cause';
}

/// Picks the [OfflineTranslator] for the current platform.
abstract final class OfflineTranslation {
  static OfflineTranslator? _current;

  static OfflineTranslator get current => _current ??= _forPlatform();

  /// Replaces the translator, e.g. with a fake in tests.
  /// Pass null to go back to the platform default.
  @visibleForTesting
  static set current(OfflineTranslator? translator) => _current = translator;

  static bool get isAvailable => current.isAvailable;

  static OfflineTranslator _forPlatform() {
    // ML Kit also supports iOS, but iOS needs extra Xcode setup
    // that hasn't been tested yet (as for handwriting recognition).
    if (Platform.isAndroid) return MlKitTranslator();
    return const _UnsupportedTranslator();
  }
}

class _UnsupportedTranslator implements OfflineTranslator {
  const new();

  static const _error = OfflineTranslationException('unsupported');

  @override
  bool get isAvailable => false;

  @override
  int get approximateModelSizeMb => 0;

  @override
  Future<bool> isModelDownloaded(String languageCode) async => throw _error;

  @override
  Future<void> downloadModel(String languageCode) async => throw _error;

  @override
  Future<String> translate(
    String text, {
    required String from,
    required String to,
  }) async => throw _error;
}
