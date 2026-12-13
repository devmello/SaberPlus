import 'package:flutter_test/flutter_test.dart';
import 'package:saber/components/math/math_typesetter.dart';
import 'package:saber/data/math/latex_completions.dart';

/// Suggestions for [text], with `|` marking the cursor.
List<String> _suggest(String text) => LatexCompletions.suggest(
  text.replaceFirst('|', ''),
  text.indexOf('|'),
).map(LatexCompletions.labelOf).toList();

/// [template] applied to [text] (`|` marks the cursor), with `|` at
/// the resulting cursor.
String _apply(String text, String template) {
  final result = LatexCompletions.apply(
    text.replaceFirst('|', ''),
    text.indexOf('|'),
    template,
  );
  return result.text.replaceRange(result.cursor, result.cursor, '|');
}

void main() {
  group('LatexCompletions.suggest', () {
    test('completes the command before the cursor', () {
      expect(_suggest(r'\fr|'), [r'\frac{}{}']);
      expect(_suggest(r'x=\sq|'), [r'\sqrt{}', r'\sqrt[]{}']);
      expect(_suggest(r'\al|').first, r'\alpha');
      expect(_suggest(r'\a|'), hasLength(LatexCompletions.maxSuggestions));
    });

    test('puts matching capitals first', () {
      expect(_suggest(r'\D|').first, r'\Delta');
      expect(_suggest(r'\d|').first, r'\dfrac{}{}');
      expect(_suggest(r'\R|').first, r'\Rightarrow');
    });

    test('offers nothing outside a command', () {
      expect(_suggest('x+|'), isEmpty);
      expect(_suggest(r'\|'), isEmpty, reason: 'no letters yet');
      expect(_suggest(r'a\\b|'), isEmpty, reason: r'\\ is a line break');
      expect(_suggest(r'\fr|ac'), isEmpty, reason: 'mid-word');
      expect(_suggest(r'\zzz|'), isEmpty);
      expect(_suggest(r'\alpha|'), isEmpty, reason: 'already complete');
      expect(_suggest(r'\sin|'), [r'\sin', r'\sinh'], reason: 'sinh is longer');
    });
  });

  group('LatexCompletions.apply', () {
    test('puts the cursor in the first blank', () {
      expect(_apply(r'x=\fr|', r'\frac{•}{}'), r'x=\frac{|}{}');
      expect(_apply(r'\le|+1', r'\left(•\right)'), r'\left(|\right)+1');
      expect(
        _apply(r'\begin|', r'\begin{pmatrix}•\end{pmatrix}'),
        r'\begin{pmatrix}|\end{pmatrix}',
      );
    });

    test('adds a space after plain commands', () {
      expect(_apply(r'2\al|', r'\alpha'), r'2\alpha |');
      expect(_apply(r'a\ti|+b', r'\times'), r'a\times |+b');
    });
  });

  test('every template is valid LaTeX', () {
    expect(
      LatexCompletions.templates.toSet(),
      hasLength(LatexCompletions.templates.length),
      reason: 'no duplicates',
    );
    for (final template in LatexCompletions.templates) {
      // Fill the blanks: flutter_math rejects some empty arguments.
      final body = template
          .replaceAll(LatexCompletions.cursor, 'x')
          .replaceAll('{}', '{x}');
      expect(MathTypesetter.validate(body), isNull, reason: body);
    }
  });
}
