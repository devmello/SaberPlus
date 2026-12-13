import 'dart:math';

/// One edit to a Quill document:
/// replace [length] characters at [index] with [text].
class const TextEdit({
  required final int index,
  required final int length,
  required final String text,
});

/// Decides where recognized text goes in a page's Quill document.
///
/// Saber has one Quill document per page, drawn over the whole page
/// (see `InnerCanvas`). Its top padding is 1.2 line heights, and each plain
/// paragraph is exactly one line height tall, so text line `k` sits on the
/// ruled background line `k`. That lets us put text at the height of the
/// handwriting it came from. Wrapped lines and headings make this
/// approximate.
abstract final class TextPlacement {
  /// The padding above the first line of text, in line heights.
  /// Keep in sync with `InnerCanvas`.
  static const topPadding = 1.2;

  /// The index of the text line at page height [y].
  static int lineIndexAt(double y, {required int lineHeight}) =>
      max(0, ((y - topPadding * lineHeight) / lineHeight).floor());

  /// Plans a single edit that puts [lines] at line [targetLine] of a
  /// document whose plain text is [plainText].
  ///
  /// Empty lines at [targetLine] are filled first, so text below doesn't
  /// move. If there aren't enough, the new lines are inserted and push the
  /// text below them down. If the document is shorter than [targetLine],
  /// empty lines are added before the new text.
  ///
  /// A single edit keeps undo to a single step.
  static TextEdit plan({
    required String plainText,
    required int targetLine,
    required List<String> lines,
  }) {
    assert(lines.isNotEmpty);
    assert(plainText.endsWith('\n'), 'Quill documents end with a newline');

    final docLines = plainText.split('\n')..removeLast();
    final joined = lines.join('\n');

    if (targetLine >= docLines.length) {
      final padding = '\n' * (targetLine - docLines.length + 1);
      return TextEdit(
        index: plainText.length - 1,
        length: 0,
        text: '$padding$joined',
      );
    }

    var index = 0;
    for (var i = 0; i < targetLine; i++) {
      index += docLines[i].length + 1;
    }

    var emptyLines = 0;
    while (targetLine + emptyLines < docLines.length &&
        docLines[targetLine + emptyLines].isEmpty) {
      emptyLines++;
    }
    final onlyEmptyLinesBelow = targetLine + emptyLines == docLines.length;

    if (emptyLines >= lines.length) {
      // Fill the empty lines. Keep the last newline so its formatting stays.
      return TextEdit(index: index, length: lines.length - 1, text: joined);
    }
    if (onlyEmptyLinesBelow) {
      // Fill the empty lines, then continue past the end of the document.
      // The document's final newline must stay.
      return TextEdit(index: index, length: emptyLines - 1, text: joined);
    }
    // Replace the empty lines and push the text below down.
    return TextEdit(index: index, length: emptyLines, text: '$joined\n');
  }
}
