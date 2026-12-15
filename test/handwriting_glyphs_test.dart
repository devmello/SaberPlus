import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;
import 'package:perfect_freehand/perfect_freehand.dart';
import 'package:saber/components/canvas/_stroke.dart';
import 'package:saber/data/editor/page.dart';
import 'package:saber/data/math/handwriting_glyphs.dart';
import 'package:sbn/has_size.dart';

Stroke _stroke(List<Offset> points) {
  final stroke = Stroke(
    color: Colors.blue,
    pressureEnabled: false,
    options: StrokeOptions(size: 4),
    pageIndex: 0,
    page: const HasSize(EditorPage.defaultSize),
    toolId: .fountainPen,
  );
  for (final point in points) {
    stroke.addPoint(point);
  }
  stroke.options.isComplete = true;
  return stroke;
}

/// A stroke through [corners] with points about 2 apart.
Stroke _polyline(List<Offset> corners) => _stroke([
  corners.first,
  for (var i = 1; i < corners.length; i++)
    for (
      var n = max(1, ((corners[i] - corners[i - 1]).distance / 2).ceil()),
          s = 1;
      s <= n;
      s++
    )
      Offset.lerp(corners[i - 1], corners[i], s / n)!,
]);

List<Offset> _pointsOf(Stroke stroke) => [
  for (final point in stroke.points) Offset(point.dx, point.dy),
];

Rect _bounds(Iterable<Stroke> strokes) {
  final points = strokes.expand(_pointsOf).toList();
  return Rect.fromLTRB(
    points.map((p) => p.dx).reduce(min),
    points.map((p) => p.dy).reduce(min),
    points.map((p) => p.dx).reduce(max),
    points.map((p) => p.dy).reduce(max),
  );
}

/// Matches an [Offset] within rounding error of [expected].
Matcher _near(Offset expected) => isA<Offset>()
    .having((o) => o.dx, 'dx', closeTo(expected.dx, 1e-6))
    .having((o) => o.dy, 'dy', closeTo(expected.dy, 1e-6));

final _style = _stroke(const [Offset.zero]);

/// The points [glyphs] writes for [text] at the origin, 40 tall.
List<List<Offset>> _written(HandwritingGlyphs glyphs, String text) => [
  for (final stroke in glyphs.write(
    text,
    origin: .zero,
    height: 40,
    style: _style,
  ))
    _pointsOf(stroke),
];

/// `12=` with digits from y = 100 to the baseline at y = 140.
final _one = _polyline(const [Offset(10, 100), Offset(12, 140)]);
final _two = _polyline(const [
  Offset(30, 108),
  Offset(42, 100),
  Offset(56, 108),
  Offset(32, 140),
  Offset(60, 140),
]);
final _equals = [
  _polyline(const [Offset(75, 112), Offset(95, 112)]),
  _polyline(const [Offset(75, 128), Offset(95, 128)]),
];
final _line12 = [_one, _two, ..._equals];

void main() {
  group('built-in glyphs', () {
    final glyphs = HandwritingGlyphs.builtIn();

    test('exist for every character', () {
      for (final char in HandwritingGlyphs.characters.split('')) {
        final strokes = glyphs.write(
          char,
          origin: .zero,
          height: 100,
          style: _style,
        );
        expect(strokes, isNotEmpty, reason: char);
        for (final stroke in strokes) {
          final points = _pointsOf(stroke);
          expect(points.length, greaterThanOrEqualTo(2), reason: char);
          for (var i = 1; i < points.length; i++) {
            // Sampled finely enough to draw smoothly.
            expect(
              (points[i] - points[i - 1]).distance,
              lessThan(7),
              reason: char,
            );
          }
        }
      }
    });

    test('look handwritten', () {
      expect(_written(glyphs, '4'), hasLength(2));
      expect(_written(glyphs, '0'), hasLength(1));
      expect(glyphs.widthOf('0', 1), inInclusiveRange(0.45, 0.7));
      expect(glyphs.widthOf('1', 1), lessThan(glyphs.widthOf('0', 1) / 2));
      final dot = _bounds(
        glyphs.write('.', origin: .zero, height: 40, style: _style),
      );
      expect(dot.longestSide, lessThan(4));
      expect(dot.bottom, closeTo(0, 1));
    });
  });

  group('write', () {
    final glyphs = HandwritingGlyphs.builtIn();

    test('writes solutions, with spaces between words', () {
      final strokes = glyphs.write(
        'x = -2, 2',
        origin: .zero,
        height: 40,
        style: _style,
      );
      // x (2), = (2), - (1), 2 (1), comma (1), 2 (1)
      expect(strokes, hasLength(8));
      expect(
        glyphs.widthOf('x = 2', 40),
        greaterThan(glyphs.widthOf('x=2', 40) + 15),
      );
      // Letters are shorter than digits; y goes below the baseline.
      final x = _bounds(
        glyphs.write('x', origin: .zero, height: 40, style: _style),
      );
      expect(x.height, inInclusiveRange(15, 25));
      final y = _bounds(
        glyphs.write('y', origin: .zero, height: 40, style: _style),
      );
      expect(y.bottom, greaterThan(10));
    });

    test('goes left to right from the origin', () {
      final strokes = glyphs.write(
        '10',
        origin: const Offset(100, 300),
        height: 40,
        style: _style,
      );
      expect(strokes, hasLength(2));
      final bounds = _bounds(strokes);
      expect(bounds.left, closeTo(100, 1e-9));
      expect(bounds.bottom, closeTo(300, 1));
      expect(bounds.top, closeTo(260, 1));
      expect(_bounds([strokes[0]]).right, lessThan(_bounds([strokes[1]]).left));
      expect(glyphs.widthOf('10', 40), closeTo(bounds.width, 1e-9));
    });

    test('writes nothing for an empty text', () {
      expect(_written(glyphs, ''), isEmpty);
      expect(glyphs.widthOf('', 40), 0);
    });

    test('copies the style', () {
      final style = Stroke(
        color: Colors.red,
        pressureEnabled: true,
        options: StrokeOptions(size: 7),
        pageIndex: 3,
        page: const HasSize(Size(300, 400)),
        toolId: .ballpointPen,
      );
      final strokes = glyphs.write(
        '4',
        origin: .zero,
        height: 40,
        style: style,
      );
      for (final stroke in strokes) {
        expect(stroke.color, Colors.red);
        expect(stroke.pressureEnabled, isTrue);
        expect(stroke.options.size, 7);
        expect(stroke.options.isComplete, isTrue);
        expect(stroke.pageIndex, 3);
        expect(stroke.page, same(style.page));
        expect(stroke.toolId, style.toolId);
        expect(stroke.options, isNot(same(style.options)));
        expect(stroke.options.start, isNot(same(style.options.start)));
        expect(stroke.options.end, isNot(same(style.options.end)));
      }
      expect(style.options.isComplete, isFalse);
    });

    test("writes with the ink's typical pressure", () {
      final style = Stroke(
        color: Colors.black,
        pressureEnabled: true,
        options: StrokeOptions(),
        pageIndex: 0,
        page: const HasSize(Size(300, 400)),
        toolId: .fountainPen,
      );
      for (final pressure in [0.2, 0.3, 0.9]) {
        style.addPoint(.zero, pressure);
      }
      final strokes = glyphs.write(
        '7',
        origin: .zero,
        height: 40,
        style: style,
      );
      for (final stroke in strokes) {
        // ignore: invalid_use_of_protected_member, invalid_use_of_visible_for_testing_member
        expect(stroke.points.map((p) => p.pressure).toSet(), {0.3});
        expect(stroke.options.simulatePressure, isFalse);
      }
    });

    test('throws on unsupported characters', () {
      for (final text in ['1+1', 'X', 'x_1', '½']) {
        expect(
          () => glyphs.write(text, origin: .zero, height: 40, style: _style),
          throwsArgumentError,
          reason: text,
        );
        expect(() => glyphs.widthOf(text, 40), throwsArgumentError);
      }
    });
  });

  group('learn', () {
    test('stores digits and write uses them', () async {
      final glyphs = HandwritingGlyphs.builtIn();
      expect(await glyphs.learn(_line12, '12 ='), 3); // 1, 2 and =

      // The learned 2, scaled from 40 to 80 tall.
      final strokes = glyphs.write(
        '2',
        origin: const Offset(200, 500),
        height: 80,
        style: _style,
      );
      final expected = [
        for (final point in _pointsOf(_two))
          Offset(200 + (point.dx - 30) * 2, 500 + (point.dy - 140) * 2),
      ];
      final actual = _pointsOf(strokes.single);
      expect(actual, hasLength(expected.length));
      for (var i = 0; i < expected.length; i++) {
        expect(actual[i].dx, closeTo(expected[i].dx, 0.05));
        expect(actual[i].dy, closeTo(expected[i].dy, 0.05));
      }

      final one = _pointsOf(
        glyphs.write('1', origin: .zero, height: 40, style: _style).single,
      );
      expect(one.first, _near(const Offset(0, -40)));
      expect(one.last, _near(const Offset(2, 0)));
      expect(glyphs.widthOf('1', 40), closeTo(2, 1e-9));
    });

    test('maps \\times and keeps strokes of a symbol together', () async {
      final glyphs = HandwritingGlyphs.builtIn();
      final strokes = [
        _polyline(const [Offset(0, 102), Offset(16, 100), Offset(4, 140)]),
        _polyline(const [Offset(26, 110), Offset(44, 130)]),
        _polyline(const [Offset(44, 110), Offset(26, 130)]),
        _polyline(const [Offset(62, 100), Offset(52, 128), Offset(76, 128)]),
        _polyline(const [Offset(70, 104), Offset(70, 140)]),
        _polyline(const [Offset(86, 112), Offset(100, 112)]),
        _polyline(const [Offset(86, 126), Offset(100, 126)]),
      ];
      expect(await glyphs.learn(strokes, r'7 \times 4 ='), 3);
      // Both strokes of the learned 4, relative to its left edge at x = 52.
      final four = _written(glyphs, '4');
      expect(four, hasLength(2));
      expect(four[0].first, _near(const Offset(10, -40)));
      expect(four[1].first, _near(const Offset(18, -36)));
    });

    test('keeps - and . relative to the baseline', () async {
      final glyphs = HandwritingGlyphs.builtIn();
      final strokes = [
        _polyline(const [Offset(0, 120), Offset(14, 120)]),
        _polyline(const [
          Offset(22, 102),
          Offset(36, 100),
          Offset(28, 120),
          Offset(40, 128),
          Offset(22, 140),
        ]),
        _polyline(const [Offset(46, 139), Offset(47, 140)]),
        _polyline(const [
          Offset(70, 100),
          Offset(56, 100),
          Offset(55, 118),
          Offset(72, 128),
          Offset(54, 140),
        ]),
      ];
      expect(await glyphs.learn(strokes, '-3.5'), 4);

      final minus = _written(glyphs, '-').single;
      for (final point in minus) {
        expect(point.dy, closeTo(-20, 0.05));
      }
      expect(minus.first.dx, closeTo(0, 0.05));
      expect(minus.last.dx, closeTo(14, 0.05));

      final dot = _written(glyphs, '.').single;
      expect(dot.first, _near(const Offset(0, -1)));
      expect(dot.last, _near(const Offset(1, 0)));
    });

    test('learns nothing if strokes and characters differ', () async {
      final glyphs = HandwritingGlyphs.builtIn();
      final builtIn = _written(glyphs, '12');
      expect(await glyphs.learn(_line12, '123='), 0);
      expect(await glyphs.learn(_line12, '12'), 0);
      expect(await glyphs.learn(const [], '12='), 0);
      // 1 and 2 overlap, so they can't be told apart.
      final overlapping = [
        _polyline(const [Offset(30, 100), Offset(40, 140)]),
        _two,
        ..._equals,
      ];
      expect(await glyphs.learn(overlapping, '12='), 0);
      expect(_written(glyphs, '12'), builtIn);
    });

    test('learns nothing from structured LaTeX', () async {
      final glyphs = HandwritingGlyphs.builtIn();
      for (final latex in [
        '1^2=',
        '1_2=',
        '{1}2=',
        r'\frac{1}{2}=',
        r'\sqrt{12}',
        r'1\cdots2',
        r'12\neq',
      ]) {
        expect(await glyphs.learn(_line12, latex), 0, reason: latex);
      }
    });

    /// `112=`, its 2 70 tall and 30 below the baseline at y = 140.
    final line112 = [
      _one,
      _polyline(const [Offset(20, 100), Offset(22, 140)]),
      _polyline(const [
        Offset(30, 108),
        Offset(42, 100),
        Offset(56, 115),
        Offset(32, 170),
        Offset(60, 170),
      ]),
      ..._equals,
    ];

    test(
      'writes a learned digit at the digit height, on the baseline',
      () async {
        final glyphs = HandwritingGlyphs.builtIn();
        expect(await glyphs.learn(line112, '112='), 4);
        final two = _bounds(
          glyphs.write('2', origin: .zero, height: 40, style: _style),
        );
        expect(two.top, closeTo(-40, 0.05));
        expect(two.bottom, closeTo(0, 0.05));
        expect(two.left, closeTo(0, 0.05));
        expect(two.width, closeTo(30 * 40 / 70, 0.05));
      },
    );

    test('digitHeightOf is the median height of the digits', () {
      expect(HandwritingGlyphs.digitHeightOf(line112, '112='), 40);
      expect(HandwritingGlyphs.digitHeightOf(line112, '12='), isNull);
      expect(HandwritingGlyphs.digitHeightOf(_equals, '='), isNull);
      expect(HandwritingGlyphs.digitHeightOf(_line12, r'\frac{1}{2}='), isNull);
    });

    test('keeps the newest 5 samples and cycles through them', () async {
      final dir = Directory.systemTemp.createTempSync('glyphs');
      addTearDown(() => dir.deleteSync(recursive: true));
      final file = File(p.join(dir.path, 'glyphs.json'));
      final glyphs = await HandwritingGlyphs.load(file);
      for (var i = 0; i < 7; i++) {
        final one = _polyline([Offset(10.0 + i, 100), const Offset(10, 140)]);
        expect(await glyphs.learn([one, ..._equals], '1='), 2);
      }

      final json = jsonDecode(file.readAsStringSync());
      expect(json['glyphs']['1'], hasLength(5));

      // Newest first: the 7th sample leans 6 right, then the 6th leans 5.
      final strokes = _written(glyphs, '111111');
      expect(strokes[0].first, _near(const Offset(6, -40)));
      const advance = (6 / 40 + 0.15) * 40;
      expect(strokes[1].first.dx, closeTo(advance + 5, 1e-9));
      final sixth = strokes[5].first.dx - strokes[5].last.dx;
      expect(sixth, closeTo(6, 1e-9));
    });
  });

  group('saved samples', () {
    late Directory dir;
    late File file;
    setUp(() {
      dir = Directory.systemTemp.createTempSync('glyphs');
      file = File(p.join(dir.path, 'math', 'glyphs.json'));
    });
    tearDown(() => dir.deleteSync(recursive: true));

    test('round trip through the file', () async {
      final glyphs = await HandwritingGlyphs.load(file);
      expect(_written(glyphs, '1'), _written(HandwritingGlyphs.builtIn(), '1'));
      expect(await glyphs.learn(_line12, '12='), 3);
      expect(await glyphs.learn(_line12, '12='), 3);
      expect(File('${file.path}.tmp').existsSync(), isFalse);

      final json = jsonDecode(file.readAsStringSync());
      expect(json['version'], 1);
      expect((json['glyphs'] as Map).keys, unorderedEquals(['1', '2', '=']));

      final loaded = await HandwritingGlyphs.load(file);
      expect(_written(loaded, '21120'), _written(glyphs, '21120'));
    });

    test('a corrupt file loads as empty', () async {
      final builtIn = _written(HandwritingGlyphs.builtIn(), '12');
      file.parent.createSync(recursive: true);
      for (final contents in [
        '{not json',
        '[]',
        '{"version":2,"glyphs":{"1":[[[[0,0],[0,1]]]]}}',
        '{"version":1,"glyphs":{"1":[[[["x",0]]]]}}',
        '{"version":1,"glyphs":{"1":[[]]}}',
        '{"version":1,"glyphs":{"+":[[[[0,0],[0,1]]]]}}',
      ]) {
        file.writeAsStringSync(contents);
        final glyphs = await HandwritingGlyphs.load(file);
        expect(_written(glyphs, '12'), builtIn, reason: contents);
      }

      file.writeAsStringSync('{"version":1,"glyphs":{"1":[[[[0,0],[0,1]]]]}}');
      final valid = await HandwritingGlyphs.load(file);
      expect(_written(valid, '1'), [
        [_near(const Offset(0, -40)), _near(Offset.zero)],
      ]);
    });
  });
}
