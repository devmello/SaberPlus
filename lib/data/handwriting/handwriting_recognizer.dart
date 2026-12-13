import 'dart:ui' show Size;

import 'package:flutter/foundation.dart';

/// One sampled point of handwriting.
///
/// [x] and [y] are relative to the top-left of the [InkLine] that contains
/// the point. [t] is a timestamp in milliseconds.
class const InkPoint(final double x, final double y, final int t);

/// The points drawn between one pen-down and the next pen-up.
class const InkStroke(final List<InkPoint> points);

/// One line of handwriting, ready to be recognized.
///
/// [strokes] are in writing order. [writingArea] is the size of the line,
/// in the same units as the points.
class const InkLine({
  required final List<InkStroke> strokes,
  required final Size writingArea,
});

/// One possible reading of a line of handwriting.
///
/// [score] is backend-specific and may be null.
class const RecognitionCandidate(final String text, final double? score);

enum HandwritingErrorKind {
  /// This device or platform has no handwriting recognizer.
  unsupported,

  /// The backend doesn't know the requested language.
  invalidLanguage,

  /// The language model has not been downloaded yet.
  modelMissing,

  /// Downloading the language model failed.
  downloadFailed,

  /// Recognition itself failed.
  recognitionFailed,
}

class HandwritingException implements Exception {
  const new(this.kind, [this.cause]);

  final HandwritingErrorKind kind;
  final Object? cause;

  @override
  String toString() => 'HandwritingException(${kind.name}): $cause';
}

/// Turns handwriting into text.
///
/// Implementations must not throw anything except [HandwritingException],
/// so the UI can show a clear message instead of crashing.
abstract interface class HandwritingRecognizer {
  /// Whether this recognizer works on the current device.
  bool get isAvailable;

  /// Approximate size of one language model in megabytes,
  /// or null if unknown.
  int? get approximateModelSizeMb;

  Future<bool> isModelDownloaded(String languageTag);

  /// Downloads the model for [languageTag].
  ///
  /// [onProgress] receives a value between 0 and 1,
  /// or null when the backend can't report progress.
  Future<void> downloadModel(
    String languageTag, {
    ValueChanged<double?>? onProgress,
  });

  Future<void> deleteModel(String languageTag);

  /// Recognizes one line of handwriting.
  ///
  /// [preContext] is the text just before this line, which helps the
  /// recognizer with word breaks. Candidates are ordered best first.
  Future<List<RecognitionCandidate>> recognizeLine(
    InkLine line, {
    required String languageTag,
    String preContext = '',
  });
}

/// Used on platforms without a handwriting recognizer.
class UnsupportedHandwritingRecognizer implements HandwritingRecognizer {
  const new();

  static const _error = HandwritingException(.unsupported);

  @override
  bool get isAvailable => false;

  @override
  int? get approximateModelSizeMb => null;

  @override
  Future<bool> isModelDownloaded(String languageTag) async => throw _error;

  @override
  Future<void> downloadModel(
    String languageTag, {
    ValueChanged<double?>? onProgress,
  }) async => throw _error;

  @override
  Future<void> deleteModel(String languageTag) async => throw _error;

  @override
  Future<List<RecognitionCandidate>> recognizeLine(
    InkLine line, {
    required String languageTag,
    String preContext = '',
  }) async => throw _error;
}
