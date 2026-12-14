import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:saber/components/math/math_auto_converter.dart';
import 'package:saber/data/math/math_recognizer.dart';

MathVerdict _classify(
  String latex, {
  double confidence = 0.99,
  List<MathToken> tokens = const [],
}) => MathAutoConverter.classify(
  MathRecognition(
    latex: latex,
    confidence: confidence,
    engine: 'test',
    tokens: tokens,
  ),
);

void main() {
  group('MathAutoConverter.classify', () {
    test('accepts math', () {
      for (final latex in [
        '1+2=3',
        'x^{2}=4',
        r'\frac{1}{2}',
        '2x-1=3',
        'y=3x+1',
        'f(x)=2x',
        '1/2',
        r'\int_{0}^{1}f(x)\mathrm{d}x',
        'abc=1',
      ]) {
        expect(_classify(latex), MathVerdict.math, reason: latex);
      }
    });

    test('rejects words, as TexTeller writes them', () {
      for (final latex in [
        'hello',
        'meetingnotes',
        'Q3plan',
        'chapter3',
        '+heca+sat',
        'TODO',
        r'\mathrm{hello}',
        r'\text{x}=1',
      ]) {
        expect(_classify(latex), MathVerdict.text, reason: latex);
      }
    });

    test('waits for more on short or plain handwriting', () {
      for (final latex in [
        'a',
        'ok',
        '2024',
        r'\rightleftharpoons',
        r'\times 2',
        r'\sin x',
        '3x',
        '',
      ]) {
        expect(_classify(latex), MathVerdict.unsure, reason: latex);
      }
    });

    test('never converts doubtful results', () {
      expect(_classify('x+y=3', confidence: 0.85), MathVerdict.unsure);
      expect(
        MathAutoConverter.classify(
          const MathRecognition(latex: 'x+y=3', engine: 'server'),
        ),
        MathVerdict.unsure,
        reason: 'no confidence',
      );
      expect(
        _classify(
          'x+y=3',
          tokens: const [
            MathToken(
              start: 0,
              end: 1,
              confidence: 0.6,
              alternatives: [MathAlternative(r'\times', 0.3)],
            ),
          ],
        ),
        MathVerdict.unsure,
        reason: 'an uncertain symbol: the dialog should offer the fix',
      );
    });
  });

  group('MathAutoConverter.group', () {
    // Symbols 30 high, as handwriting on Saber's default page.
    Rect symbol(
      double left, {
      double top = 100,
      double h = 30,
      double w = 20,
    }) => Rect.fromLTWH(left, top, w, h);
    Rect bar(double left, double top, double w) =>
        Rect.fromLTWH(left, top, w, 3);

    test('keeps an equation together', () {
      // 1 + 2 = 3, with flat strokes for -, | and =.
      final bounds = [
        symbol(100),
        symbol(135, top: 105, h: 20, w: 3),
        bar(126, 114, 20),
        symbol(160),
        bar(195, 108, 20),
        bar(195, 118, 20),
        symbol(225),
      ];
      expect(MathAutoConverter.group(bounds), [
        [0, 1, 2, 3, 4, 5, 6],
      ]);
    });

    test('keeps spaced-out operators on a line together', () {
      // 1  +  2  =, with gaps of about one symbol height
      final bounds = [
        symbol(100),
        bar(150, 114, 25),
        symbol(162, top: 102, h: 25, w: 3),
        symbol(210),
        bar(265, 108, 25),
        bar(265, 118, 25),
      ];
      expect(MathAutoConverter.group(bounds), hasLength(1));
    });

    test('keeps fractions and superscripts together', () {
      final bounds = [
        symbol(100, top: 100), // numerator
        bar(95, 136, 30),
        symbol(100, top: 145), // denominator
        symbol(140, top: 120), // x
        symbol(163, top: 105, h: 15, w: 10), // superscript
      ];
      expect(MathAutoConverter.group(bounds), hasLength(1));
    });

    test('separates lines and distant writing', () {
      final bounds = [
        symbol(100, top: 100),
        symbol(125, top: 100),
        symbol(100, top: 150), // the next line
        symbol(400, top: 100), // far to the right
      ];
      expect(MathAutoConverter.group(bounds), [
        [0, 1],
        [2],
        [3],
      ]);
    });

    test('handles nothing', () {
      expect(MathAutoConverter.group(const []), isEmpty);
    });
  });

  group('MathAutoConverter.looksLikeEquals', () {
    Rect bar(double left, double top, double w) =>
        Rect.fromLTWH(left, top, w, 3);

    test('spots the two bars of an =', () {
      expect(
        MathAutoConverter.looksLikeEquals(bar(195, 108, 20), bar(195, 118, 20)),
        isTrue,
      );
      expect(
        MathAutoConverter.looksLikeEquals(
          bar(197, 120, 18), // drawn bottom first, a little shorter
          const Rect.fromLTWH(195, 107, 22, 6), // and tilted
        ),
        isTrue,
      );
    });

    test('ignores other pairs of strokes', () {
      final notEquals = {
        'two minus signs': (bar(100, 110, 20), bar(130, 110, 20)),
        'a fraction bar and the next line': (
          bar(95, 136, 30),
          bar(95, 200, 30),
        ),
        'a dot over a bar': (bar(100, 108, 5), bar(100, 118, 20)),
        'a plus': (bar(100, 118, 20), const Rect.fromLTWH(109, 108, 3, 20)),
        'a bar and a digit': (
          bar(100, 118, 20),
          const Rect.fromLTWH(100, 100, 20, 30),
        ),
      };
      for (final MapEntry(key: what, value: (a, b)) in notEquals.entries) {
        expect(MathAutoConverter.looksLikeEquals(a, b), isFalse, reason: what);
      }
    });
  });
}
