import 'dart:io';
import 'dart:isolate';
import 'dart:math';
import 'dart:typed_data';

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
    final (:text, :confidence, :error) = result;
    if (error != null) throw MathModelError(error);
    final latex = normalizeLatex(text!);
    if (latex.isEmpty) throw const MathEmptyResult();
    return MathRecognition(latex: latex, confidence: confidence, engine: id);
  }

  /// Runs in a background isolate. Errors are returned as text, since
  /// not every exception can cross isolates.
  static ({String? text, double? confidence, String? error}) _recognize(
    Uint8List png,
    String directory,
    String? libraryPath,
    int threads,
  ) {
    final Float32List pixels;
    try {
      pixels = TexTellerImage.fromPng(png);
    } on FormatException catch (e) {
      return (text: null, confidence: null, error: e.message);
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
      if (!result.complete) return (text: '', confidence: null, error: null);
      return (
        text: tokenizer.decode(result.ids),
        confidence: result.confidence,
        error: null,
      );
    } on OnnxRuntimeException catch (e) {
      return (text: null, confidence: null, error: e.message);
    } on FileSystemException catch (e) {
      return (text: null, confidence: null, error: e.message);
    } finally {
      encoder?.close();
      decoder?.close();
      runtime?.close();
    }
  }
}
