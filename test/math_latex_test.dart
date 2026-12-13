import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:saber/components/math/math_typesetter.dart';
import 'package:saber/data/math/latex_utils.dart';

/// LaTeX that students commonly write, all of which must typeset.
const commonLatex = [
  r'\frac{a}{b}',
  r'\dfrac{1}{2}',
  r'\sqrt{2}',
  r'\sqrt[3]{x}',
  r'x^{2}_{i}',
  r'e^{i\pi}+1=0',
  r'\int_0^1 x^2\,dx',
  r'\iint_D f\,dA',
  r'\oint_C F\cdot dr',
  r'\sum_{n=1}^{\infty}\frac{1}{n^2}',
  r'\prod_{k=1}^{n}k',
  r'\lim_{x\to 0}\frac{\sin x}{x}',
  r'\begin{pmatrix}1&2\\3&4\end{pmatrix}',
  r'\begin{bmatrix}a&b\\c&d\end{bmatrix}',
  r'\begin{vmatrix}a&b\\c&d\end{vmatrix}',
  r'f(x)=\begin{cases}x&x>0\\0&\text{otherwise}\end{cases}',
  r'\begin{aligned}a&=b\\c&=d\end{aligned}',
  r'\begin{array}{cc}1&2\\3&4\end{array}',
  r'\left(\frac{a}{b}\right)',
  r'\mathbb{R}',
  r'\vec{v}\hat{x}\overline{z}',
  r'\partial\nabla\infty',
  r'\operatorname{sgn}(x)',
  r'\alpha\beta\gamma\theta\lambda\sigma\omega',
  r'a\le b\ge c\ne d\approx e',
  r'\frac{d}{dx}\left[x^2\right]=2x',
];

void main() {
  group('normalizeLatex', () {
    const cases = {
      '  x^2  ': 'x^2',
      r'$x$': 'x',
      r'$$a+b$$': 'a+b',
      r'\[ \sqrt{2} \]': r'\sqrt{2}',
      r'\( y \)': 'y',
      '```latex\n\\int_0^1 x\\,dx\n```': r'\int_0^1 x\,dx',
      '```\n\$\$x\$\$\n```': 'x',
      r'\begin{equation} E=mc^2 \end{equation}': 'E=mc^2',
      r'\begin{equation*}a\end{equation*}': 'a',
      r'$$\begin{equation}a\end{equation}$$': 'a',
      r'\begin{pmatrix}1\end{pmatrix}': r'\begin{pmatrix}1\end{pmatrix}',
      r'$': r'$',
      '': '',
    };
    for (final MapEntry(key: input, value: expected) in cases.entries) {
      test('${input.replaceAll('\n', r'\n')} -> $expected', () {
        expect(normalizeLatex(input), expected);
      });
    }

    test('does not strip delimiters of separate expressions', () {
      // "$a$ and $b$" starts and ends with $, but isn't one expression.
      // Stripping gives "a$ and $b", which validation then rejects,
      // so the user sees the problem in the editor instead of a silent change.
      expect(normalizeLatex(r'$a$ and $b$'), r'a$ and $b');
    });
  });

  group('MathTypesetter.validate', () {
    for (final latex in commonLatex) {
      test('accepts $latex', () {
        expect(MathTypesetter.validate(latex), isNull);
      });
    }

    for (final latex in [
      r'\frac{a',
      r'x^',
      r'\begin{pmatrix}1&2',
      r'\left( x',
      r'a}',
    ]) {
      test('rejects $latex', () {
        expect(MathTypesetter.validate(latex), isA<String>());
      });
    }
  });

  group('MathTypesetter widget', () {
    for (final latex in commonLatex) {
      testWidgets('typesets $latex', (tester) async {
        String? error;
        await tester.pumpWidget(
          Directionality(
            textDirection: .ltr,
            child: Center(
              child: MathTypesetter(
                latex: latex,
                color: Colors.black,
                onError: (context, e) {
                  error = e;
                  return const SizedBox();
                },
              ),
            ),
          ),
        );
        expect(error, isNull);
        expect(tester.takeException(), isNull);
        final size = tester.getSize(find.byType(MathTypesetter));
        expect(size.width, greaterThan(0));
        expect(size.height, greaterThan(0));
      });
    }

    testWidgets('shows the onError widget for invalid LaTeX', (tester) async {
      await tester.pumpWidget(
        Directionality(
          textDirection: .ltr,
          child: MathTypesetter(
            latex: r'\frac{a',
            color: Colors.black,
            onError: (context, e) => Text('error: $e'),
          ),
        ),
      );
      expect(find.textContaining('error: '), findsOneWidget);
    });

    testWidgets('falls back to the source text by default', (tester) async {
      await tester.pumpWidget(
        const Directionality(
          textDirection: .ltr,
          child: MathTypesetter(latex: r'\frac{a', color: Colors.black),
        ),
      );
      expect(find.text(r'\frac{a'), findsOneWidget);
    });
  });
}
