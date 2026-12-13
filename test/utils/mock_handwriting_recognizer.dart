import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:saber/data/handwriting/handwriting_recognizer.dart';

/// A [HandwritingRecognizer] for tests, so the UI can be tested
/// without ML Kit.
class MockHandwritingRecognizer implements HandwritingRecognizer {
  new({
    this.isAvailable = true,
    this.modelDownloaded = true,
    this.readings = const [
      ['hello world', 'hello wand'],
    ],
    this.failDownload = false,
    this.failRecognition = false,
  });

  @override
  final bool isAvailable;

  bool modelDownloaded;

  /// The readings returned for each recognized line, best first.
  /// The last entry is reused if there are more lines than entries.
  List<List<String>> readings;

  bool failDownload;
  bool failRecognition;

  /// If set, downloads wait for this to complete.
  Completer<void>? downloadGate;

  var downloadCount = 0;
  final recognizedLines = <InkLine>[];
  final preContexts = <String>[];
  final languageTags = <String>[];

  @override
  int? get approximateModelSizeMb => 20;

  @override
  Future<bool> isModelDownloaded(String languageTag) async {
    if (!isAvailable) throw const HandwritingException(.unsupported);
    return modelDownloaded;
  }

  @override
  Future<void> downloadModel(
    String languageTag, {
    ValueChanged<double?>? onProgress,
  }) async {
    downloadCount++;
    onProgress?.call(0.5);
    await downloadGate?.future;
    if (failDownload) throw const HandwritingException(.downloadFailed);
    modelDownloaded = true;
    onProgress?.call(1);
  }

  @override
  Future<void> deleteModel(String languageTag) async {
    modelDownloaded = false;
  }

  @override
  Future<List<RecognitionCandidate>> recognizeLine(
    InkLine line, {
    required String languageTag,
    String preContext = '',
  }) async {
    if (!modelDownloaded) throw const HandwritingException(.modelMissing);
    if (failRecognition) throw const HandwritingException(.recognitionFailed);

    final index = recognizedLines.length;
    recognizedLines.add(line);
    preContexts.add(preContext);
    languageTags.add(languageTag);

    final texts =
        readings[index < readings.length ? index : readings.length - 1];
    return [for (final text in texts) RecognitionCandidate(text, null)];
  }
}
