import 'dart:typed_data';

import 'package:saber/components/canvas/_stroke.dart';

/// Turns handwritten math into LaTeX.
///
/// Implementations are swappable backends, e.g. a self-hosted server.
/// Any backend that sends data off the device must be explicitly
/// enabled by the user in settings.
abstract interface class MathRecognizer {
  /// A stable identifier for this backend, e.g. `server`.
  String get id;

  /// Recognizes [input].
  ///
  /// Throws a [MathRecognitionException] if recognition fails
  /// or returns no LaTeX.
  Future<MathRecognition> recognize(MathInput input);
}

/// The handwriting to recognize.
class MathInput {
  const new({required this.png, this.strokes = const []});

  /// The selected strokes rendered black on white (see `SelectionRasterizer`).
  final Uint8List png;

  /// The selected strokes, for backends that accept ink directly.
  final List<Stroke> strokes;
}

/// The result of recognizing a [MathInput].
class MathRecognition {
  const new({
    required this.latex,
    this.confidence,
    required this.engine,
    this.tokens = const [],
  });

  /// Normalized LaTeX (see `normalizeLatex`). It may still be invalid:
  /// the UI validates it and lets the user fix it.
  final String latex;

  /// From 0 to 1, or null if the backend doesn't report one.
  final double? confidence;

  /// The engine that produced [latex], e.g. `texteller`.
  final String engine;

  /// The recognized symbols in [latex], each with how sure the
  /// recognizer was and what else it might be. Empty if the backend
  /// doesn't report them (the server doesn't).
  final List<MathToken> tokens;
}

/// A recognized symbol: `latex.substring(start, end)`.
class MathToken {
  const new({
    required this.start,
    required this.end,
    required this.confidence,
    this.alternatives = const [],
  });

  final int start, end;

  /// From 0 to 1.
  final double confidence;

  /// What else the symbol might be, most likely first.
  final List<MathAlternative> alternatives;

  MathToken shifted(int offset) => MathToken(
    start: start + offset,
    end: end + offset,
    confidence: confidence,
    alternatives: alternatives,
  );

  @override
  String toString() => 'MathToken($start-$end, $confidence, $alternatives)';
}

class MathAlternative {
  const new(this.latex, this.confidence);

  final String latex;
  final double confidence;

  @override
  String toString() => '$latex ($confidence)';
}

sealed class MathRecognitionException implements Exception {
  const new();
}

/// The server couldn't be reached (wrong URL, offline, connection refused).
class MathServerUnreachable extends MathRecognitionException {
  const new(this.cause);
  final Object cause;

  @override
  String toString() => 'MathServerUnreachable: $cause';
}

/// The backend didn't respond in time.
class MathTimeout extends MathRecognitionException {
  const new(this.timeout);
  final Duration timeout;

  @override
  String toString() => 'MathTimeout after $timeout';
}

/// The backend rejected the credentials.
class MathUnauthorized extends MathRecognitionException {
  const new();

  @override
  String toString() => 'MathUnauthorized';
}

/// The backend returned an error.
class MathServerError extends MathRecognitionException {
  const new(this.statusCode, this.message);
  final int statusCode;
  final String message;

  @override
  String toString() => 'MathServerError $statusCode: $message';
}

/// The backend's response couldn't be understood.
class MathBadResponse extends MathRecognitionException {
  const new(this.message);
  final String message;

  @override
  String toString() => 'MathBadResponse: $message';
}

/// The on-device model couldn't run.
class MathModelError extends MathRecognitionException {
  const new(this.message);
  final String message;

  @override
  String toString() => 'MathModelError: $message';
}

/// The backend recognized nothing.
class MathEmptyResult extends MathRecognitionException {
  const new();

  @override
  String toString() => 'MathEmptyResult';
}
