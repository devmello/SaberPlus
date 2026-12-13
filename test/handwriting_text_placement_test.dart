import 'package:flutter_quill/flutter_quill.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:saber/data/handwriting/text_placement.dart';

/// Applies the planned edit to [plainText] and returns the result.
String _place(String plainText, int targetLine, List<String> lines) {
  final edit = TextPlacement.plan(
    plainText: plainText,
    targetLine: targetLine,
    lines: lines,
  );
  return plainText.replaceRange(
    edit.index,
    edit.index + edit.length,
    edit.text,
  );
}

void main() {
  group('TextPlacement.lineIndexAt', () {
    const lineHeight = 40;

    test('maps handwriting on a ruled line to that text line', () {
      // Ruled lines are at 2, 3, 4... line heights.
      // Handwriting sits just above them.
      expect(TextPlacement.lineIndexAt(1.5 * 40, lineHeight: lineHeight), 0);
      expect(TextPlacement.lineIndexAt(2.5 * 40, lineHeight: lineHeight), 1);
      expect(TextPlacement.lineIndexAt(10.5 * 40, lineHeight: lineHeight), 9);
    });

    test('never returns a negative index', () {
      expect(TextPlacement.lineIndexAt(0, lineHeight: lineHeight), 0);
      expect(TextPlacement.lineIndexAt(-100, lineHeight: lineHeight), 0);
    });
  });

  group('TextPlacement.plan', () {
    test('fills an empty document', () {
      expect(_place('\n', 0, ['Hello']), 'Hello\n');
      expect(_place('\n', 0, ['Hello', 'world']), 'Hello\nworld\n');
    });

    test('pads with empty lines down to the handwriting', () {
      expect(_place('\n', 3, ['Hello']), '\n\n\nHello\n');
      expect(_place('abc\n', 2, ['Hello']), 'abc\n\nHello\n');
    });

    test('fills empty lines without moving the text below', () {
      expect(_place('abc\n\n\ndef\n', 1, ['x', 'y']), 'abc\nx\ny\ndef\n');
      expect(_place('abc\n\n\n\ndef\n', 1, ['x']), 'abc\nx\n\n\ndef\n');
    });

    test('fills trailing empty lines and continues past them', () {
      expect(_place('abc\n\n\n', 1, ['x', 'y', 'z']), 'abc\nx\ny\nz\n');
    });

    test('pushes text down when there is no room', () {
      expect(_place('abc\n', 0, ['Hello']), 'Hello\nabc\n');
      expect(_place('abc\n\ndef\n', 1, ['x', 'y']), 'abc\nx\ny\ndef\n');
      expect(_place('abc\ndef\n', 1, ['x']), 'abc\nx\ndef\n');
    });

    test('gives the same result on a real Quill document', () {
      final cases = <(String, int, List<String>)>[
        ('\n', 0, ['Hello']),
        ('\n', 3, ['Hello', 'world']),
        ('abc\n\n\ndef\n', 1, ['x', 'y']),
        ('abc\n\n\n', 1, ['x', 'y', 'z']),
        ('abc\n\ndef\n', 1, ['x', 'y']),
        ('abc\ndef\n', 1, ['x']),
      ];
      for (final (plainText, targetLine, lines) in cases) {
        final document = Document()..insert(0, plainText.substring(0, plainText.length - 1));
        expect(document.toPlainText(), plainText);

        final edit = TextPlacement.plan(
          plainText: document.toPlainText(),
          targetLine: targetLine,
          lines: lines,
        );
        document.replace(edit.index, edit.length, edit.text);
        expect(
          document.toPlainText(),
          _place(plainText, targetLine, lines),
          reason: 'Placing $lines at line $targetLine of ${plainText.split('\n')}',
        );
      }
    });
  });
}
