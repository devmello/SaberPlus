import 'package:flutter_test/flutter_test.dart';
import 'package:saber/data/handwriting/handwriting_languages.dart';
import 'package:saber/i18n/strings.g.dart';

void main() {
  group('HandwritingLanguages', () {
    test('picks a tag for every app language', () {
      for (final locale in AppLocaleUtils.supportedLocales) {
        final appTag = locale.toLanguageTag();
        final tag = HandwritingLanguages.defaultTagFor(appTag);
        expect(
          HandwritingLanguages.names,
          contains(tag),
          reason: 'App language $appTag maps to unknown tag $tag',
        );
      }
    });

    test('maps app languages to the closest handwriting language', () {
      expect(HandwritingLanguages.defaultTagFor('en'), 'en-US');
      expect(HandwritingLanguages.defaultTagFor('de'), 'de-DE');
      expect(HandwritingLanguages.defaultTagFor('pt-BR'), 'pt-BR');
      expect(HandwritingLanguages.defaultTagFor('zh-Hans-CN'), 'zh-Hani-CN');
      expect(HandwritingLanguages.defaultTagFor('zh-Hant-TW'), 'zh-Hani-TW');
      expect(HandwritingLanguages.defaultTagFor('eo'), 'eo');
      expect(HandwritingLanguages.defaultTagFor('xx'), 'en-US');
    });

    test('prefers the chosen language', () {
      expect(HandwritingLanguages.resolve('fr-CA', appLocaleTag: 'en'), 'fr-CA');
      expect(HandwritingLanguages.resolve('', appLocaleTag: 'de'), 'de-DE');
      expect(
        HandwritingLanguages.resolve('not-a-tag', appLocaleTag: 'de'),
        'de-DE',
      );
    });

    test('knows which scripts are right to left', () {
      expect(HandwritingLanguages.isRightToLeft('ar'), isTrue);
      expect(HandwritingLanguages.isRightToLeft('he'), isTrue);
      expect(HandwritingLanguages.isRightToLeft('fa'), isTrue);
      expect(HandwritingLanguages.isRightToLeft('en-US'), isFalse);
      expect(HandwritingLanguages.isRightToLeft('zh-Hani-CN'), isFalse);
    });
  });
}
