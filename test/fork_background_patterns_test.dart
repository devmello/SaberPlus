import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:saber/components/canvas/_canvas_background_painter.dart';
import 'package:saber/i18n/strings.g.dart';
import 'package:sbn/canvas_background_pattern.dart';

void main() {
  const size = Size(1000, 1400);
  const h = 40;

  List<PatternElement> elementsOf(CanvasBackgroundPattern pattern) =>
      CanvasBackgroundPainter.getPatternElements(
        pattern: pattern,
        size: size,
        lineHeight: h,
      ).toList();

  test('older versions of Saber show a blank page for new patterns', () {
    for (final pattern in [
      CanvasBackgroundPattern.graph,
      CanvasBackgroundPattern.coordinate,
      CanvasBackgroundPattern.polar,
      CanvasBackgroundPattern.isometric,
      CanvasBackgroundPattern.handwriting,
      CanvasBackgroundPattern.checklist,
      CanvasBackgroundPattern.planner,
    ]) {
      expect(CanvasBackgroundPattern.fromName(pattern.name), pattern);
      // What an older version's enum does with a name it doesn't know:
      expect(
        CanvasBackgroundPattern.values
            .take(CanvasBackgroundPattern.cornell.index + 1)
            .where((p) => p.name == pattern.name),
        isEmpty,
      );
    }
    expect(
      CanvasBackgroundPattern.fromName('unknown'),
      CanvasBackgroundPattern.none,
    );
  });

  test('graph paper has a bold line every 5 squares', () {
    final elements = elementsOf(.graph);
    final horizontal = elements.where((e) => e.start.dy == e.end.dy).toList();
    expect(horizontal.first.start.dy, h * 2);
    for (var i = 0; i < horizontal.length; i++) {
      expect(horizontal[i].bold, i % 5 == 0, reason: 'row $i');
    }
  });

  test('the coordinate plane has axes on grid lines', () {
    final axes = elementsOf(.coordinate).where(
      (e) => e.bold && (e.start.dx == e.end.dx || e.start.dy == e.end.dy),
    );
    expect(axes, hasLength(2));
    for (final axis in axes) {
      expect(axis.start.dx % h, 0);
      expect((axis.start.dy - h * 2) % h, anyOf(0, closeTo(0, 1e-9)));
    }
  });

  test('polar has rings and rays from the middle', () {
    final elements = elementsOf(.polar);
    final rings = elements.where((e) => e.radius != null).toList();
    expect(rings.first.radius, h);
    expect(rings[4].bold, isTrue);
    final rays = elements.where((e) => e.radius == null).toList();
    expect(rays, hasLength(24));
    for (final ray in rays) {
      expect(ray.start, rings.first.start);
      expect(ray.end.dx, inInclusiveRange(0, size.width));
      expect(ray.end.dy, inInclusiveRange(h * 2, size.height));
    }
  });

  test('isometric dots form triangles', () {
    final dots = elementsOf(.isometric);
    expect(dots.every((d) => !d.isLine), isTrue);
    final rows = dots.map((d) => d.start.dy).toSet().toList()..sort();
    expect(rows[1] - rows[0], closeTo(h * 0.8660254, 1e-6));
    final firstOfRow = {for (final d in dots.reversed) d.start.dy: d.start.dx};
    expect(firstOfRow[rows[0]], 0);
    expect(firstOfRow[rows[1]], h / 2);
  });

  test('handwriting practice has a dashed middle line', () {
    final elements = elementsOf(.handwriting);
    expect(elements.take(3).map((e) => e.dashed), [false, true, false]);
    expect(elements.take(3).map((e) => e.start.dy), [h * 2, h * 3, h * 4]);
    expect(elements[2].secondaryColor, isTrue, reason: 'the baseline');
    expect(elements[3].start.dy, h * 5, reason: 'a gap for descenders');
  });

  test('a checklist has a box on each line', () {
    final elements = elementsOf(.checklist);
    final lines = elements.where((e) => !e.secondaryColor).length;
    final boxes = elements.where((e) => e.secondaryColor).length ~/ 4;
    expect(boxes, lines - 1);
  });

  test('the planner has a labelled box for each day and notes', () {
    final labels = [for (final e in elementsOf(.planner)) ?e.label];
    expect(labels, [
      'Monday',
      'Tuesday',
      'Wednesday',
      'Thursday',
      'Friday',
      'Saturday',
      'Sunday',
      t.editor.menu.plannerNotes,
    ]);
  });

  test('every pattern paints', () {
    for (final pattern in CanvasBackgroundPattern.values) {
      final recorder = PictureRecorder();
      CanvasBackgroundPainter(
        invert: false,
        backgroundColor: const Color(0xFFFBF5E6),
        backgroundPattern: pattern,
        lineHeight: h,
        lineThickness: 3,
      ).paint(Canvas(recorder), size);
      recorder.endRecording().dispose();
    }
  });
}
