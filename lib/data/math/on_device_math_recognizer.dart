import 'dart:io';
import 'dart:isolate';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;
import 'package:saber/data/math/latex_utils.dart';
import 'package:saber/data/math/math_recognizer.dart';
import 'package:saber/data/math/onnx_runtime.dart';
import 'package:saber/data/math/texteller/texteller.dart';
import 'package:saber/data/math/texteller/texteller_image.dart';
import 'package:saber/data/math/texteller/texteller_model.dart';

/// Recognizes math on this device with TexTeller and ONNX Runtime.
/// Nothing leaves the device.
///
/// Each call loads the model in a background isolate and releases it
/// afterwards, so its memory (about 0.7 GB) is only used while converting.
class OnDeviceMathRecognizer implements MathRecognizer {
  const new({required this.modelDirectory, this.libraryPath, this.threads});

  /// Where [TexTellerModel.files] are.
  final String modelDirectory;

  /// The ONNX Runtime library, or null for the platform's default.
  final String? libraryPath;

  /// Threads for ONNX Runtime, or null to pick from the CPU count.
  final int? threads;

  static int get defaultThreads => min(4, Platform.numberOfProcessors);

  /// Whether this device can run the model. Only the Android app
  /// ships ONNX Runtime.
  static final bool isSupported =
      Platform.isAndroid && OnnxRuntime.isAvailable();

  @override
  String get id => 'on-device';

  @override
  Future<MathRecognition> recognize(MathInput input) async {
    final png = input.png;
    final directory = modelDirectory;
    final library = libraryPath;
    final threadCount = threads ?? defaultThreads;
    final result = await Isolate.run(
      () => _recognize(png, directory, library, threadCount),
    );
    final (:latex, :confidence, :tokens, :error) = result;
    if (error != null) throw MathModelError(error);
    if (latex.isEmpty) throw const MathEmptyResult();
    return MathRecognition(
      latex: latex,
      confidence: confidence,
      engine: id,
      tokens: tokens,
    );
  }

  /// Alternatives less likely than this aren't offered.
  static const minAlternative = 0.02;

  /// Finds each generated token in [latex], the normalized text of
  /// [pieces] (one per step), and merges alternatives that only differ
  /// by a leading space, like `x` and ` x`.
  @visibleForTesting
  static List<MathToken> locateTokens({
    required String latex,
    required List<String> pieces,
    required List<TexTellerStep> steps,
    required String Function(int id) pieceOf,
  }) {
    final raw = pieces.join();
    final offset = raw.indexOf(latex);
    if (latex.isEmpty || offset < 0) return const [];
    final tokens = <MathToken>[];
    var position = 0;
    for (var i = 0; i < pieces.length; i++) {
      final piece = pieces[i];
      final pieceStart = position;
      position += piece.length;
      final text = piece.trim();
      if (text.isEmpty) continue;
      // A token can include part of the \[ \] that normalizeLatex
      // strips, like `}\]`: keep the rest, without alternatives.
      final rawStart = pieceStart + piece.indexOf(text) - offset;
      final rawEnd = rawStart + text.length;
      final start = max(rawStart, 0), end = min(rawEnd, latex.length);
      if (start >= end) continue;
      final clipped = start != rawStart || end != rawEnd;

      var confidence = steps[i].probability;
      final alternatives = <String, double>{};
      for (final (id, probability) in steps[i].alternatives) {
        final alternative = pieceOf(id).trim();
        if (alternative.isEmpty) continue;
        if (alternative == text) {
          confidence += probability;
        } else if (_braceBalance(alternative) == _braceBalance(text)) {
          // Only swaps that keep the LaTeX well-formed, e.g. not `{` for x.
          alternatives.update(
            alternative,
            (p) => p + probability,
            ifAbsent: () => probability,
          );
        }
      }
      if (clipped) alternatives.clear();
      final sorted = alternatives.entries.toList()
        ..sort((a, b) => b.value.compareTo(a.value));
      tokens.add(
        MathToken(
          start: start,
          end: end,
          confidence: min(confidence, 1),
          alternatives: [
            for (final MapEntry(:key, :value) in sorted)
              if (value >= minAlternative) MathAlternative(key, value),
          ],
        ),
      );
    }
    return tokens;
  }

  static int _braceBalance(String latex) =>
      '{'.allMatches(latex).length - '}'.allMatches(latex).length;

  /// Runs in a background isolate. Errors are returned as text, since
  /// not every exception can cross isolates.
  static ({
    String latex,
    double? confidence,
    List<MathToken> tokens,
    String? error,
  })
  _recognize(
    Uint8List png,
    String directory,
    String? libraryPath,
    int threads,
  ) {
    final Float32List pixels;
    try {
      pixels = TexTellerImage.fromPng(png);
    } on FormatException catch (e) {
      return _failed(e.message);
    }
    OnnxRuntime? runtime;
    OrtSession? encoder, decoder;
    try {
      runtime = OnnxRuntime.open(libraryPath);
      encoder = runtime.openSession(
        p.join(directory, TexTellerModel.encoder.name),
        threads: threads,
      );
      decoder = runtime.openSession(
        p.join(directory, TexTellerModel.decoder.name),
        threads: threads,
      );
      final tokenizer = TexTellerTokenizer.fromJson(
        vocab: File(p.join(directory, TexTellerModel.vocab.name))
            .readAsStringSync(),
        addedTokens: File(p.join(directory, TexTellerModel.addedTokens.name))
            .readAsStringSync(),
      );
      final result = generateTexTeller(
        OrtTexTellerBackend(runtime, encoder: encoder, decoder: decoder),
        pixels,
      );
      // Hitting the token limit means the model is stuck repeating itself.
      if (!result.complete) {
        return (latex: '', confidence: null, tokens: const [], error: null);
      }
      final latex = normalizeLatex(tokenizer.decode(result.ids));
      return (
        latex: latex,
        confidence: result.confidence,
        tokens: locateTokens(
          latex: latex,
          pieces: [for (final id in result.ids) tokenizer.piece(id)],
          steps: result.steps,
          pieceOf: tokenizer.piece,
        ),
        error: null,
      );
    } on OnnxRuntimeException catch (e) {
      return _failed(e.message);
    } on FileSystemException catch (e) {
      return _failed(e.message);
    } finally {
      encoder?.close();
      decoder?.close();
      runtime?.close();
    }
  }

  static ({
    String latex,
    double? confidence,
    List<MathToken> tokens,
    String? error,
  })
  _failed(String error) =>
      (latex: '', confidence: null, tokens: const [], error: error);
}
