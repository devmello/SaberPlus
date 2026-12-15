import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:saber/data/math/latex_calculator.dart';

double _eval(String latex, [Map<String, double> variables = const {}]) =>
    LatexCalculator.parse(latex).evaluate(variables);

void main() {
  group('LatexCalculator.parse', () {
    test('arithmetic as TexTeller writes it', () {
      expect(_eval(r'12\times4'), 48);
      expect(_eval(r'1+2\cdot3'), 7);
      expect(_eval(r'(1+2)\cdot3'), 9);
      expect(_eval(r'\left(1+2\right)3'), 9);
      expect(_eval(r'10\div4'), 2.5);
      expect(_eval('10/4-1'), 1.5);
      expect(_eval('-3+5'), 2);
      expect(_eval('2*-3'), -6);
      expect(_eval('1 2 + 3'), 15, reason: 'spaced-out digits');
      expect(_eval('3.5+.5'), 4);
    });

    test('fractions, powers and roots', () {
      expect(_eval(r'\frac{1}{4}+\dfrac{1}{4}'), 0.5);
      expect(_eval('2^{10}'), 1024);
      expect(_eval('2^3^2'), 512, reason: 'right-associative');
      expect(_eval('-2^{2}'), -4);
      expect(_eval('x^-1', {'x': 4}), 0.25);
      expect(_eval(r'\sqrt{16}'), 4);
      expect(_eval(r'\sqrt[3]{27}'), closeTo(3, 1e-12));
      expect(_eval(r'\sqrt[3]{-8}'), closeTo(-2, 1e-12));
      expect(_eval(r'\sqrt{x^{2}+16}', {'x': 3}), 5);
    });

    test('implied multiplication', () {
      expect(_eval('2x', {'x': 5}), 10);
      expect(_eval('2(x+1)', {'x': 2}), 6);
      expect(_eval('(1+1)(2+2)'), 8);
      expect(_eval('ab', {'a': 2, 'b': 3}), 6);
      expect(_eval(r'2\pi r', {'r': 1}), closeTo(2 * math.pi, 1e-12));
      expect(_eval(r'3\sqrt{4}'), 6);
    });

    test('functions, constants, degrees', () {
      expect(_eval(r'\sin\frac{\pi}{2}'), closeTo(1, 1e-12));
      expect(_eval(r'\sin 30^{\circ}'), closeTo(0.5, 1e-12));
      expect(_eval(r'\cos(0)'), 1);
      expect(_eval(r'\sin^{2}x+\cos^{2}x', {'x': 0.7}), closeTo(1, 1e-12));
      expect(_eval(r'\sin 2x', {'x': math.pi / 4}), closeTo(1, 1e-12));
      expect(_eval(r'\ln e'), closeTo(1, 1e-12));
      expect(_eval(r'\log 1000'), closeTo(3, 1e-12));
      expect(_eval(r'\log_{2}8'), closeTo(3, 1e-12));
      expect(_eval(r'\operatorname{sin}(0)'), 0);
      expect(_eval(r'\mathrm{e}'), closeTo(math.e, 1e-12));
    });

    test('absolute value, factorial, percent', () {
      expect(_eval('|-3|+|2-5|'), 6);
      expect(_eval(r'\left|-3\right|'), 3);
      expect(_eval('5!'), 120);
      expect(_eval(r'200\times5\%'), 10);
    });

    test('variables', () {
      expect(_eval('x_{1}+x_2', {'x_1': 1, 'x_2': 2}), 3);
      expect(_eval(r'\alpha+1', {r'\alpha': 1}), 2);
      expect(
        () => _eval('x+1'),
        throwsA(isA<UndefinedVariable>().having((e) => e.name, 'name', 'x')),
      );
      expect(_eval('e', {'e': 2}), 2, reason: "the note's e wins");
      expect(LatexCalculator.parse(r'2x+y^{2}+\pi+e').variables, {'x', 'y'});
    });

    test('rejects what it does not understand', () {
      for (final latex in [
        '',
        '1+',
        r'\frac{1}',
        '(1+2',
        '1=2',
        r'\pm1',
        r'x\leq2',
        '{}',
      ]) {
        expect(
          () => LatexCalculator.parse(latex),
          throwsA(isA<MathSyntaxError>()),
          reason: latex,
        );
      }
    });
  });

  group('LatexCalculator.parseLine', () {
    test('answers', () {
      final line = LatexCalculator.parseLine(r'12\times4=');
      expect(line, isA<AnswerLine>());
      expect((line as AnswerLine).expr.evaluate(), 48);
      expect(line.assigns, isNull);
      final both = LatexCalculator.parseLine('x=2+3=') as AnswerLine;
      expect(both.assigns, 'x');
      expect(both.expr.evaluate(), 5);
    });

    test('assignments and functions', () {
      final x = LatexCalculator.parseLine('x=5') as AssignmentLine;
      expect((x.name, x.expr.evaluate()), ('x', 5));
      final y = LatexCalculator.parseLine('y=2x+1') as AssignmentLine;
      expect(y.name, 'y');
      expect(y.expr.variables, {'x'});
      expect(LatexCalculator.parseLine(r'\alpha=0.5'), isA<AssignmentLine>());
    });

    test('equations', () {
      for (final latex in ['x=x+1', '2x=4', '2x+3=7', 'x^{2}=4', r'\sin x=1']) {
        expect(
          LatexCalculator.parseLine(latex),
          isA<EquationLine>(),
          reason: latex,
        );
      }
      final line = LatexCalculator.parseLine('ax+b=c') as EquationLine;
      expect(line.unknowns({'a': 2, 'c': 1}), {'x', 'b'});
    });

    test('everything else', () {
      for (final latex in ['1+2=3', r'x\leq2', 'hello', '=', 'x=y=z']) {
        expect(
          LatexCalculator.parseLine(latex),
          isA<OtherLine>(),
          reason: latex,
        );
      }
    });
  });

  group('MathExpr.polynomialIn', () {
    List<double>? poly(String latex, [Map<String, double> values = const {}]) =>
        LatexCalculator.parse(latex).polynomialIn('x', values);

    test('reads polynomials, lowest power first', () {
      expect(poly('2x+3'), [3, 2]);
      expect(poly('(x-1)(x+1)'), [-1, 0, 1]);
      expect(poly(r'\frac{x^{2}}{2}-x'), [0, -1, 0.5]);
      expect(poly('-(x+a)^{2}', {'a': 1}), [-1, -2, -1]);
      expect(poly(r'\sqrt{4}x'), [0, 2]);
      expect(poly('5'), [5]);
    });

    test('rejects anything else', () {
      for (final latex in [
        r'\sin x',
        r'\frac{1}{x}',
        r'\sqrt{x}',
        '2^{x}',
        'x^{-1}',
        'x^{0.5}',
        'x^{11}',
        'x+b',
      ]) {
        expect(poly(latex), isNull, reason: latex);
      }
    });
  });

  test('format', () {
    expect(LatexCalculator.format(48), '48');
    expect(LatexCalculator.format(-3), '-3');
    expect(LatexCalculator.format(2.5), '2.5');
    // Results that don't end within 10 digits keep 6.
    expect(LatexCalculator.format(1 / 3), '0.333333');
    expect(LatexCalculator.format(2 / 3), '0.666667');
    expect(LatexCalculator.format(math.pi), '3.14159');
    expect(LatexCalculator.format(22 / 3), '7.33333');
    expect(LatexCalculator.format(-22 / 3), '-7.33333');
    expect(LatexCalculator.format(1 / 7000), '0.000142857');
    expect(LatexCalculator.format(2e7 / 3), '6666667');
    // Ones that do are exact.
    expect(LatexCalculator.format(12345.67 + 1), '12346.67');
    expect(LatexCalculator.format(0.125), '0.125');
    expect(LatexCalculator.format(0.1 + 0.2), '0.3');
    expect(LatexCalculator.format(math.sin(math.pi)), '0');
    expect(LatexCalculator.format(123456789012), '123456789000');
    expect(LatexCalculator.format(1e25), isNull);
    expect(LatexCalculator.format(double.infinity), isNull);
    expect(LatexCalculator.format(double.nan), isNull);
  });
}
