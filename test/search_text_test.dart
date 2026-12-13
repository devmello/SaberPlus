import 'package:flutter_test/flutter_test.dart';
import 'package:saber/data/search/search_text.dart';

void main() {
  group('SearchText.normalize', () {
    test('ignores case and accents', () {
      expect(
        SearchText.normalize('Ça Été CRÈME brûlée'),
        'ca ete creme brulee',
      );
      expect(SearchText.normalize('Ångström Łódź Øre'), 'angstrom lodz ore');
      expect(SearchText.normalize('Straße Æon'), 'strasse aeon');
      expect(SearchText.normalize('Ελληνικά'), 'ελληνικα');
    });

    test('removes combining accents', () {
      expect(SearchText.normalize('Cafe\u0301'), 'cafe');
    });

    test('keeps other scripts', () {
      expect(SearchText.normalize('数学ノート'), '数学ノート');
      expect(SearchText.normalize('हिन्दी'), 'हिन्दी');
    });
  });

  group('SearchText.queryTokens', () {
    test('splits words and removes duplicates', () {
      expect(SearchText.queryTokens('Hello, world! hello'), ['hello', 'world']);
    });

    test('splits math into words', () {
      expect(SearchText.queryTokens('y = 2x^2'), ['y', '2x', '2']);
    });

    test('is empty without words', () {
      expect(SearchText.queryTokens('  ?! '), isEmpty);
    });
  });

  group('SearchText.containsWordPrefix', () {
    bool matches(String text, String query) => SearchText.containsWordPrefix(
      SearchText.normalize(text),
      SearchText.queryTokens(query).single,
    );

    test('matches the start of words', () {
      expect(matches('Physics notes', 'not'), isTrue);
      expect(matches('Physics notes', 'phys'), isTrue);
      expect(matches('Another one', 'other'), isFalse);
    });

    test('ignores case and accents', () {
      expect(matches('Crème brûlée', 'creme'), isTrue);
      expect(matches('creme brulee', 'CRÈME'), isTrue);
    });

    test('finds letters after digits', () {
      expect(matches('y = 2x + 1', 'x'), isTrue);
      expect(matches('mp3 player', '3'), isTrue);
    });

    test('matches anywhere in scripts without spaces', () {
      expect(matches('数学ノート', '学'), isTrue);
    });
  });

  group('SearchText.matchRanges', () {
    test('finds ranges in the original text', () {
      expect(SearchText.matchRanges('Café crème', ['cafe', 'creme']), [
        (0, 4),
        (5, 10),
      ]);
    });

    test('covers letters that become two letters', () {
      expect(SearchText.matchRanges('Straße', ['stras']), [(0, 5)]);
      expect(SearchText.matchRanges('Straße', ['strasse']), [(0, 6)]);
    });

    test('merges overlapping ranges', () {
      expect(SearchText.matchRanges('notebook', ['note', 'noteb']), [(0, 5)]);
    });
  });
}
