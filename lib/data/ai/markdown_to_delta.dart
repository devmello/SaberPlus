import 'package:flutter_quill/quill_delta.dart';

/// Converts the small subset of Markdown that the writing tools ask the
/// AI assistant for into a Quill [Delta]: `#`/`##`/`###` headings,
/// bullet and numbered lists (indented with spaces), `>` quotes,
/// **bold** and *italic*. Anything else is kept as plain text.
abstract final class MarkdownToDelta {
  static final _heading = RegExp(r'^(#{1,6})\s+(.*?)\s*#*$');
  static final _bullet = RegExp(r'^[-*+]\s+(.*)$');
  static final _numbered = RegExp(r'^(\d{1,3}[.)])\s+(.*)$');
  static final _quote = RegExp(r'^>\s?(.*)$');
  static final _rule = RegExp(r'^([-*_])(\s*\1){2,}$');
  static final _inline = RegExp(
    r'\*\*(.+?)\*\*|__(.+?)__|(?<![\w*\\])\*(?!\s)(.+?)(?<!\s)\*(?![\w*])'
    r'|(?<![\w\\])_(?!\s)(.+?)(?<!\s)_(?!\w)|`([^`]+)`',
  );
  static final _escape = RegExp(r'\\([\\`*_{}\[\]()#+\-.!>])');

  /// Every line of the result ends with a newline, as Quill requires.
  /// Runs of blank lines become one, and blank lines at the start and
  /// end are dropped. Never empty: Quill documents need a newline.
  static Delta convert(String markdown) {
    final delta = Delta();
    for (final line in _lines(markdown)) {
      if (line != null) _insertInline(delta, line.text);
      delta.insert('\n', line?.block);
    }
    if (delta.isEmpty) delta.insert('\n');
    return delta;
  }

  /// The text of [markdown] without its markup. List items keep a
  /// bullet or their number, so they still read as a list.
  static String plainText(String markdown) => _lines(markdown)
      .map((line) {
        if (line == null) return '';
        final text = _stripInline(line.text);
        return line.marker == null ? text : '${line.marker} $text';
      })
      .join('\n');

  /// The lines of [markdown], with null for a blank line.
  static List<_Line?> _lines(String markdown) {
    final lines = <_Line?>[];
    for (final rawLine in markdown.replaceAll('\r\n', '\n').split('\n')) {
      final trimmed = rawLine.trim();
      if (trimmed.startsWith('```') || _rule.hasMatch(trimmed)) continue;
      if (trimmed.isEmpty) {
        if (lines.isNotEmpty && lines.last != null) lines.add(null);
        continue;
      }
      lines.add(_parseLine(rawLine, trimmed));
    }
    if (lines.isNotEmpty && lines.last == null) lines.removeLast();
    return lines;
  }

  static _Line _parseLine(String rawLine, String trimmed) {
    final indent = _indentLevel(rawLine);
    if (_heading.firstMatch(trimmed) case final match?) {
      final level = match.group(1)!.length;
      return _Line(match.group(2)!, {'header': level > 3 ? 3 : level});
    }
    if (_bullet.firstMatch(trimmed) case final match?) {
      return _Line(match.group(1)!, {
        'list': 'bullet',
        if (indent > 0) 'indent': indent,
      }, marker: '•');
    }
    if (_numbered.firstMatch(trimmed) case final match?) {
      return _Line(match.group(2)!, {
        'list': 'ordered',
        if (indent > 0) 'indent': indent,
      }, marker: match.group(1));
    }
    if (_quote.firstMatch(trimmed) case final match?) {
      return _Line(match.group(1)!, {'blockquote': true});
    }
    return _Line(trimmed, null);
  }

  /// Two spaces (or a tab) per level, up to 4 levels.
  static int _indentLevel(String line) {
    var spaces = 0;
    for (final char in line.split('')) {
      if (char == ' ') {
        spaces++;
      } else if (char == '\t') {
        spaces += 4;
      } else {
        break;
      }
    }
    final level = spaces ~/ 2;
    return level > 4 ? 4 : level;
  }

  static void _insertInline(Delta delta, String text) {
    var start = 0;
    for (final match in _inline.allMatches(text)) {
      if (match.start > start) {
        delta.insert(_unescape(text.substring(start, match.start)));
      }
      final bold = match.group(1) ?? match.group(2);
      final italic = match.group(3) ?? match.group(4);
      if (bold != null) {
        delta.insert(_unescape(bold), {'bold': true});
      } else if (italic != null) {
        delta.insert(_unescape(italic), {'italic': true});
      } else {
        delta.insert(match.group(5)!); // `code` as plain text
      }
      start = match.end;
    }
    if (start < text.length) delta.insert(_unescape(text.substring(start)));
  }

  static String _stripInline(String text) => _unescape(
    text.replaceAllMapped(
      _inline,
      (match) =>
          match.group(1) ??
          match.group(2) ??
          match.group(3) ??
          match.group(4) ??
          match.group(5)!,
    ),
  );

  static String _unescape(String text) =>
      text.replaceAllMapped(_escape, (match) => match.group(1)!);
}

class const _Line(
  final String text,
  final Map<String, dynamic>? block, {
  final String? marker,
});
