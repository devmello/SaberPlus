import 'dart:math';
import 'dart:ui';

import 'package:intl/intl.dart';
import 'package:saber/components/canvas/_canvas_background_painter.dart';
import 'package:saber/i18n/strings.g.dart';
import 'package:sbn/canvas_background_pattern.dart';

/// The background patterns this fork adds to Saber's: graph paper, a
/// coordinate plane, polar and isometric grids, handwriting practice,
/// a checklist and a weekly planner.
///
/// Like Saber's, they leave the top two lines free for a title.
abstract final class ForkBackgroundPatterns {
  /// The elements of [pattern] on a page of [size], or nothing if it
  /// isn't one of this fork's.
  static Iterable<PatternElement> elements({
    required CanvasBackgroundPattern pattern,
    required Size size,
    required int lineHeight,
  }) {
    final h = lineHeight.toDouble();
    return switch (pattern) {
      .graph => _grid(size, h, majorEvery: 5),
      .coordinate => _coordinate(size, h),
      .polar => _polar(size, h),
      .isometric => _isometric(size, h),
      .handwriting => _handwriting(size, h),
      .checklist => _checklist(size, h),
      .planner => _planner(size, h),
      _ => const [],
    };
  }

  /// Squares [h] wide below the title, with every [majorEvery]th line
  /// bold, counting from the top left.
  static Iterable<PatternElement> _grid(
    Size size,
    double h, {
    int? majorEvery,
  }) sync* {
    var row = 0;
    for (var y = h * 2; y < size.height; y += h, row++) {
      yield PatternElement(
        Offset(0, y),
        Offset(size.width, y),
        bold: majorEvery != null && row % majorEvery == 0,
      );
    }
    var column = 0;
    for (var x = 0.0; x < size.width; x += h, column++) {
      yield PatternElement(
        Offset(x, h * 2),
        Offset(x, size.height),
        bold: majorEvery != null && column % majorEvery == 0,
      );
    }
  }

  /// The grid lines nearest the middle of the page below the title.
  static Offset _origin(Size size, double h) {
    final rows = ((size.height - h * 2) / h / 2).round();
    return Offset((size.width / 2 / h).round() * h, h * 2 + rows * h);
  }

  static Iterable<PatternElement> _coordinate(Size size, double h) sync* {
    yield* _grid(size, h);
    final origin = _origin(size, h);
    final arrow = h * 0.4;
    // x axis, with an arrow at its right end
    yield PatternElement(
      Offset(0, origin.dy),
      Offset(size.width, origin.dy),
      bold: true,
      secondaryColor: true,
    );
    yield PatternElement(
      Offset(size.width - arrow * 1.5, origin.dy - arrow),
      Offset(size.width, origin.dy),
      bold: true,
      secondaryColor: true,
    );
    yield PatternElement(
      Offset(size.width - arrow * 1.5, origin.dy + arrow),
      Offset(size.width, origin.dy),
      bold: true,
      secondaryColor: true,
    );
    // y axis, with an arrow at its top
    yield PatternElement(
      Offset(origin.dx, h * 2),
      Offset(origin.dx, size.height),
      bold: true,
      secondaryColor: true,
    );
    yield PatternElement(
      Offset(origin.dx - arrow, h * 2 + arrow * 1.5),
      Offset(origin.dx, h * 2),
      bold: true,
      secondaryColor: true,
    );
    yield PatternElement(
      Offset(origin.dx + arrow, h * 2 + arrow * 1.5),
      Offset(origin.dx, h * 2),
      bold: true,
      secondaryColor: true,
    );
  }

  /// Circles [h] apart (every fifth bold) and a ray every 15°, with the
  /// axes in the secondary color.
  static Iterable<PatternElement> _polar(Size size, double h) sync* {
    final center = _origin(size, h);
    final reach = [
      Offset(0, h * 2),
      Offset(size.width, h * 2),
      Offset(0, size.height),
      Offset(size.width, size.height),
    ].map((corner) => (corner - center).distance).reduce(max);
    var ring = 1;
    for (var r = h; r <= reach; r += h, ring++) {
      yield PatternElement(center, center, radius: r, bold: ring % 5 == 0);
    }
    final page = Rect.fromLTRB(0, h * 2, size.width, size.height);
    for (var degrees = 0; degrees < 360; degrees += 15) {
      final angle = degrees * pi / 180;
      yield PatternElement(
        center,
        _toEdge(center, Offset(cos(angle), -sin(angle)), page),
        bold: degrees % 90 == 0,
        secondaryColor: degrees % 90 == 0,
      );
    }
  }

  /// Where the ray from [from] in [direction] leaves [rect].
  static Offset _toEdge(Offset from, Offset direction, Rect rect) {
    var t = double.infinity;
    if (direction.dx > 1e-9) t = min(t, (rect.right - from.dx) / direction.dx);
    if (direction.dx < -1e-9) t = min(t, (rect.left - from.dx) / direction.dx);
    if (direction.dy > 1e-9) t = min(t, (rect.bottom - from.dy) / direction.dy);
    if (direction.dy < -1e-9) t = min(t, (rect.top - from.dy) / direction.dy);
    final end = from + direction * t;
    return Offset(
      end.dx.clamp(rect.left, rect.right),
      end.dy.clamp(rect.top, rect.bottom),
    );
  }

  /// Dots [h] apart on a grid of equilateral triangles.
  static Iterable<PatternElement> _isometric(Size size, double h) sync* {
    final rowHeight = h * sqrt(3) / 2;
    var row = 0;
    for (var y = h * 2; y <= size.height; y += rowHeight, row++) {
      for (var x = row.isOdd ? h / 2 : 0.0; x <= size.width; x += h) {
        yield PatternElement(Offset(x, y), Offset(x, y), isLine: false);
      }
    }
  }

  /// For each line of writing: a top line, a dashed middle line and a
  /// baseline in the secondary color, then a gap [h] tall for
  /// descenders.
  static Iterable<PatternElement> _handwriting(Size size, double h) sync* {
    for (var top = h * 2; top + h * 2 < size.height; top += h * 3) {
      yield PatternElement(Offset(h, top), Offset(size.width - h, top));
      yield PatternElement(
        Offset(h, top + h),
        Offset(size.width - h, top + h),
        dashed: true,
      );
      yield PatternElement(
        Offset(h, top + h * 2),
        Offset(size.width - h, top + h * 2),
        secondaryColor: true,
      );
    }
  }

  /// Lines [h] apart, each with a box at its start to tick.
  static Iterable<PatternElement> _checklist(Size size, double h) sync* {
    final box = h * 0.55;
    for (var y = h * 2; y < size.height; y += h) {
      yield PatternElement(Offset(0, y), Offset(size.width, y));
      if (y + h >= size.height) break;
      // The box sits on the line below, where the item is written.
      final bottom = y + h - h * 0.2;
      yield* _rectangle(
        Rect.fromLTWH(h * 0.6, bottom - box, box, box),
        secondaryColor: true,
      );
    }
  }

  /// A title line, then boxes for Monday to Sunday and notes in two
  /// columns, each labelled and lined.
  static Iterable<PatternElement> _planner(Size size, double h) sync* {
    yield PatternElement(Offset(h, h * 2), Offset(size.width - h, h * 2));
    final area = Rect.fromLTRB(h, h * 3, size.width - h, size.height - h);
    if (area.width <= 0 || area.height <= h * 4) return;
    final labels = [..._weekdays(), t.editor.menu.plannerNotes];
    final boxHeight = area.height / 4;
    for (var i = 0; i < labels.length; i++) {
      final column = i % 2, row = i ~/ 2;
      final box = Rect.fromLTWH(
        area.left + column * area.width / 2,
        area.top + row * boxHeight,
        area.width / 2,
        boxHeight,
      );
      yield* _rectangle(box, bold: true);
      yield PatternElement(
        box.topLeft + Offset(h * 0.3, h * 0.2),
        box.topLeft,
        label: labels[i],
      );
      for (var y = box.top + h * 1.5; y < box.bottom - h * 0.3; y += h) {
        yield PatternElement(
          Offset(box.left + h * 0.3, y),
          Offset(box.right - h * 0.3, y),
        );
      }
    }
  }

  /// The names of the days, Monday first, in the app's language.
  static List<String> _weekdays() {
    final monday = DateTime(2024, 1, 1); // a Monday
    List<String> names(DateFormat format) => [
      for (var i = 0; i < 7; i++) format.format(monday.add(Duration(days: i))),
    ];
    try {
      return names(DateFormat.EEEE(LocaleSettings.currentLocale.languageTag));
    } catch (_) {
      // The app's date names aren't loaded, e.g. in tests.
      return const [
        'Monday',
        'Tuesday',
        'Wednesday',
        'Thursday',
        'Friday',
        'Saturday',
        'Sunday',
      ];
    }
  }

  static Iterable<PatternElement> _rectangle(
    Rect rect, {
    bool bold = false,
    bool secondaryColor = false,
  }) => [
    PatternElement(
      rect.topLeft,
      rect.topRight,
      bold: bold,
      secondaryColor: secondaryColor,
    ),
    PatternElement(
      rect.topRight,
      rect.bottomRight,
      bold: bold,
      secondaryColor: secondaryColor,
    ),
    PatternElement(
      rect.bottomRight,
      rect.bottomLeft,
      bold: bold,
      secondaryColor: secondaryColor,
    ),
    PatternElement(
      rect.bottomLeft,
      rect.topLeft,
      bold: bold,
      secondaryColor: secondaryColor,
    ),
  ];
}
