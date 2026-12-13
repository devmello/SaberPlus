import 'package:google_mlkit_translation/google_mlkit_translation.dart'
    as mlkit;
import 'package:logging/logging.dart';
import 'package:saber/data/ai/offline_translator.dart';

/// Translates on the device with Google ML Kit (Android only here).
///
/// This is the only file that imports ML Kit Translation, so a build
/// without proprietary dependencies only needs to drop this file and its
/// use in `offline_translator.dart`.
class MlKitTranslator implements OfflineTranslator {
  static final log = Logger('MlKitTranslator');

  final _modelManager = mlkit.OnDeviceTranslatorModelManager();

  @override
  bool get isAvailable => true;

  /// ML Kit's translation models are about 30 MB each.
  @override
  int get approximateModelSizeMb => 30;

  static mlkit.TranslateLanguage _language(String code) {
    final language = mlkit.BCP47Code.fromRawValue(code);
    if (language == null) {
      throw OfflineTranslationException('Unsupported language $code');
    }
    return language;
  }

  @override
  Future<bool> isModelDownloaded(String languageCode) => _guard(
    () => _modelManager.isModelDownloaded(_language(languageCode).bcpCode),
  );

  @override
  Future<void> downloadModel(String languageCode) => _guard(() async {
    // The user asked for this download, so mobile data is allowed.
    final success = await _modelManager.downloadModel(
      _language(languageCode).bcpCode,
      isWifiRequired: false,
    );
    if (!success) throw const OfflineTranslationException('download failed');
  });

  @override
  Future<String> translate(
    String text, {
    required String from,
    required String to,
  }) => _guard(() async {
    final translator = mlkit.OnDeviceTranslator(
      sourceLanguage: _language(from),
      targetLanguage: _language(to),
    );
    try {
      final lines = <String>[];
      for (final line in text.split('\n')) {
        lines.add(
          line.trim().isEmpty ? line : await translator.translateText(line),
        );
      }
      return lines.join('\n');
    } finally {
      await translator.close();
    }
  });

  static Future<T> _guard<T>(Future<T> Function() action) async {
    try {
      return await action();
    } on OfflineTranslationException {
      rethrow;
    } catch (e, st) {
      log.warning('ML Kit translation failed', e, st);
      throw OfflineTranslationException(e);
    }
  }
}
