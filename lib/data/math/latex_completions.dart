/// Suggestions for the LaTeX command being typed, such as `\frac{}{}`
/// for `\fr`.
///
/// Matching is a prefix search over a fixed list of about 170 commands,
/// cheap enough to run on every keystroke on the UI isolate. It never
/// uses the recognition model.
abstract final class LatexCompletions {
  /// Where the cursor goes in a template.
  static const cursor = '•';

  /// At most this many suggestions are offered.
  static const maxSuggestions = 8;

  /// Templates, most used first. [cursor] marks where the cursor goes;
  /// without it, the cursor goes after the command.
  static const templates = [
    // Structures
    r'\frac{•}{}', r'\sqrt{•}', r'\sqrt[•]{}', r'\sum_{•}^{}',
    r'\int_{•}^{}', r'\lim_{•}', r'\prod_{•}^{}', r'\left(•\right)',
    r'\left[•\right]', r'\left\{•\right\}', r'\left|•\right|',
    r'\dfrac{•}{}', r'\binom{•}{}', r'\overline{•}', r'\underline{•}',
    r'\vec{•}', r'\hat{•}', r'\bar{•}', r'\dot{•}', r'\ddot{•}',
    r'\tilde{•}', r'\mathbb{•}', r'\mathcal{•}', r'\mathrm{•}',
    r'\mathbf{•}', r'\text{•}', r'\operatorname{•}',
    r'\begin{pmatrix}•\end{pmatrix}', r'\begin{bmatrix}•\end{bmatrix}',
    r'\begin{cases}•\end{cases}', r'\begin{aligned}•\end{aligned}',
    r'\oint_{•}', r'\iint_{•}', r'\iiint_{•}',
    // Greek
    r'\alpha', r'\beta', r'\gamma', r'\delta', r'\epsilon',
    r'\varepsilon', r'\zeta', r'\eta', r'\theta', r'\vartheta', r'\iota',
    r'\kappa', r'\lambda', r'\mu', r'\nu', r'\xi', r'\pi', r'\varpi',
    r'\rho', r'\sigma', r'\tau', r'\upsilon', r'\phi', r'\varphi',
    r'\chi', r'\psi', r'\omega', r'\Gamma', r'\Delta', r'\Theta',
    r'\Lambda', r'\Xi', r'\Pi', r'\Sigma', r'\Upsilon', r'\Phi', r'\Psi',
    r'\Omega',
    // Operators
    r'\times', r'\cdot', r'\div', r'\pm', r'\mp', r'\ast', r'\star',
    r'\circ', r'\bullet', r'\oplus', r'\otimes', r'\cup', r'\cap',
    r'\setminus', r'\wedge', r'\vee', r'\cdots', r'\ldots', r'\vdots',
    r'\ddots',
    // Relations
    r'\leq', r'\geq', r'\neq', r'\approx', r'\equiv', r'\sim', r'\simeq',
    r'\cong', r'\propto', r'\ll', r'\gg', r'\in', r'\notin', r'\subset',
    r'\subseteq', r'\supset', r'\supseteq', r'\perp', r'\parallel',
    r'\mid',
    // Arrows
    r'\to', r'\rightarrow', r'\leftarrow', r'\leftrightarrow',
    r'\Rightarrow', r'\Leftarrow', r'\Leftrightarrow', r'\mapsto',
    r'\implies', r'\iff', r'\uparrow', r'\downarrow', r'\longrightarrow',
    // Symbols
    r'\infty', r'\partial', r'\nabla', r'\forall', r'\exists', r'\neg',
    r'\emptyset', r'\varnothing', r'\angle', r'\triangle', r'\hbar',
    r'\ell', r'\Re', r'\Im', r'\aleph', r'\prime',
    // Functions
    r'\sin', r'\cos', r'\tan', r'\log', r'\ln', r'\exp', r'\cot', r'\sec',
    r'\csc', r'\arcsin', r'\arccos', r'\arctan', r'\sinh', r'\cosh',
    r'\tanh', r'\max', r'\min', r'\sup', r'\inf', r'\det', r'\dim',
    r'\ker', r'\gcd', r'\deg', r'\arg', r'\Pr', r'\lg',
    // Spacing
    r'\quad', r'\qquad',
  ];

  static final _commandName = RegExp(r'^\\([a-zA-Z]+)');
  static final _letter = RegExp('[a-zA-Z]');

  /// The command name of [template], e.g. `frac` for `\frac{•}{}`.
  static String nameOf(String template) =>
      _commandName.firstMatch(template)![1]!;

  /// [template] as shown to the user, without the [cursor] mark.
  static String labelOf(String template) => template.replaceAll(cursor, '');

  /// The start of the `\command` being typed at [cursor], or null.
  ///
  /// Only when the cursor is at the end of the command's letters, and
  /// not after `\\` (a line break).
  static int? prefixStart(String text, int cursor) {
    if (cursor < 0 || cursor > text.length) return null;
    if (cursor < text.length && _letter.hasMatch(text[cursor])) return null;
    var start = cursor;
    while (start > 0 && _letter.hasMatch(text[start - 1])) {
      start--;
    }
    if (start == cursor || start == 0 || text[start - 1] != r'\') return null;
    if (start >= 2 && text[start - 2] == r'\') return null;
    return start - 1;
  }

  /// The templates that complete the command being typed at [cursor]:
  /// prefix matches, those with the same capitals first, then by use.
  /// Empty if nothing is being typed or the command is already complete.
  static List<String> suggest(String text, int cursor) {
    final start = prefixStart(text, cursor);
    if (start == null) return const [];
    final typed = text.substring(start + 1, cursor);
    final lower = typed.toLowerCase();
    final matches = [
      for (final template in templates)
        if (nameOf(template).toLowerCase().startsWith(lower)) template,
    ];
    if (matches.length == 1 && nameOf(matches.single) == typed) {
      return const [];
    }
    // A stable sort: exact-case matches first, keeping list order.
    final exact = [
      for (final m in matches)
        if (nameOf(m).startsWith(typed)) m,
    ];
    return [
      ...exact,
      for (final m in matches)
        if (!exact.contains(m)) m,
    ].take(maxSuggestions).toList();
  }

  /// Replaces the command being typed at [cursor] with [template].
  ///
  /// The cursor goes to the template's [cursor] mark; a command without
  /// one gets a space after it, so the next letter can't run into it.
  static ({String text, int cursor}) apply(
    String text,
    int cursor,
    String template,
  ) {
    final start = prefixStart(text, cursor)!;
    final mark = template.indexOf(LatexCompletions.cursor);
    final inserted = mark < 0 ? '$template ' : labelOf(template);
    return (
      text: text.replaceRange(start, cursor, inserted),
      cursor: start + (mark < 0 ? inserted.length : mark),
    );
  }
}
