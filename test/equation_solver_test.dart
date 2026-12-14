import 'package:flutter_test/flutter_test.dart';
import 'package:saber/data/math/equation_solver.dart';
import 'package:saber/data/math/latex_calculator.dart';

void main() {
  /// The solutions of [latex] for x, as the app writes them.
  List<String>? solve(String latex, [Map<String, double> values = const {}]) {
    final line = LatexCalculator.parseLine(latex) as EquationLine;
    return EquationSolver.solve(
      line,
      'x',
      values,
    )?.map((x) => LatexCalculator.format(x)!).toList();
  }

  group('EquationSolver.solve', () {
    test('linear equations', () {
      expect(solve('2x+3=7'), ['2']);
      expect(solve('3(x-1)=2x+5'), ['8']);
      expect(solve('x=2x-3'), ['3']);
      expect(solve(r'\frac{x+1}{2}=3'), ['5']);
      expect(solve('0.1x=0.3'), ['3']);
      expect(solve('3x=1'), ['0.3333333333']);
    });

    test('uses the values of other variables', () {
      expect(solve('ax+1=7', {'a': 3}), ['2']);
    });

    test('quadratics and higher powers', () {
      expect(solve('x^{2}=4'), ['-2', '2']);
      expect(solve('x^{2}=2'), ['-1.414213562', '1.414213562']);
      expect(solve('x^{2}-2x+1=0'), ['1']);
      expect(solve('x^{2}=0'), ['0']);
      expect(solve('x^{3}=8'), ['2']);
      expect(solve('(x-1)(x-2)(x-3)=0'), ['1', '2', '3']);
      expect(solve('x^{4}-5x^{2}+4=0'), ['-2', '-1', '1', '2']);
      expect(solve('(x-1)^{2}(x+2)=0'), ['-2', '1']);
      expect(solve('x^{3}-x=0'), ['-1', '0', '1']);
    });

    test('other equations, numerically', () {
      expect(solve(r'\sqrt{x}=3'), ['9']);
      expect(solve('2^{x}=8'), ['3']);
      expect(solve(r'\frac{1}{x}=4'), ['0.25']);
      expect(solve(r'\log x=2'), ['100']);
      expect(solve(r'\ln x=1'), ['2.718281828']);
      expect(solve('|x-3|=0'), ['3']);
      expect(solve('|x|=5'), ['-5', '5']);
    });

    test('nothing when there is no single answer to write', () {
      for (final latex in [
        'x^{2}=-1', // no real solution
        'x+1=x+2', // never true
        'x=x', // always true
        r'\sin x=0.5', // repeats forever
        r'\frac{1}{x}=0', // only at infinity
        '(x-1)(x-2)(x-3)(x-4)(x-5)=0', // too many to write
      ]) {
        expect(solve(latex), isNull, reason: latex);
      }
    });
  });

  test('polynomialRoots', () {
    expect(EquationSolver.polynomialRoots([-6, 11, -6, 1]), [1, 2, 3]);
    expect(EquationSolver.polynomialRoots([1, 0, 1]), isEmpty);
    expect(EquationSolver.polynomialRoots([5]), isEmpty);
    expect(EquationSolver.polynomialRoots([0, 0, 0, 1]), [0]);
  });
}
