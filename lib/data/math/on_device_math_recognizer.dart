import 'dart:async';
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
/// Loading the model takes most of the time, so it's kept loaded in a
/// background isolate between recognitions. Its memory (about 0.7 GB)
/// is freed after [keepLoaded] without use, or on [release].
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

  /// How long the model stays loaded after its last use. Changed by tests.
  static var keepLoaded = const Duration(minutes: 1);

  static _ModelWorker? _worker;

  /// Whether the model is loaded, or loading.
  static bool get isLoaded => _worker != null;

  /// How many times the model was loaded.
  @visibleForTesting
  static var debugLoads = 0;

  @override
  Future<MathRecognition> recognize(MathInput input) async {
    final worker = _workerFor();
    final (:latex, :confidence, :tokens, :error) = await worker.recognize(
      input.png,
    );
    if (error != null) {
      // Load it again next time, e.g. once the model is downloaded again
      if (identical(_worker, worker)) release();
      throw MathModelError(error);
    }
    if (latex.isEmpty) throw const MathEmptyResult();
    return MathRecognition(
      latex: latex,
      confidence: confidence,
      engine: id,
      tokens: tokens,
    );
  }

  /// Loads the model in the background if it isn't loaded, so the next
  /// recognition doesn't wait for it.
  void warmUp() => _workerFor().keepAlive();

  /// Frees the model once the recognitions in progress are done.
  static void release() {
    _worker?.close();
    _worker = null;
  }

  _ModelWorker _workerFor() {
    final threadCount = threads ?? defaultThreads;
    final worker = _worker;
    if (worker != null &&
        worker.directory == modelDirectory &&
        worker.library == libraryPath &&
        worker.threads == threadCount) {
      return worker;
    }
    release();
    debugLoads++;
    return _worker = _ModelWorker(modelDirectory, libraryPath, threadCount);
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
}

typedef _Result = ({
  String latex,
  double? confidence,
  List<MathToken> tokens,
  String? error,
});

_Result _failed(String error) =>
    (latex: '', confidence: null, tokens: const [], error: error);

/// A background isolate that keeps the model loaded and recognizes one
/// image at a time. Errors come back as text, since not every exception
/// can cross isolates.
final class _ModelWorker {
  new(this.directory, this.library, this.threads) {
    _replies.listen(_onReply);
    unawaited(
      Isolate.spawn(
        _main,
        (_replies.sendPort, directory, library, threads),
        onExit: _replies.sendPort,
        debugName: 'Math model',
      ).then<void>((_) {}, onError: (Object e) => _stopped('$e')),
    );
    keepAlive();
  }

  final String directory;
  final String? library;
  final int threads;

  final _replies = ReceivePort();
  final _commands = Completer<SendPort>();
  final _pending = <int, Completer<_Result>>{};
  var _nextId = 0;
  var _closing = false;
  Timer? _idle;

  Future<_Result> recognize(Uint8List png) {
    _idle?.cancel();
    final id = _nextId++;
    final result = _pending[id] = Completer<_Result>();
    unawaited(_commands.future.then((port) => port.send((id, png))));
    return result.future;
  }

  /// Frees the model after [OnDeviceMathRecognizer.keepLoaded] unless
  /// it's used again.
  void keepAlive() {
    _idle?.cancel();
    if (_closing || _pending.isNotEmpty) return;
    _idle = Timer(OnDeviceMathRecognizer.keepLoaded, () {
      if (identical(OnDeviceMathRecognizer._worker, this)) {
        OnDeviceMathRecognizer.release();
      }
    });
  }

  /// Frees the model once the recognitions sent so far are done.
  void close() {
    _closing = true;
    _idle?.cancel();
    unawaited(_commands.future.then((port) => port.send(null)));
  }

  void _onReply(Object? message) {
    switch (message) {
      case final SendPort commands:
        _commands.complete(commands);
      case (final int id, final _Result result):
        _pending.remove(id)?.complete(result);
        keepAlive();
      case null:
        _stopped('The math model stopped');
    }
  }

  /// Fails what's still pending once the isolate is gone.
  void _stopped(String error) {
    _idle?.cancel();
    _replies.close();
    for (final result in _pending.values) {
      result.complete(_failed(error));
    }
    _pending.clear();
    if (identical(OnDeviceMathRecognizer._worker, this)) {
      OnDeviceMathRecognizer._worker = null;
    }
  }

  /// Runs in the background isolate until it's sent null.
  static void _main((SendPort, String, String?, int) setup) {
    final (replies, directory, library, threads) = setup;
    final commands = ReceivePort();
    replies.send(commands.sendPort);
    final (model, error) = _Model.load(directory, library, threads);
    commands.listen((message) {
      if (message case (final int id, final Uint8List png)) {
        replies.send((id, model?.recognize(png) ?? _failed(error!)));
      } else {
        model?.close();
        commands.close();
      }
    });
  }
}

/// The loaded model, in the background isolate.
final class _Model {
  new _(this.runtime, this.encoder, this.decoder, this.tokenizer);

  final OnnxRuntime runtime;
  final OrtSession encoder, decoder;
  final TexTellerTokenizer tokenizer;

  /// Loads the model, or says why it can't be loaded.
  static (_Model?, String?) load(
    String directory,
    String? library,
    int threads,
  ) {
    OnnxRuntime? runtime;
    OrtSession? encoder, decoder;
    String error;
    try {
      runtime = OnnxRuntime.open(library);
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
      return (_Model._(runtime, encoder, decoder, tokenizer), null);
    } on OnnxRuntimeException catch (e) {
      error = e.message;
    } on FileSystemException catch (e) {
      error = e.message;
    }
    encoder?.close();
    decoder?.close();
    runtime?.close();
    return (null, error);
  }

  _Result recognize(Uint8List png) {
    final Float32List pixels;
    try {
      pixels = TexTellerImage.fromPng(png);
    } on FormatException catch (e) {
      return _failed(e.message);
    }
    try {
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
        tokens: OnDeviceMathRecognizer.locateTokens(
          latex: latex,
          pieces: [for (final id in result.ids) tokenizer.piece(id)],
          steps: result.steps,
          pieceOf: tokenizer.piece,
        ),
        error: null,
      );
    } on OnnxRuntimeException catch (e) {
      return _failed(e.message);
    }
  }

  void close() {
    encoder.close();
    decoder.close();
    runtime.close();
  }
}
