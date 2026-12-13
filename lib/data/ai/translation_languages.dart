/// A language the writing tools can translate into.
class const TranslationLanguage({
  /// The BCP-47 code, as used by ML Kit.
  required final String code,

  /// The English name, for the AI assistant's instructions.
  required final String englishName,

  /// The name in the language itself, shown in the app
  /// (like `localeNames` in `locales.dart`).
  required final String nativeName,
});

/// The languages offered for translation: those ML Kit can translate
/// on the device, so the list is the same with and without an
/// AI assistant.
///
/// Codes are copied from ML Kit's list:
/// https://developers.google.com/ml-kit/language/translation/translation-language-support
abstract final class TranslationLanguages {
  static const all = <TranslationLanguage>[
    .new(code: 'af', englishName: 'Afrikaans', nativeName: 'Afrikaans'),
    .new(code: 'sq', englishName: 'Albanian', nativeName: 'shqip'),
    .new(code: 'ar', englishName: 'Arabic', nativeName: 'العربية'),
    .new(code: 'be', englishName: 'Belarusian', nativeName: 'беларуская'),
    .new(code: 'bn', englishName: 'Bengali', nativeName: 'বাংলা'),
    .new(code: 'bg', englishName: 'Bulgarian', nativeName: 'български'),
    .new(code: 'ca', englishName: 'Catalan', nativeName: 'català'),
    .new(code: 'zh', englishName: 'Chinese', nativeName: '中文'),
    .new(code: 'hr', englishName: 'Croatian', nativeName: 'hrvatski'),
    .new(code: 'cs', englishName: 'Czech', nativeName: 'čeština'),
    .new(code: 'da', englishName: 'Danish', nativeName: 'dansk'),
    .new(code: 'nl', englishName: 'Dutch', nativeName: 'Nederlands'),
    .new(code: 'en', englishName: 'English', nativeName: 'English'),
    .new(code: 'eo', englishName: 'Esperanto', nativeName: 'Esperanto'),
    .new(code: 'et', englishName: 'Estonian', nativeName: 'eesti'),
    .new(code: 'fi', englishName: 'Finnish', nativeName: 'suomi'),
    .new(code: 'fr', englishName: 'French', nativeName: 'français'),
    .new(code: 'gl', englishName: 'Galician', nativeName: 'galego'),
    .new(code: 'ka', englishName: 'Georgian', nativeName: 'ქართული'),
    .new(code: 'de', englishName: 'German', nativeName: 'Deutsch'),
    .new(code: 'el', englishName: 'Greek', nativeName: 'Ελληνικά'),
    .new(code: 'gu', englishName: 'Gujarati', nativeName: 'ગુજરાતી'),
    .new(
      code: 'ht',
      englishName: 'Haitian Creole',
      nativeName: 'Kreyòl ayisyen',
    ),
    .new(code: 'he', englishName: 'Hebrew', nativeName: 'עברית'),
    .new(code: 'hi', englishName: 'Hindi', nativeName: 'हिन्दी'),
    .new(code: 'hu', englishName: 'Hungarian', nativeName: 'magyar'),
    .new(code: 'is', englishName: 'Icelandic', nativeName: 'íslenska'),
    .new(code: 'id', englishName: 'Indonesian', nativeName: 'Bahasa Indonesia'),
    .new(code: 'ga', englishName: 'Irish', nativeName: 'Gaeilge'),
    .new(code: 'it', englishName: 'Italian', nativeName: 'italiano'),
    .new(code: 'ja', englishName: 'Japanese', nativeName: '日本語'),
    .new(code: 'kn', englishName: 'Kannada', nativeName: 'ಕನ್ನಡ'),
    .new(code: 'ko', englishName: 'Korean', nativeName: '한국어'),
    .new(code: 'lv', englishName: 'Latvian', nativeName: 'latviešu'),
    .new(code: 'lt', englishName: 'Lithuanian', nativeName: 'lietuvių'),
    .new(code: 'mk', englishName: 'Macedonian', nativeName: 'македонски'),
    .new(code: 'ms', englishName: 'Malay', nativeName: 'Bahasa Melayu'),
    .new(code: 'mt', englishName: 'Maltese', nativeName: 'Malti'),
    .new(code: 'mr', englishName: 'Marathi', nativeName: 'मराठी'),
    .new(code: 'no', englishName: 'Norwegian', nativeName: 'norsk'),
    .new(code: 'fa', englishName: 'Persian', nativeName: 'فارسی'),
    .new(code: 'pl', englishName: 'Polish', nativeName: 'polski'),
    .new(code: 'pt', englishName: 'Portuguese', nativeName: 'português'),
    .new(code: 'ro', englishName: 'Romanian', nativeName: 'română'),
    .new(code: 'ru', englishName: 'Russian', nativeName: 'русский'),
    .new(code: 'sk', englishName: 'Slovak', nativeName: 'slovenčina'),
    .new(code: 'sl', englishName: 'Slovenian', nativeName: 'slovenščina'),
    .new(code: 'es', englishName: 'Spanish', nativeName: 'español'),
    .new(code: 'sw', englishName: 'Swahili', nativeName: 'Kiswahili'),
    .new(code: 'sv', englishName: 'Swedish', nativeName: 'svenska'),
    .new(code: 'tl', englishName: 'Tagalog', nativeName: 'Tagalog'),
    .new(code: 'ta', englishName: 'Tamil', nativeName: 'தமிழ்'),
    .new(code: 'te', englishName: 'Telugu', nativeName: 'తెలుగు'),
    .new(code: 'th', englishName: 'Thai', nativeName: 'ไทย'),
    .new(code: 'tr', englishName: 'Turkish', nativeName: 'Türkçe'),
    .new(code: 'uk', englishName: 'Ukrainian', nativeName: 'українська'),
    .new(code: 'ur', englishName: 'Urdu', nativeName: 'اردو'),
    .new(code: 'vi', englishName: 'Vietnamese', nativeName: 'Tiếng Việt'),
    .new(code: 'cy', englishName: 'Welsh', nativeName: 'Cymraeg'),
  ];

  static TranslationLanguage? byCode(String code) {
    for (final language in all) {
      if (language.code == code) return language;
    }
    return null;
  }

  /// The language for a locale tag like `de-DE` or `zh-Hans-CN`,
  /// or English if it isn't supported.
  static TranslationLanguage forLocaleTag(String tag) {
    final code = tag.split(RegExp('[-_]')).first.toLowerCase();
    // Older Java locales use `iw` for Hebrew.
    return byCode(code == 'iw' ? 'he' : code) ?? byCode('en')!;
  }
}
