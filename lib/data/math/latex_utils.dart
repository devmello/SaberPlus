/// Cleans up LaTeX returned by a recognizer so that it can be typeset:
/// trims whitespace, and removes code fences, math delimiters
/// (`$…$`, `$$…$$`, `\(…\)`, `\[…\]`) and display environments
/// (`equation`, `equation*`, `displaymath`, `math`).
///
/// Doesn't check that the result is valid LaTeX.
String normalizeLatex(String latex) {
  var s = latex.trim();
  // Wrappers can be nested, e.g. a code fence around `$$…$$`.
  for (var i = 0; i < 4; i++) {
    final before = s;
    s = _stripCodeFence(s);
    s = _stripDelimiters(s);
    s = _stripEnvironment(s);
    if (s == before) break;
  }
  return s;
}

String _stripCodeFence(String s) {
  if (!s.startsWith('```')) return s;
  s = s.replaceFirst(RegExp(r'^```[\w-]*\s*'), '');
  return s.replaceFirst(RegExp(r'\s*```$'), '').trim();
}

const _delimiters = [
  (r'$$', r'$$'),
  (r'\[', r'\]'),
  (r'\(', r'\)'),
  (r'$', r'$'),
];

String _stripDelimiters(String s) {
  for (final (left, right) in _delimiters) {
    if (s.length >= left.length + right.length &&
        s.startsWith(left) &&
        s.endsWith(right)) {
      return s.substring(left.length, s.length - right.length).trim();
    }
  }
  return s;
}

final _environment = RegExp(
  r'^\\begin\{(equation\*?|displaymath|math)\}([\s\S]*)\\end\{\1\}$',
);

String _stripEnvironment(String s) {
  final match = _environment.firstMatch(s);
  if (match == null) return s;
  return match.group(2)!.trim();
}
