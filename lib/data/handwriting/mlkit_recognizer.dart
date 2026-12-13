import 'package:flutter/services.dart';
import 'package:google_mlkit_digital_ink_recognition/google_mlkit_digital_ink_recognition.dart'
    as mlkit;
import 'package:logging/logging.dart';
import 'package:saber/data/handwriting/handwriting_recognizer.dart';

/// Recognizes handwriting on the device with
/// Google ML Kit Digital Ink Recognition (Android and iOS only).
///
/// This is the only file that imports ML Kit, so a build without
/// proprietary dependencies only needs to drop this file and its use in
/// `handwriting_backend.dart`.
class MlKitHandwritingRecognizer implements HandwritingRecognizer {
  static final log = Logger('MlKitHandwritingRecognizer');

  final _modelManager = mlkit.DigitalInkRecognizerModelManager();

  /// ML Kit recognizers are bound to one language, so we keep the last one.
  mlkit.DigitalInkRecognizer? _recognizer;

  @override
  bool get isAvailable => true;

  @override
  int? get approximateModelSizeMb => 20;

  @override
  Future<bool> isModelDownloaded(String languageTag) => _guard(
    .invalidLanguage,
    () => _modelManager.isModelDownloaded(languageTag),
  );

  @override
  Future<void> downloadModel(
    String languageTag, {
    ValueChanged<double?>? onProgress,
  }) => _guard(.downloadFailed, () async {
    // The plugin doesn't report download progress.
    onProgress?.call(null);
    // The user asked for this download, so mobile data is allowed.
    final success = await _modelManager.downloadModel(
      languageTag,
      isWifiRequired: false,
    );
    if (!success) throw const HandwritingException(.downloadFailed);
  });

  @override
  Future<void> deleteModel(String languageTag) =>
      _guard(.invalidLanguage, () async {
        if (_recognizer?.languageCode == languageTag) {
          await _recognizer?.close();
          _recognizer = null;
        }
        await _modelManager.deleteModel(languageTag);
      });

  @override
  Future<List<RecognitionCandidate>> recognizeLine(
    InkLine line, {
    required String languageTag,
    String preContext = '',
  }) => _guard(.recognitionFailed, () async {
    final recognizer = await _recognizerFor(languageTag);
    final ink = mlkit.Ink()
      ..strokes = [
        for (final stroke in line.strokes)
          mlkit.Stroke()
            ..points = [
              for (final point in stroke.points)
                mlkit.StrokePoint(x: point.x, y: point.y, t: point.t),
            ],
      ];
    final context = mlkit.DigitalInkRecognitionContext(
      preContext: preContext,
      writingArea: mlkit.WritingArea(
        width: line.writingArea.width,
        height: line.writingArea.height,
      ),
    );
    final candidates = await recognizer.recognize(ink, context: context);
    return [
      for (final candidate in candidates)
        RecognitionCandidate(candidate.text, candidate.score),
    ];
  });

  Future<mlkit.DigitalInkRecognizer> _recognizerFor(String languageTag) async {
    final existing = _recognizer;
    if (existing != null && existing.languageCode == languageTag) {
      return existing;
    }
    await existing?.close();
    return _recognizer = mlkit.DigitalInkRecognizer(languageCode: languageTag);
  }

  /// Runs [body], turning any error into a [HandwritingException].
  static Future<T> _guard<T>(
    HandwritingErrorKind fallbackKind,
    Future<T> Function() body,
  ) async {
    try {
      return await body();
    } on HandwritingException {
      rethrow;
    } on PlatformException catch (e, st) {
      log.warning('ML Kit error: ${e.code}: ${e.message}', e, st);
      throw HandwritingException(_kindOf(e) ?? fallbackKind, e);
    } on MissingPluginException catch (e, st) {
      log.warning('ML Kit plugin is missing', e, st);
      throw HandwritingException(.unsupported, e);
    } catch (e, st) {
      log.warning('Unexpected ML Kit error', e, st);
      throw HandwritingException(fallbackKind, e);
    }
  }

  /// Maps the plugin's error codes, see the plugin's
  /// `DigitalInkRecognizer.kt` (google_mlkit_digital_ink_recognition 1.0.3).
  static HandwritingErrorKind? _kindOf(PlatformException e) {
    switch (e.code) {
      case 'Failed to create model identifier':
      case 'Model Identifier error':
        return .invalidLanguage;
      case 'Model Error':
        return .modelMissing;
      case 'recognition Error':
        return .recognitionFailed;
    }
    return null;
  }
}
