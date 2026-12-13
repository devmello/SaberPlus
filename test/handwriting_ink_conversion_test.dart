import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:perfect_freehand/perfect_freehand.dart';
import 'package:saber/components/canvas/_circle_stroke.dart';
import 'package:saber/components/canvas/_stroke.dart';
import 'package:saber/data/handwriting/ink_conversion.dart';
import 'package:sbn/has_size.dart';
import 'package:sbn/tool_id.dart';

const _page = HasSize(Size(1000, 1400));

/// A stroke through [points], with 5 points between each pair.
Stroke _stroke(List<Offset> points, {ToolId toolId = .fountainPen}) {
  final stroke = Stroke(
    color: Stroke.defaultColor,
    pressureEnabled: false,
    options: StrokeOptions(size: 3),
    pageIndex: 0,
    page: _page,
    toolId: toolId,
  );
  for (var i = 0; i < points.length; i++) {
    if (i == 0) {
      stroke.addPoint(points[i]);
      continue;
    }
    for (var j = 1; j <= 5; j++) {
      stroke.addPoint(Offset.lerp(points[i - 1], points[i], j / 5)!);
    }
  }
  return stroke;
}

/// A letter-sized zigzag that is 20 wide and 30 tall,
/// with its top-left at [x], [top].
Stroke _letter(double x, double top) => _stroke([
  Offset(x, top),
  Offset(x + 10, top + 30),
  Offset(x + 20, top),
]);

/// A small dot, like the dot on an "i" or a full stop.
Stroke _dot(double x, double y) =>
    _stroke([Offset(x, y), Offset(x + 2, y + 2)]);

List<Stroke> _word(double x, double top, int letters) => [
  for (var i = 0; i < letters; i++) _letter(x + i * 25, top),
];

void main() {
  group('InkConversion', () {
    test('returns nothing for no strokes', () {
      final result = InkConversion.convert([]);
      expect(result.isEmpty, isTrue);
      expect(result.skipped, isEmpty);
    });

    test('keeps one line of writing as one line', () {
      final strokes = _word(100, 100, 4);
      final result = InkConversion.convert(strokes);
      expect(result.lines, hasLength(1));
      expect(result.lines.single.strokes, strokes);
      expect(result.skipped, isEmpty);
    });

    test('orders separate letters left to right', () {
      final word = _word(100, 100, 4);
      final shuffled = [word[2], word[0], word[3], word[1]];
      final result = InkConversion.convert(shuffled);
      expect(result.lines.single.strokes, word);
    });

    test('orders separate letters right to left for RTL scripts', () {
      final word = _word(100, 100, 4);
      final result = InkConversion.convert(word, rightToLeft: true);
      expect(result.lines.single.strokes, word.reversed.toList());
    });

    test('keeps the stored order of overlapping strokes', () {
      // A "t": the stem is drawn first, then the cross,
      // which starts to the left of the stem.
      final stem = _stroke([const Offset(110, 100), const Offset(110, 130)]);
      final cross = _stroke([const Offset(100, 110), const Offset(120, 110)]);
      final after = _letter(130, 100);
      final result = InkConversion.convert([after, stem, cross]);
      expect(result.lines.single.strokes, [stem, cross, after]);
    });

    test('splits lines and orders them top to bottom', () {
      final line1 = _word(100, 100, 3);
      final line2 = _word(100, 150, 3);
      final line3 = _word(100, 200, 2);
      final result = InkConversion.convert([...line3, ...line1, ...line2]);
      expect(result.lines, hasLength(3));
      expect(result.lines[0].strokes, line1);
      expect(result.lines[1].strokes, line2);
      expect(result.lines[2].strokes, line3);
    });

    test('keeps words with ascenders and descenders on one line', () {
      final short = _letter(100, 100);
      final tall = _stroke([const Offset(130, 85), const Offset(130, 130)]);
      final descender = _stroke([const Offset(150, 100), const Offset(150, 145)]);
      final result = InkConversion.convert([short, tall, descender]);
      expect(result.lines, hasLength(1));
    });

    test('attaches the dot of an "i" to its line', () {
      final stem = _stroke([const Offset(110, 105), const Offset(110, 130)]);
      final dot = _dot(109, 95);
      final result = InkConversion.convert([
        ..._word(130, 100, 2),
        stem,
        dot,
      ]);
      expect(result.lines, hasLength(1));
      expect(result.lines.single.strokes, containsAllInOrder([stem, dot]));
    });

    test('attaches a dot between two lines to the line below it', () {
      final line1 = _word(100, 100, 3);
      final line2 = _word(100, 150, 3);
      // Just above line 2, and a bit further below line 1.
      final dot = _dot(160, 144);
      final result = InkConversion.convert([...line1, ...line2, dot]);
      expect(result.lines, hasLength(2));
      expect(result.lines[0].strokes, isNot(contains(dot)));
      expect(result.lines[1].strokes, contains(dot));
    });

    test('attaches a full stop to the end of its line', () {
      final word = _word(100, 100, 3);
      final fullStop = _dot(180, 128);
      final result = InkConversion.convert([...word, fullStop]);
      expect(result.lines, hasLength(1));
      expect(result.lines.single.strokes.last, fullStop);
    });

    test('treats a selection of only small marks as one line', () {
      final result = InkConversion.convert([_dot(100, 100), _dot(110, 100)]);
      expect(result.lines, hasLength(1));
      expect(result.lines.single.strokes, hasLength(2));
    });

    test('skips highlighter strokes and shapes', () {
      final word = _word(100, 100, 3);
      final highlight = _stroke([
        const Offset(90, 115),
        const Offset(200, 115),
      ], toolId: .highlighter);
      final circle = CircleStroke(
        color: Stroke.defaultColor,
        pressureEnabled: false,
        options: StrokeOptions(size: 3),
        pageIndex: 0,
        page: _page,
        toolId: .shapePen,
        center: const Offset(300, 300),
        radius: 50,
      );
      final result = InkConversion.convert([...word, highlight, circle]);
      expect(result.strokes, word);
      expect(result.skipped, unorderedEquals([highlight, circle]));
    });

    test('skips long straight lines but keeps short dashes', () {
      final word = _word(100, 100, 3);
      final underline = _stroke([
        const Offset(90, 140),
        const Offset(400, 140),
      ]);
      final dash = _stroke([const Offset(180, 115), const Offset(195, 115)]);
      final result = InkConversion.convert([...word, underline, dash]);
      expect(result.skipped, [underline]);
      expect(result.strokes, containsAll([...word, dash]));
    });

    test('skips wobbly hand-drawn lines', () {
      final word = _word(100, 100, 3);
      final underline = _stroke([
        for (var x = 90.0; x <= 400; x += 20)
          Offset(x, x % 40 == 10 ? 140 : 143),
      ]);
      final result = InkConversion.convert([...word, underline]);
      expect(result.skipped, [underline]);
    });

    test('keeps a long word written in one stroke', () {
      // Cursive: one long up-and-down stroke.
      final cursive = _stroke([
        for (var i = 0; i <= 30; i++)
          Offset(100 + i * 10.0, i.isEven ? 100 : 130),
      ]);
      final result = InkConversion.convert([cursive]);
      expect(result.skipped, isEmpty);
      expect(result.strokes, [cursive]);
    });

    test('makes up increasing timestamps', () {
      final word = _word(100, 100, 3);
      final ink = InkConversion.convert(word).lines.single.ink;
      expect(ink.strokes, hasLength(3));

      var previous = -1;
      for (final (i, stroke) in ink.strokes.indexed) {
        final first = stroke.points.first.t;
        if (i > 0) {
          expect(
            first - previous,
            greaterThanOrEqualTo(InkConversion.msBetweenStrokes),
            reason: 'There should be a pause between strokes',
          );
        }
        for (final point in stroke.points) {
          expect(point.t, greaterThan(previous));
          previous = point.t;
        }
      }
    });

    test('makes points relative to the line', () {
      final word = _word(100, 100, 3);
      final line = InkConversion.convert(word).lines.single;
      final points = [for (final s in line.ink.strokes) ...s.points];

      expect(line.bounds, const Rect.fromLTRB(100, 100, 170, 130));
      expect(points.map((p) => p.x).reduce((a, b) => a < b ? a : b), 0);
      expect(points.map((p) => p.y).reduce((a, b) => a < b ? a : b), 0);
      expect(line.ink.writingArea.width, 70);
      expect(line.ink.writingArea.height, greaterThanOrEqualTo(30));
    });
  });
}
