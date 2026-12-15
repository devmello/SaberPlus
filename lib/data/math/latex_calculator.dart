import 'dart:math' as math;
import 'dart:math' show max;

/// Evaluates math written as LaTeX, as the recognizer writes it:
/// `12\times4`, `\frac{1}{2}+x^{2}`, `\sqrt{2}`, `\sin 30^{\circ}`.
///
/// Supports numbers, `+ - × · ÷ /`, implied multiplication (`2x`,
/// `2(x+1)`), powers, roots, `| |`, `!`, `%`, degrees, π and e, the
/// common functions, and single-letter variables (with subscripts, and
/// Greek letters). It evaluates; `EquationSolver` solves equations.
abstract final class LatexCalculator {
  /// Parses [latex] as an expression.
  ///
  /// Throws [MathSyntaxError] if it isn't one.
  static MathExpr parse(String latex) => _Parser(_tokenize(latex)).parseAll();

  /// Reads one line of handwriting (see [MathLine]).
  static MathLine parseLine(String latex) {
    final parts = _splitTopLevel(latex, '=');
    try {
      if (parts.length >= 2 && parts.last.trim().isEmpty) {
        // `2+3=` or `x=2+3=`: answer the part before the last `=`.
        final expr = parse(parts[parts.length - 2]);
        final name = parts.length == 3 ? _variableName(parts.first) : null;
        return AnswerLine(expr, assigns: name);
      }
      if (parts.length == 2) {
        final name = _variableName(parts.first);
        final right = parse(parts.last);
        if (name != null && !right.variables.contains(name)) {
          return AssignmentLine(name, right);
        }
        final left = parse(parts.first);
        if (left.variables.isNotEmpty || right.variables.isNotEmpty) {
          return EquationLine(left, right);
        }
      }
    } on MathSyntaxError {
      return const OtherLine();
    }
    return const OtherLine();
  }

  /// [value] as the answer is written: exact up to 10 significant
  /// digits, without an exponent. A result that doesn't end by then,
  /// like 1/3 or π, keeps 6, so it fits beside the line. Null if
  /// there's no sensible answer (infinite, not a number, or too large
  /// to write out).
  static String? format(double value) {
    if (!value.isFinite) return null;
    if (value.abs() < 1e-12) return '0';
    final rounded = double.parse(value.toStringAsPrecision(10));
    if (rounded.abs() >= 1e21) return null;
    final digits = _significantDigits(rounded) < 10 ? 10 : 6;
    // That many significant digits: count the digits before the point,
    // or the zeros after it for numbers below 1. The digits before the
    // point are always kept.
    final magnitude = (math.log(rounded.abs()) / math.ln10).floor() + 1;
    final decimals = (digits - magnitude).clamp(0, 20);
    var text = rounded.toStringAsFixed(decimals);
    if (text.contains('.')) {
      text = text.replaceFirst(RegExp(r'0+$'), '');
      if (text.endsWith('.')) text = text.substring(0, text.length - 1);
    }
    return text == '-0' ? '0' : text;
  }

  /// How many of [value]'s first 10 significant digits are needed:
  /// 2 for 2.5, 10 for 1/3.
  static int _significantDigits(double value) => value
      .abs()
      .toStringAsPrecision(10)
      .split('e')
      .first
      .replaceAll('.', '')
      .replaceFirst(RegExp(r'^0+'), '')
      .replaceFirst(RegExp(r'0+$'), '')
      .length;

  /// The variable [latex] names, e.g. `x`, `x_1` or `\alpha`, or null.
  static String? _variableName(String latex) {
    try {
      final expr = parse(latex);
      return expr is _Var ? expr.name : null;
    } on MathSyntaxError {
      return null;
    }
  }

  /// Splits [latex] at [separator] outside braces.
  static List<String> _splitTopLevel(String latex, String separator) {
    final parts = <String>[];
    var depth = 0, start = 0;
    for (var i = 0; i < latex.length; i++) {
      final char = latex[i];
      if (char == r'\') {
        i++; // skip escaped characters like \{
      } else if (char == '{') {
        depth++;
      } else if (char == '}') {
        depth--;
      } else if (char == separator && depth == 0) {
        parts.add(latex.substring(start, i));
        start = i + 1;
      }
    }
    parts.add(latex.substring(start));
    return parts;
  }
}

/// What a line of handwritten math is for.
sealed class MathLine {
  const new();
}

/// `expr =`: wants an answer. `x = expr =` also assigns [assigns].
class AnswerLine extends MathLine {
  const new(this.expr, {this.assigns});
  final MathExpr expr;
  final String? assigns;
}

/// `x = expr`: defines a variable, or a function of the variables
/// [expr] uses that aren't defined (`y = 2x + 1`), which can be graphed.
class AssignmentLine extends MathLine {
  const new(this.name, this.expr);
  final String name;
  final MathExpr expr;
}

/// `left = right` with variables, such as `2x + 3 = 7` or `x = 2x - 3`,
/// which can be solved if one of its variables has no value.
class EquationLine extends MathLine {
  const new(this.left, this.right);
  final MathExpr left, right;

  /// The variables it uses that have no value in [values].
  Set<String> unknowns(Map<String, double> values) => {
    ...left.variables,
    ...right.variables,
  }.where((name) => !values.containsKey(name)).toSet();
}

/// Anything else, such as `1+2=3` or `x \leq 2`.
class OtherLine extends MathLine {
  const new();
}

/// The LaTeX isn't an expression the calculator understands.
class MathSyntaxError implements Exception {
  const new(this.message);
  final String message;
  @override
  String toString() => 'MathSyntaxError: $message';
}

/// The expression uses a variable that has no value.
class UndefinedVariable implements Exception {
  const new(this.name);
  final String name;
  @override
  String toString() => 'UndefinedVariable: $name';
}

/// A parsed expression.
sealed class MathExpr {
  const new();

  /// Evaluates this with [variables]. Throws [UndefinedVariable].
  /// Results can be infinite or NaN (see [LatexCalculator.format]).
  double evaluate([Map<String, double> variables = const {}]);

  /// The variables this uses, without constants like π.
  Set<String> get variables;

  /// The highest degree [polynomialIn] works out.
  static const maxDegree = 10;

  /// The coefficients of this as a polynomial in [name], lowest power
  /// first, with [values] for its other variables; or null if it isn't
  /// one (e.g. `\sin x` or `\frac{1}{x}`), its degree is above
  /// [maxDegree], or another variable has no value.
  List<double>? polynomialIn(
    String name, [
    Map<String, double> values = const {},
  ]) {
    try {
      return _polynomial(name, values);
    } on UndefinedVariable {
      return null;
    }
  }

  List<double>? _polynomial(String name, Map<String, double> values);
}

class _Num extends MathExpr {
  const new(this.value);
  final double value;
  @override
  double evaluate([Map<String, double> variables = const {}]) => value;
  @override
  Set<String> get variables => const {};
  @override
  List<double>? _polynomial(String name, Map<String, double> values) => [value];
}

class _Var extends MathExpr {
  const new(this.name);
  final String name;

  /// Constants, unless the note defines a variable with the same name.
  static const constants = {'e': math.e, r'\pi': math.pi};

  @override
  double evaluate([Map<String, double> variables = const {}]) {
    final value = variables[name] ?? constants[name];
    if (value == null) throw UndefinedVariable(name);
    return value;
  }

  @override
  Set<String> get variables => constants.containsKey(name) ? const {} : {name};

  @override
  List<double>? _polynomial(String name, Map<String, double> values) =>
      name == this.name ? [0, 1] : [evaluate(values)];
}

class _Unary extends MathExpr {
  const new(this.op, this.arg);
  final double Function(double) op;
  final MathExpr arg;
  @override
  double evaluate([Map<String, double> variables = const {}]) =>
      op(arg.evaluate(variables));
  @override
  Set<String> get variables => arg.variables;

  @override
  List<double>? _polynomial(String name, Map<String, double> values) {
    if (!arg.variables.contains(name)) return [evaluate(values)];
    if (op != _negate) return null;
    final p = arg._polynomial(name, values);
    return p == null ? null : [for (final c in p) -c];
  }
}

class _Binary extends MathExpr {
  const new(this.op, this.left, this.right);
  final double Function(double, double) op;
  final MathExpr left, right;
  @override
  double evaluate([Map<String, double> variables = const {}]) =>
      op(left.evaluate(variables), right.evaluate(variables));
  @override
  Set<String> get variables => {...left.variables, ...right.variables};

  @override
  List<double>? _polynomial(String name, Map<String, double> values) {
    final inLeft = left.variables.contains(name);
    final inRight = right.variables.contains(name);
    if (!inLeft && !inRight) return [evaluate(values)];
    if (op == _pow) {
      if (inRight) return null;
      final n = right.evaluate(values);
      if (n < 0 || n != n.roundToDouble() || n > MathExpr.maxDegree) {
        return null;
      }
      final base = left._polynomial(name, values);
      if (base == null) return null;
      List<double>? result = [1];
      for (var i = 0; i < n && result != null; i++) {
        result = _polyMultiply(result, base);
      }
      return result;
    }
    final a = left._polynomial(name, values);
    final b = right._polynomial(name, values);
    if (a == null || b == null) return null;
    if (op == _add) return _polyAdd(a, b, 1);
    if (op == _subtract) return _polyAdd(a, b, -1);
    if (op == _multiply) return _polyMultiply(a, b);
    if (op == _divide && !inRight) return [for (final c in a) c / b.single];
    return null;
  }
}

/// [a] + [sign] × [b], for polynomials as in [MathExpr.polynomialIn].
List<double> _polyAdd(List<double> a, List<double> b, double sign) => [
  for (var i = 0; i < max(a.length, b.length); i++)
    (i < a.length ? a[i] : 0) + sign * (i < b.length ? b[i] : 0),
];

/// [a] × [b], or null if the degree is above [MathExpr.maxDegree].
List<double>? _polyMultiply(List<double> a, List<double> b) {
  if (a.length + b.length - 2 > MathExpr.maxDegree) return null;
  final result = List<double>.filled(a.length + b.length - 1, 0);
  for (var i = 0; i < a.length; i++) {
    for (var j = 0; j < b.length; j++) {
      result[i + j] += a[i] * b[j];
    }
  }
  return result;
}

// Tokens: numbers, single characters, and commands like \frac.
class _Token {
  const new(this.text, {this.number});
  final String text;
  final double? number;
  bool get isNumber => number != null;
  @override
  String toString() => text;
}

/// Commands that are spacing or sizing, and mean nothing here.
const _ignored = {
  r'\left',
  r'\right',
  r'\,',
  r'\;',
  r'\:',
  r'\!',
  r'\ ',
  r'\quad',
  r'\qquad',
  r'\displaystyle',
  r'\big',
  r'\Big',
  r'\bigg',
  r'\Bigg',
};

List<_Token> _tokenize(String latex) {
  final tokens = <_Token>[];
  var i = 0;
  while (i < latex.length) {
    final char = latex[i];
    if (char.trim().isEmpty) {
      i++;
    } else if (_isDigit(char) || (char == '.' && _digitAt(latex, i + 1))) {
      // Digits separated by spaces are one number: the recognizer
      // sometimes spaces out handwritten digits.
      final buffer = StringBuffer();
      var seenPoint = false;
      while (i < latex.length) {
        final c = latex[i];
        if (_isDigit(c)) {
          buffer.write(c);
        } else if (c == '.' && !seenPoint && _digitAhead(latex, i + 1)) {
          buffer.write(c);
          seenPoint = true;
        } else if (c == ' ' && _digitAhead(latex, i + 1)) {
          // continue the number
        } else {
          break;
        }
        i++;
      }
      final text = buffer.toString();
      tokens.add(_Token(text, number: double.parse(text)));
    } else if (char == r'\') {
      final match = RegExp(r'\\([a-zA-Z]+|.)').matchAsPrefix(latex, i);
      if (match == null) throw const MathSyntaxError(r'lone \');
      final command = match[0]!;
      i = match.end;
      if (_ignored.contains(command)) continue;
      tokens.add(
        _Token(switch (command) {
          r'\{' => '(',
          r'\}' => ')',
          r'\lbrace' || r'\lparen' => '(',
          r'\rbrace' || r'\rparen' => ')',
          r'\vert' || r'\lvert' || r'\rvert' || r'\mid' => '|',
          r'\dfrac' || r'\tfrac' => r'\frac',
          r'\cdot' || r'\ast' || r'\times' => '*',
          r'\div' => '/',
          r'\%' => '%',
          _ => command,
        }),
      );
    } else {
      tokens.add(
        _Token(switch (char) {
          '[' => '(',
          ']' => ')',
          _ => char,
        }),
      );
      i++;
    }
  }
  return tokens;
}

bool _isDigit(String c) => c.codeUnitAt(0) >= 48 && c.codeUnitAt(0) <= 57;
bool _digitAt(String s, int i) => i < s.length && _isDigit(s[i]);

/// Whether a digit follows at [i], after any spaces.
bool _digitAhead(String s, int i) {
  while (i < s.length && s[i] == ' ') {
    i++;
  }
  return _digitAt(s, i);
}

const _functions = <String, double Function(double)>{
  r'\sin': math.sin,
  r'\cos': math.cos,
  r'\tan': math.tan,
  r'\cot': _cot,
  r'\sec': _sec,
  r'\csc': _csc,
  r'\arcsin': math.asin,
  r'\arccos': math.acos,
  r'\arctan': math.atan,
  r'\sinh': _sinh,
  r'\cosh': _cosh,
  r'\tanh': _tanh,
  r'\ln': math.log,
  r'\log': _log10,
  r'\lg': _log10,
  r'\exp': math.exp,
};

double _cot(double x) => 1 / math.tan(x);
double _sec(double x) => 1 / math.cos(x);
double _csc(double x) => 1 / math.sin(x);
double _sinh(double x) => (math.exp(x) - math.exp(-x)) / 2;
double _cosh(double x) => (math.exp(x) + math.exp(-x)) / 2;
double _tanh(double x) => _sinh(x) / _cosh(x);
double _log10(double x) => math.log(x) / math.ln10;

double _factorial(double n) {
  if (n < 0 || n != n.roundToDouble() || n > 170) return double.nan;
  var result = 1.0;
  for (var i = 2; i <= n; i++) {
    result *= i;
  }
  return result;
}

const _greek = {
  r'\alpha',
  r'\beta',
  r'\gamma',
  r'\delta',
  r'\epsilon',
  r'\varepsilon',
  r'\zeta',
  r'\eta',
  r'\theta',
  r'\vartheta',
  r'\iota',
  r'\kappa',
  r'\lambda',
  r'\mu',
  r'\nu',
  r'\xi',
  r'\rho',
  r'\sigma',
  r'\tau',
  r'\upsilon',
  r'\phi',
  r'\varphi',
  r'\chi',
  r'\psi',
  r'\omega',
  r'\Gamma',
  r'\Delta',
  r'\Theta',
  r'\Lambda',
  r'\Xi',
  r'\Sigma',
  r'\Upsilon',
  r'\Phi',
  r'\Psi',
  r'\Omega',
  r'\pi',
};

class _Parser {
  new(this.tokens);
  final List<_Token> tokens;
  var _pos = 0;

  /// How many `|…|` are open, so a `|` closes one instead of opening.
  var _absDepth = 0;

  _Token? get _peek => _pos < tokens.length ? tokens[_pos] : null;
  bool _at(String text) => _peek?.text == text;

  _Token _next() {
    if (_pos >= tokens.length) throw const MathSyntaxError('unexpected end');
    return tokens[_pos++];
  }

  void _expect(String text) {
    final token = _next();
    if (token.text != text) {
      throw MathSyntaxError('expected $text, found $token');
    }
  }

  MathExpr parseAll() {
    if (tokens.isEmpty) throw const MathSyntaxError('empty');
    final expr = _sum();
    if (_peek != null) throw MathSyntaxError('unexpected $_peek');
    return expr;
  }

  MathExpr _sum() {
    var expr = _product();
    while (_at('+') || _at('-')) {
      final plus = _next().text == '+';
      final right = _product();
      expr = _Binary(plus ? _add : _subtract, expr, right);
    }
    return expr;
  }

  MathExpr _product() {
    var expr = _unary();
    while (true) {
      if (_at('*') || _at('/')) {
        final times = _next().text == '*';
        final right = _unary();
        expr = _Binary(times ? _multiply : _divide, expr, right);
      } else if (_startsAtom()) {
        expr = _Binary(_multiply, expr, _power());
      } else {
        return expr;
      }
    }
  }

  MathExpr _unary() {
    if (_at('-')) {
      _next();
      return _Unary(_negate, _unary());
    }
    if (_at('+')) {
      _next();
      return _unary();
    }
    return _power();
  }

  MathExpr _power() {
    final base = _postfix();
    if (!_at('^')) return base;
    _next();
    if (_at('{') &&
        _pos + 2 < tokens.length &&
        tokens[_pos + 1].text == r'\circ' &&
        tokens[_pos + 2].text == '}') {
      _pos += 3;
      return _Binary(_multiply, base, const _Num(math.pi / 180));
    }
    if (_at(r'\circ')) {
      _next();
      return _Binary(_multiply, base, const _Num(math.pi / 180));
    }
    // Right-associative: 2^3^2 = 2^9.
    final exponent = _at('{') ? _group() : _unaryPower();
    return _Binary(_pow, base, exponent);
  }

  /// An exponent written without braces, like `x^2` or `x^-1`.
  MathExpr _unaryPower() {
    if (_at('-')) {
      _next();
      return _Unary(_negate, _power());
    }
    return _power();
  }

  MathExpr _postfix() {
    var expr = _atom();
    while (true) {
      if (_at('!')) {
        _next();
        expr = _Unary(_factorial, expr);
      } else if (_at('%')) {
        _next();
        expr = _Binary(_multiply, expr, const _Num(0.01));
      } else {
        return expr;
      }
    }
  }

  bool _startsAtom() {
    final token = _peek;
    if (token == null) return false;
    if (token.isNumber) return true;
    final text = token.text;
    if (text == '|') return _absDepth == 0;
    return text == '(' ||
        text == '{' ||
        text == r'\frac' ||
        text == r'\sqrt' ||
        text == r'\operatorname' ||
        text == r'\mathrm' ||
        _functions.containsKey(text) ||
        _greek.contains(text) ||
        _isLetter(text);
  }

  static bool _isLetter(String text) =>
      text.length == 1 && RegExp('[a-zA-Z]').hasMatch(text);

  MathExpr _group() {
    _expect('{');
    final expr = _sum();
    _expect('}');
    return expr;
  }

  MathExpr _atom() {
    final token = _next();
    if (token.isNumber) return _Num(token.number!);
    final text = token.text;
    switch (text) {
      case '(':
        final expr = _sum();
        _expect(')');
        return expr;
      case '{':
        final expr = _sum();
        _expect('}');
        return expr;
      case '|':
        _absDepth++;
        final expr = _sum();
        _absDepth--;
        _expect('|');
        return _Unary(_abs, expr);
      case r'\frac':
        final numerator = _group();
        final denominator = _group();
        return _Binary(_divide, numerator, denominator);
      case r'\sqrt':
        MathExpr? index;
        if (_at('(')) {
          // \sqrt[3]{x}: the tokenizer turned [ ] into ( ).
          _next();
          index = _sum();
          _expect(')');
        }
        final radicand = _at('{') ? _group() : _power();
        return index == null
            ? _Unary(math.sqrt, radicand)
            : _Binary(_root, index, radicand);
      case r'\operatorname' || r'\mathrm':
        // \mathrm{e}, \operatorname{sin}: read the name inside.
        _expect('{');
        final name = StringBuffer();
        while (!_at('}')) {
          name.write(_next().text);
        }
        _next();
        final command = '\\$name';
        if (_functions.containsKey(command)) return _function(command);
        if (name.length == 1) return _variable(name.toString());
        throw MathSyntaxError('unknown name $name');
    }
    if (_functions.containsKey(text)) return _function(text);
    if (_greek.contains(text) || _isLetter(text)) return _variable(text);
    throw MathSyntaxError('unexpected $token');
  }

  /// A variable with an optional subscript: `x`, `x_1`, `x_{12}`.
  MathExpr _variable(String name) {
    if (!_at('_')) return _Var(name);
    _next();
    final subscript = StringBuffer();
    if (_at('{')) {
      _next();
      while (!_at('}')) {
        subscript.write(_next().text);
      }
      _next();
    } else {
      subscript.write(_next().text);
    }
    return _Var('${name}_$subscript');
  }

  /// `\sin x`, `\sin(x)`, `\sin^{2} x`, `\log_{2} 8`.
  MathExpr _function(String name) {
    MathExpr? base, power;
    if (name == r'\log' && _at('_')) {
      _next();
      base = _at('{') ? _group() : _atom();
    }
    if (_at('^')) {
      _next();
      power = _at('{') ? _group() : _atom();
    }
    // The argument: a bracket, or what follows up to the next + or -
    // (\sin 2x is sin(2x)).
    MathExpr argument;
    if (_at('(')) {
      _next();
      argument = _sum();
      _expect(')');
    } else {
      argument = _power();
      while (_startsAtom() && !_functions.containsKey(_peek!.text)) {
        argument = _Binary(_multiply, argument, _power());
      }
    }
    MathExpr result = base == null
        ? _Unary(_functions[name]!, argument)
        : _Binary(_logBase, base, argument);
    if (power != null) result = _Binary(_pow, result, power);
    return result;
  }
}

double _add(double a, double b) => a + b;
double _subtract(double a, double b) => a - b;
double _multiply(double a, double b) => a * b;
double _divide(double a, double b) => a / b;
double _negate(double a) => -a;
double _abs(double a) => a.abs();
double _logBase(double base, double x) => math.log(x) / math.log(base);

/// The [n]th root of [x], real for odd roots of negative numbers.
double _root(double n, double x) {
  if (x < 0 && n == n.roundToDouble() && n.round().isOdd) {
    return -math.pow(-x, 1 / n).toDouble();
  }
  return math.pow(x, 1 / n).toDouble();
}

double _pow(double a, double b) => math.pow(a, b).toDouble();
