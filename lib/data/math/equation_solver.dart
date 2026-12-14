import 'dart:math' as math;

import 'package:saber/data/math/latex_calculator.dart';

/// Finds the real solutions of an equation with one unknown, like
/// `2x + 3 = 7`, `x^2 = 2`, `(x-1)(x-2)(x-3) = 0`, `\sqrt{x} = 3` or
/// `2^x = 8`.
///
/// Polynomials (up to [MathExpr.maxDegree]) are solved exactly, up to
/// rounding. Anything else is searched for numerically between
/// -[searchLimit] and [searchLimit].
abstract final class EquationSolver {
  /// More solutions than this aren't written: usually the equation
  /// repeats forever, like `\sin x = 0`.
  static const maxSolutions = 4;

  /// How far from 0 the numeric search looks.
  static const searchLimit = 1e4;

  /// The real solutions of [equation] for [unknown], in increasing
  /// order, with [values] for its other variables; or null if there are
  /// none, every number is one, or there are more than [maxSolutions].
  static List<double>? solve(
    EquationLine equation,
    String unknown, [
    Map<String, double> values = const {},
  ]) {
    final left = equation.left.polynomialIn(unknown, values);
    final right = equation.right.polynomialIn(unknown, values);
    final List<double> roots;
    if (left != null && right != null) {
      roots = polynomialRoots([
        for (var i = 0; i < math.max(left.length, right.length); i++)
          (i < left.length ? left[i] : 0) - (i < right.length ? right[i] : 0),
      ]);
    } else {
      double? side(MathExpr expr, double x) {
        try {
          final value = expr.evaluate({...values, unknown: x});
          return value.isFinite ? value : null;
        } on UndefinedVariable {
          return null;
        }
      }

      roots = numericRoots((x) {
        final a = side(equation.left, x), b = side(equation.right, x);
        if (a == null || b == null) return (double.nan, 0);
        return (a - b, a.abs() + b.abs());
      });
    }
    if (roots.isEmpty || roots.length > maxSolutions) return null;
    return roots;
  }

  /// The distinct real roots of the polynomial with [coefficients]
  /// (lowest power first), in increasing order. Empty if it has none,
  /// or if it's constant (no roots, or every number).
  static List<double> polynomialRoots(List<double> coefficients) {
    final p = _trim(coefficients);
    final degree = p.length - 1;
    if (degree < 1) return const [];
    if (degree == 1) return [_snap(-p[0] / p[1])];
    if (degree == 2) return _quadraticRoots(p[0], p[1], p[2]);

    // Real roots are separated by the roots of the derivative.
    final critical = polynomialRoots([
      for (var i = 1; i < p.length; i++) p[i] * i,
    ]);
    final bound =
        1 +
        [for (var i = 0; i < degree; i++) (p[i] / p[degree]).abs()]
            .reduce(math.max);
    final points = [-bound, ...critical, bound];
    final roots = <double>[];
    for (var i = 0; i + 1 < points.length; i++) {
      final a = points[i], b = points[i + 1];
      if (_evaluate(p, a).sign * _evaluate(p, b).sign < 0) {
        roots.add(_bisect((x) => _evaluate(p, x), a, b));
      }
    }
    // A critical point that is a root: a repeated root, like (x-1)^2.
    for (final c in critical) {
      if (_evaluate(p, c).abs() <= 1e-9 * _magnitude(p, c)) roots.add(c);
    }
    return _distinct([for (final root in roots) _snap(_polish(p, root))]);
  }

  /// The roots of [f] between -[searchLimit] and [searchLimit], found
  /// where it changes sign or touches 0. [f] returns the difference of
  /// the two sides and the size of the sides (to tell a root from a
  /// jump, like 1/x at 0), with NaN where it isn't defined.
  static List<double> numericRoots(
    (double, double) Function(double x) f, {
    int samples = 4001,
  }) {
    double value(double x) => f(x).$1;
    bool isRoot(double x, double tolerance) {
      final (difference, size) = f(x);
      return difference.isFinite &&
          difference.abs() <= tolerance * math.max(1, size);
    }

    // Closer together near 0, where solutions usually are.
    final limit = _asinh(searchLimit);
    final xs = [
      for (var i = 0; i < samples; i++)
        _sinh(limit * (2 * i / (samples - 1) - 1)),
    ];
    final ys = [for (final x in xs) value(x)];

    final roots = <double>[];
    for (var i = 0; i < samples; i++) {
      final y = ys[i];
      if (!y.isFinite) continue;
      if (y == 0) {
        roots.add(xs[i]);
        continue;
      }
      if (i > 0 && ys[i - 1].isFinite && ys[i - 1].sign * y.sign < 0) {
        final root = _bisect(value, xs[i - 1], xs[i]);
        if (isRoot(root, 1e-8)) roots.add(root);
      }
      // Touching 0 without crossing it, like (x-1)^2 = 0.
      if (i > 0 &&
          i + 1 < samples &&
          ys[i - 1].isFinite &&
          ys[i + 1].isFinite &&
          ys[i - 1].sign == y.sign &&
          ys[i + 1].sign == y.sign &&
          y.abs() < ys[i - 1].abs() &&
          y.abs() <= ys[i + 1].abs()) {
        final root = _minimize((x) => value(x).abs(), xs[i - 1], xs[i + 1]);
        if (isRoot(root, 1e-10)) roots.add(_snap(root, 1e-6));
      }
    }
    return _distinct([for (final root in roots) _snap(root)]);
  }

  static List<double> _quadraticRoots(double c, double b, double a) {
    final discriminant = b * b - 4 * a * c;
    final scale = math.max(b * b, (4 * a * c).abs());
    if (discriminant.abs() <= 1e-12 * scale) return [_snap(-b / (2 * a))];
    if (discriminant < 0) return const [];
    // Avoids subtracting nearly equal numbers.
    final q = -0.5 * (b + (b < 0 ? -1 : 1) * math.sqrt(discriminant));
    return _distinct([_snap(q / a), _snap(c / q)]);
  }

  /// [p] without leading coefficients that are 0 up to rounding.
  static List<double> _trim(List<double> p) {
    final largest = p.fold(0.0, (m, c) => math.max(m, c.abs()));
    var length = p.length;
    while (length > 0 && p[length - 1].abs() <= 1e-12 * largest) {
      length--;
    }
    return p.sublist(0, length);
  }

  static double _evaluate(List<double> p, double x) =>
      p.reversed.fold(0.0, (sum, c) => sum * x + c);

  /// The size of the terms of [p] at [x], to judge rounding errors.
  static double _magnitude(List<double> p, double x) =>
      p.reversed.fold(0.0, (sum, c) => sum * x.abs() + c.abs());

  /// A few Newton steps on [p] from [x], kept only if they help.
  static double _polish(List<double> p, double x) {
    final derivative = [for (var i = 1; i < p.length; i++) p[i] * i];
    var best = x;
    for (var i = 0; i < 3; i++) {
      final slope = _evaluate(derivative, best);
      if (slope == 0) break;
      final next = best - _evaluate(p, best) / slope;
      if (!next.isFinite ||
          _evaluate(p, next).abs() >= _evaluate(p, best).abs()) {
        break;
      }
      best = next;
    }
    return best;
  }

  /// A root of [f] between [a] and [b], where its sign differs.
  static double _bisect(double Function(double) f, double a, double b) {
    var fa = f(a);
    for (var i = 0; i < 200; i++) {
      final mid = (a + b) / 2;
      if (mid == a || mid == b) break;
      final fm = f(mid);
      if (fm == 0) return mid;
      if (fm.sign == fa.sign) {
        a = mid;
        fa = fm;
      } else {
        b = mid;
      }
    }
    return (a + b) / 2;
  }

  /// Where [f] is smallest between [a] and [b] (golden-section search).
  static double _minimize(double Function(double) f, double a, double b) {
    const ratio = 0.6180339887498949;
    var c = b - ratio * (b - a), d = a + ratio * (b - a);
    for (var i = 0; i < 200 && (b - a).abs() > 1e-15 * (1 + a.abs()); i++) {
      if (f(c) < f(d)) {
        b = d;
      } else {
        a = c;
      }
      c = b - ratio * (b - a);
      d = a + ratio * (b - a);
    }
    return (a + b) / 2;
  }

  /// [x] rounded to a whole number if it's within [tolerance] of one.
  static double _snap(double x, [double tolerance = 1e-9]) {
    final rounded = x.roundToDouble();
    return (x - rounded).abs() <= tolerance * math.max(1, x.abs())
        ? rounded
        : x;
  }

  /// [roots] sorted, without near-duplicates.
  static List<double> _distinct(List<double> roots) {
    final sorted = [...roots]..sort();
    final result = <double>[];
    for (final root in sorted) {
      if (result.isNotEmpty &&
          (root - result.last).abs() <= 1e-9 * math.max(1, root.abs())) {
        continue;
      }
      result.add(root);
    }
    return result;
  }

  static double _sinh(double x) => (math.exp(x) - math.exp(-x)) / 2;
  static double _asinh(double x) => math.log(x + math.sqrt(x * x + 1));
}
