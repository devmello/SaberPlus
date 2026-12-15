import 'dart:async';

import 'package:saber/data/math/math_recognizer.dart';

/// A [MathRecognizer] for tests that returns scripted results.
///
/// Each call to [recognize] takes the next item of [results]:
/// a [MathRecognition] is returned, a [Completer] is waited for (so a
/// test decides when that read ends), anything else is thrown.
/// The last item repeats once the list is used up.
class MockMathRecognizer implements MathRecognizer {
  new(this.results, {this.delay = Duration.zero}) : assert(results.isNotEmpty);

  /// Returns [latex] on every call.
  new latex(String latex, {Duration delay = Duration.zero})
    : this([MathRecognition(latex: latex, engine: 'mock')], delay: delay);

  final List<Object> results;
  final Duration delay;

  /// The inputs this recognizer was called with.
  final inputs = <MathInput>[];

  @override
  String get id => 'mock';

  @override
  Future<MathRecognition> recognize(MathInput input) async {
    final result = results[inputs.length.clamp(0, results.length - 1)];
    inputs.add(input);
    if (result is Completer<MathRecognition>) return result.future;
    if (delay > Duration.zero) await Future<void>.delayed(delay);
    if (result is MathRecognition) return result;
    throw result;
  }
}
