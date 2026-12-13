/// Languages offered for handwriting recognition.
///
/// Tags are copied from ML Kit's list of digital ink models:
/// https://developers.google.com/ml-kit/vision/digital-ink-recognition/base-models
/// Names are in the language itself, like `localeNames` in `locales.dart`.
abstract final class HandwritingLanguages {
  static const fallbackTag = 'en-US';

  static const names = <String, String>{
    'en-US': 'English (US)',
    'en-GB': 'English (UK)',
    'en-IN': 'English (India)',
    'ar': 'العربية',
    'bn': 'বাংলা',
    'ca': 'Català',
    'cs': 'čeština',
    'da': 'dansk',
    'de-DE': 'Deutsch',
    'de-CH': 'Deutsch (Schweiz)',
    'el': 'Ελληνικά',
    'eo': 'Esperanto',
    'es-ES': 'español (España)',
    'es-MX': 'español (México)',
    'eu': 'euskara',
    'fa': 'فارسی',
    'fi': 'suomi',
    'fr-FR': 'français',
    'fr-CA': 'français (Canada)',
    'he': 'עברית',
    'hi': 'हिन्दी',
    'hu': 'magyar',
    'id': 'Bahasa Indonesia',
    'it-IT': 'italiano',
    'ja': '日本語',
    'ko': '한국어',
    'nl-NL': 'Nederlands',
    'no': 'norsk',
    'pl': 'polski',
    'pt-BR': 'português (Brasil)',
    'pt-PT': 'português (Portugal)',
    'ro-RO': 'română',
    'ru': 'русский',
    'sk': 'slovenčina',
    'sl': 'slovenščina',
    'sv-SE': 'svenska',
    'th': 'ไทย',
    'tr-TR': 'Türkçe',
    'uk': 'українська',
    'ur': 'اردو',
    'vi': 'Tiếng Việt',
    'zh-Hani-CN': '中文 (简体)',
    'zh-Hani-TW': '中文 (繁體)',
  };

  /// Saber's app languages whose best handwriting tag isn't just the
  /// language code followed by something in [names].
  static const _appLocaleTags = <String, String>{
    'zh-Hans-CN': 'zh-Hani-CN',
    'zh-Hant-TW': 'zh-Hani-TW',
    'pt': 'pt-PT',
    'pt-BR': 'pt-BR',
  };

  static const _rightToLeftLanguages = {'ar', 'fa', 'he', 'ur'};

  /// The tag to use when the user hasn't picked one:
  /// the closest match to the app's language [appLocaleTag].
  static String defaultTagFor(String appLocaleTag) {
    final mapped = _appLocaleTags[appLocaleTag];
    if (mapped != null) return mapped;
    if (names.containsKey(appLocaleTag)) return appLocaleTag;

    final language = appLocaleTag.split('-').first;
    if (language == 'en') return fallbackTag;
    for (final tag in names.keys) {
      if (tag == language || tag.startsWith('$language-')) return tag;
    }
    return fallbackTag;
  }

  /// [preferredTag] if set and known, otherwise [defaultTagFor].
  static String resolve(String preferredTag, {required String appLocaleTag}) {
    if (names.containsKey(preferredTag)) return preferredTag;
    return defaultTagFor(appLocaleTag);
  }

  static bool isRightToLeft(String tag) =>
      _rightToLeftLanguages.contains(tag.split('-').first);

  static String nameOf(String tag) => names[tag] ?? tag;
}
