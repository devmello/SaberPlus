import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:fixnum/fixnum.dart';
import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:saber/data/math/latex_calculator.dart';

/// A function to graph, such as `y = 2x + 1`: an assignment whose
/// expression is plotted against one of its variables, [variable].
class GraphFunction {
  new _({
    required this.latex,
    required this.name,
    required this.expr,
    required this.variable,
  });

  /// Parses [latex] as a function to graph, or returns null if it can't
  /// be graphed.
  ///
  /// It can be graphed if it's an assignment such as `y = 2x + 1` or
  /// `y = ax^{2}` whose expression uses exactly one variable that the
  /// note's [variables] don't define. That variable is plotted on the
  /// horizontal axis, and the others are [parameters].
  static GraphFunction? tryParse(
    String latex, {
    Map<String, double> variables = const {},
  }) {
    if (LatexCalculator.parseLine(latex) case AssignmentLine(
      :final name,
      :final expr,
    )) {
      final free = expr.variables.where((v) => !variables.containsKey(v));
      if (free.length == 1) {
        return GraphFunction._(
          latex: latex,
          name: name,
          expr: expr,
          variable: free.single,
        );
      }
    }
    return null;
  }

  /// Reads a function saved in a graph, or returns null if [latex] isn't
  /// an assignment.
  ///
  /// It's plotted against the one variable that [variables] don't define,
  /// as when it was added. If that's ambiguous (e.g. the note's variables
  /// aren't known yet), it's plotted against [previous] if it still uses
  /// it, or else against x, t, θ or its first variable.
  static GraphFunction? load(
    String latex, {
    Map<String, double> variables = const {},
    String? previous,
  }) {
    final line = LatexCalculator.parseLine(latex);
    if (line is! AssignmentLine) return null;
    final used = line.expr.variables;
    final free = used.where((v) => !variables.containsKey(v)).toList();
    final variable = switch (free) {
      [final only] => only,
      _ when previous != null && used.contains(previous) => previous,
      _ => _preferred.firstWhere(
        used.contains,
        orElse: () => (used.toList()..sort()).firstOrNull ?? 'x',
      ),
    };
    return GraphFunction._(
      latex: latex,
      name: line.name,
      expr: line.expr,
      variable: variable,
    );
  }

  static const _preferred = ['x', 't', r'\theta'];

  /// The LaTeX, e.g. `y=2x+1`.
  final String latex;

  /// The name it assigns, e.g. `y`.
  final String name;

  /// The expression, e.g. `2x+1`.
  final MathExpr expr;

  /// The variable on the horizontal axis, e.g. `x`.
  final String variable;

  /// The other variables [expr] uses, which take their values from the note.
  late final Set<String> parameters = expr.variables.difference({variable});

  /// This function of [variable], with the [parameters] taken from
  /// [values]. Returns null if [values] lacks one of them.
  double Function(double)? bind(Map<String, double> values) {
    if (!parameters.every(values.containsKey)) return null;
    final scope = Map.of(values);
    return (x) {
      scope[variable] = x;
      try {
        return expr.evaluate(scope);
      } on UndefinedVariable {
        return double.nan;
      }
    };
  }

  @override
  String toString() => 'GraphFunction($latex of $variable)';
}

/// The part of the plane a graph shows.
@immutable
class GraphViewport {
  const new(this.xMin, this.xMax, this.yMin, this.yMax);

  /// x from −10 to 10, and y at the same scale on a 3:2 graph.
  static const standard = GraphViewport(-10, 10, -20 / 3, 20 / 3);

  /// The default view of [functions]: x from −10 to 10, and y fitted to
  /// their values in between, leaving out the highest and lowest 2% (such
  /// as near the asymptotes of 1/x). A flat graph gets a range that is
  /// symmetric about the x-axis.
  factory fit(List<double Function(double)?> functions) {
    final xMin = standard.xMin, xMax = standard.xMax;
    const samples = 1000;
    final values = <double>[];
    for (final f in functions) {
      if (f == null) continue;
      for (var i = 0; i <= samples; i++) {
        final y = f(xMin + (xMax - xMin) * i / samples);
        if (y.isFinite) values.add(y);
      }
    }
    if (values.isEmpty) return standard;
    values.sort();
    var low = values[((values.length - 1) * 0.02).round()];
    var high = values[((values.length - 1) * 0.98).round()];
    final magnitude = math.max(low.abs(), high.abs());

    final GraphViewport fitted;
    if (high - low <= 1e-9 * math.max(1, magnitude)) {
      final half = math.max(standard.yMax, 1.5 * magnitude);
      fitted = GraphViewport(xMin, xMax, -half, half);
    } else {
      // Show the x-axis if it's near.
      final span = high - low;
      if (low > 0 && low < span) low = 0;
      if (high < 0 && -high < span) high = 0;
      final margin = (high - low) * 0.1;
      fitted = GraphViewport(xMin, xMax, low - margin, high + margin);
    }
    return fitted.isValid ? fitted : standard;
  }

  /// The smallest and largest width or height a viewport can have.
  static const minExtent = 1e-9, maxExtent = 1e12;

  final double xMin, xMax, yMin, yMax;

  double get width => xMax - xMin;
  double get height => yMax - yMin;

  /// Whether this can be drawn: finite, and not empty or too large.
  bool get isValid =>
      xMin.isFinite &&
      yMin.isFinite &&
      width >= minExtent &&
      width <= maxExtent &&
      height >= minExtent &&
      height <= maxExtent;

  /// [point], in graph coordinates, as a position in a graph of [size].
  Offset toPixel(Offset point, Size size) => Offset(
    (point.dx - xMin) / width * size.width,
    (yMax - point.dy) / height * size.height,
  );

  /// [pixel], a position in a graph of [size], in graph coordinates.
  Offset toGraph(Offset pixel, Size size) => Offset(
    xMin + pixel.dx / size.width * width,
    yMax - pixel.dy / size.height * height,
  );

  /// This viewport zoomed in [scale] times (out if [scale] is below 1), and
  /// moved so that [anchor], in graph coordinates, is at [pixel] in a graph
  /// of [size]. Null if the result would be too small or too large.
  GraphViewport? transformed({
    required Offset anchor,
    required Offset pixel,
    required double scale,
    required Size size,
  }) {
    if (!(scale > 0) || size.isEmpty) return null;
    final newWidth = width / scale, newHeight = height / scale;
    final left = anchor.dx - pixel.dx / size.width * newWidth;
    final top = anchor.dy + pixel.dy / size.height * newHeight;
    final result = GraphViewport(left, left + newWidth, top - newHeight, top);
    return result.isValid ? result : null;
  }

  /// `[xMin, xMax, yMin, yMax]`, as saved in a note.
  List<double> toJson() => [xMin, xMax, yMin, yMax];

  /// Reads [toJson]. Returns null if [json] isn't a valid viewport.
  static GraphViewport? fromJson(Object? json) {
    if (json is! List || json.length != 4) return null;
    final numbers = [
      for (final value in json)
        switch (value) {
          final num n => n.toDouble(),
          final Int64 n => n.toDouble(),
          _ => double.nan,
        },
    ];
    final viewport = GraphViewport(
      numbers[0],
      numbers[1],
      numbers[2],
      numbers[3],
    );
    return viewport.isValid ? viewport : null;
  }

  @override
  bool operator ==(Object other) =>
      other is GraphViewport &&
      other.xMin == xMin &&
      other.xMax == xMax &&
      other.yMin == yMin &&
      other.yMax == yMax;

  @override
  int get hashCode => Object.hash(xMin, xMax, yMin, yMax);

  @override
  String toString() => 'GraphViewport(x: $xMin…$xMax, y: $yMin…$yMax)';
}

/// Samples [f] across [viewport] for drawing: runs of connected points
/// (x, f(x)), [samples] steps apart.
///
/// A run ends where f isn't finite (outside its domain, or at 1/0), and
/// where it jumps rather than climbs steeply, as at the asymptotes of
/// tan x, so no line is drawn across the gap. Runs reach as close to the
/// gap as the numbers allow.
List<List<Offset>> sampleGraph(
  double Function(double) f,
  GraphViewport viewport, {
  int samples = 720,
}) {
  final runs = <List<Offset>>[];
  var run = <Offset>[];
  void endRun() {
    if (run.isNotEmpty) runs.add(run);
    run = [];
  }

  // A change this large from one sample to the next may be a jump.
  final suspicious = viewport.height / 2;
  var lastX = double.nan, lastY = double.nan;
  for (var i = 0; i <= samples; i++) {
    final x = viewport.xMin + viewport.width * i / samples;
    final y = f(x);
    if (i > 0) {
      if (lastY.isFinite && !y.isFinite) {
        final edge = _domainEdge(f, lastX, x);
        if (edge != null) run.add(edge);
        endRun();
      } else if (!lastY.isFinite && y.isFinite) {
        final edge = _domainEdge(f, x, lastX);
        if (edge != null) run.add(edge);
      } else if (lastY.isFinite && (y - lastY).abs() > suspicious) {
        final jump = _findJump(f, lastX, lastY, x, y, viewport.height);
        if (jump != null) {
          run.add(jump.$1);
          endRun();
          run.add(jump.$2);
        }
      }
    }
    if (y.isFinite) run.add(Offset(x, y));
    lastX = x;
    lastY = y;
  }
  endRun();
  return runs;
}

/// The point nearest [outside] where [f] is still finite, searching from
/// [inside], where it is. Null if that's [inside] itself.
Offset? _domainEdge(double Function(double) f, double inside, double outside) {
  var a = inside, b = outside;
  for (var i = 0; i < 40; i++) {
    final m = a + (b - a) / 2;
    if (m == a || m == b) break;
    if (f(m).isFinite) {
      a = m;
    } else {
      b = m;
    }
  }
  return a == inside ? null : Offset(a, f(a));
}

/// Whether [f] jumps between a and b, where it changes by more than half
/// the [height] of the view. Bisects towards the largest change: if [f] is
/// continuous the change shrinks, otherwise it stays.
///
/// Returns the points on either side of the jump, or null if there's none.
(Offset, Offset)? _findJump(
  double Function(double) f,
  double a,
  double fa,
  double b,
  double fb,
  double height,
) {
  for (var i = 0; i < 64; i++) {
    final m = a + (b - a) / 2;
    if (m == a || m == b) break;
    final fm = f(m);
    if (!fm.isFinite) {
      return (
        _domainEdge(f, a, m) ?? Offset(a, fa),
        _domainEdge(f, b, m) ?? Offset(b, fb),
      );
    }
    if ((fm - fa).abs() >= (fb - fm).abs()) {
      b = m;
      fb = fm;
    } else {
      a = m;
      fa = fm;
    }
    if ((fb - fa).abs() <= height * 0.01) return null;
  }
  return (Offset(a, fa), Offset(b, fb));
}

/// A point on one of a graph's curves, highlighted with a crosshair:
/// the function's [index] and the [x] value.
typedef GraphTrace = ({int index, double x});

/// Draws a graph: a light grid, the axes with tick labels, and
/// [functions] as curves, each in its own colour (see [colorOf]).
///
/// The colours suit a light page. Like ink and equations, graphs are
/// inverted in dark mode (see `InvertWidget`).
class GraphPainter extends CustomPainter {
  new({required this.functions, required this.viewport, this.trace});

  /// The curves' colours, in order.
  static const colors = [
    Color(0xFF2D70B3), // blue
    Color(0xFFC74440), // red
    Color(0xFF388C46), // green
    Color(0xFF6042A6), // purple
    Color(0xFFE07000), // orange
    Color(0xFF000000), // black
  ];

  static const axisColor = Color(0xB3000000);
  static const gridColor = Color(0x1F000000);
  static const labelColor = Color(0x99000000);

  /// The rough distance between grid lines, in logical pixels.
  static const gridSpacing = 60.0;

  /// The size of tick labels, in logical pixels.
  static const fontSize = 11.0;

  /// The functions to draw, bound to their parameters. Null entries
  /// can't be drawn but keep their colour.
  final List<double Function(double)?> functions;

  final GraphViewport viewport;

  /// The point to highlight, if any.
  final GraphTrace? trace;

  /// The colour of the function at [index].
  static Color colorOf(int index) => colors[index % colors.length];

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty || !viewport.isValid) return;
    canvas.save();
    canvas.clipRect(Offset.zero & size);
    _paintGrid(canvas, size);
    for (var i = 0; i < functions.length; i++) {
      final f = functions[i];
      if (f != null) _paintCurve(canvas, size, f, colorOf(i));
    }
    _paintTrace(canvas, size);
    canvas.restore();
  }

  void _paintGrid(Canvas canvas, Size size) {
    final xStep = niceStep(viewport.width * gridSpacing / size.width);
    final yStep = niceStep(viewport.height * gridSpacing / size.height);
    final xTicks = _ticks(viewport.xMin, viewport.xMax, xStep).toList();
    final yTicks = _ticks(viewport.yMin, viewport.yMax, yStep).toList();
    final origin = viewport.toPixel(Offset.zero, size);

    final grid = Paint()
      ..color = gridColor
      ..strokeWidth = 1;
    for (final x in xTicks) {
      final px = viewport.toPixel(Offset(x, 0), size).dx;
      canvas.drawLine(Offset(px, 0), Offset(px, size.height), grid);
    }
    for (final y in yTicks) {
      final py = viewport.toPixel(Offset(0, y), size).dy;
      canvas.drawLine(Offset(0, py), Offset(size.width, py), grid);
    }

    final axes = Paint()
      ..color = axisColor
      ..strokeWidth = 1.25;
    final showsXAxis = viewport.yMin <= 0 && viewport.yMax >= 0;
    final showsYAxis = viewport.xMin <= 0 && viewport.xMax >= 0;
    if (showsXAxis) {
      canvas.drawLine(
        Offset(0, origin.dy),
        Offset(size.width, origin.dy),
        axes,
      );
    }
    if (showsYAxis) {
      canvas.drawLine(
        Offset(origin.dx, 0),
        Offset(origin.dx, size.height),
        axes,
      );
    }

    // Labels go along the axes, or along the edge if an axis is off screen.
    const gap = 3.0;
    for (final x in xTicks) {
      if (x == 0 && showsYAxis) continue;
      final label = _text(formatTick(x, xStep), labelColor, fontSize);
      final px = viewport.toPixel(Offset(x, 0), size).dx;
      final left = px - label.width / 2;
      if (left >= 0 && left + label.width <= size.width) {
        final double top = (origin.dy + gap).clamp(
          gap,
          math.max(gap, size.height - label.height - gap),
        );
        label.paint(canvas, Offset(left, top));
      }
      label.dispose();
    }
    for (final y in yTicks) {
      if (y == 0 && showsXAxis) continue;
      final label = _text(formatTick(y, yStep), labelColor, fontSize);
      final py = viewport.toPixel(Offset(0, y), size).dy;
      final top = py - label.height / 2;
      if (top >= 0 && top + label.height <= size.height) {
        var left = origin.dx - gap - label.width;
        if (left < gap) left = showsYAxis ? origin.dx + gap : gap;
        left = math.min(left, size.width - label.width - gap);
        label.paint(canvas, Offset(left, top));
      }
      label.dispose();
    }
    if (showsXAxis && showsYAxis) {
      final label = _text('0', labelColor, fontSize);
      final position =
          origin + const Offset(-gap, gap) - Offset(label.width, 0);
      if (position.dx >= 0 && position.dy + label.height <= size.height) {
        label.paint(canvas, position);
      }
      label.dispose();
    }
  }

  void _paintCurve(
    Canvas canvas,
    Size size,
    double Function(double) f,
    Color color,
  ) {
    final samples = (size.width * 2).round().clamp(200, 4000);
    final path = Path();
    for (final run in sampleGraph(f, viewport, samples: samples)) {
      if (run.length < 2) continue;
      for (var i = 0; i < run.length; i++) {
        final p = _onCanvas(viewport.toPixel(run[i], size), size);
        if (i == 0) {
          path.moveTo(p.dx, p.dy);
        } else {
          path.lineTo(p.dx, p.dy);
        }
      }
    }
    canvas.drawPath(
      path,
      Paint()
        ..color = color
        ..style = .stroke
        ..strokeWidth = 2
        ..strokeJoin = .round
        ..strokeCap = .round,
    );
  }

  void _paintTrace(Canvas canvas, Size size) {
    final trace = this.trace;
    if (trace == null || trace.index >= functions.length) return;
    final f = functions[trace.index];
    final y = f?.call(trace.x) ?? double.nan;
    if (!y.isFinite) return;
    final color = colorOf(trace.index);
    final point = _onCanvas(viewport.toPixel(Offset(trace.x, y), size), size);

    final line = Paint()
      ..color = color.withValues(alpha: 0.6)
      ..strokeWidth = 1;
    canvas.drawLine(Offset(point.dx, 0), Offset(point.dx, size.height), line);
    canvas.drawLine(Offset(0, point.dy), Offset(size.width, point.dy), line);

    final x = formatCoordinate(trace.x, viewport.width / size.width);
    paintPoint(
      canvas,
      size,
      point,
      '($x, ${formatCoordinate(y, viewport.height / size.height)})',
      color,
    );
  }

  /// Highlights [point] in a graph of [size]: a dot in [color], and [text]
  /// in a box next to it.
  static void paintPoint(
    Canvas canvas,
    Size size,
    Offset point,
    String text,
    Color color,
  ) {
    canvas.drawCircle(point, 5, Paint()..color = color);
    canvas.drawCircle(
      point,
      5,
      Paint()
        ..color = const Color(0xFFFFFFFF)
        ..style = .stroke
        ..strokeWidth = 1.5,
    );

    final label = _text(text, const Color(0xFF000000), 13);
    const padding = 4.0, distance = 10.0;
    var left = point.dx + distance;
    if (left + label.width + padding > size.width) {
      left = point.dx - distance - label.width;
    }
    var top = point.dy - distance - label.height;
    if (top - padding < 0) top = point.dy + distance;
    final position = Offset(
      left.clamp(
        padding,
        math.max(padding, size.width - label.width - padding),
      ),
      top.clamp(
        padding,
        math.max(padding, size.height - label.height - padding),
      ),
    );
    final box = RRect.fromRectAndRadius(
      (position & label.size).inflate(padding),
      const .circular(4),
    );
    canvas.drawRRect(box, Paint()..color = const Color(0xF2FFFFFF));
    canvas.drawRRect(
      box,
      Paint()
        ..color = color
        ..style = .stroke
        ..strokeWidth = 1,
    );
    label.paint(canvas, position);
    label.dispose();
  }

  /// Keeps points far off screen at a distance the canvas handles well.
  /// The direction of the visible part of a line barely changes.
  static Offset _onCanvas(Offset p, Size size) => Offset(
    p.dx.clamp(-10 * size.width, 11 * size.width),
    p.dy.clamp(-10 * size.height, 11 * size.height),
  );

  static TextPainter _text(String text, Color color, double fontSize) =>
      TextPainter(
        text: TextSpan(
          text: text,
          style: TextStyle(color: color, fontSize: fontSize),
        ),
        textDirection: .ltr,
      )..layout();

  /// The multiples of [step] from [min] to [max].
  static Iterable<double> _ticks(double min, double max, double step) sync* {
    final first = (min / step).ceilToDouble(),
        last = (max / step).floorToDouble();
    if (!(last - first <= 1000)) return;
    for (var k = first; k <= last; k++) {
      yield k * step;
    }
  }

  /// A round step near [rough]: 1, 2 or 5 times a power of ten.
  static double niceStep(double rough) {
    if (!(rough > 0) || !rough.isFinite) return 1;
    final power = math
        .pow(10, (math.log(rough) / math.ln10).floor())
        .toDouble();
    final fraction = rough / power;
    final nice = fraction < 1.5
        ? 1
        : fraction < 3.5
        ? 2
        : fraction < 7.5
        ? 5
        : 10;
    return nice * power;
  }

  /// [value], a multiple of [step], as a tick label.
  static String formatTick(double value, double step) {
    final decimals = (-(math.log(step) / math.ln10).floor()).clamp(0, 12);
    return _number(value, decimals);
  }

  /// [value] rounded to the [resolution] of one pixel.
  static String formatCoordinate(double value, double resolution) {
    final decimals = (-(math.log(resolution) / math.ln10).floor()).clamp(0, 12);
    return _number(value, decimals);
  }

  /// [value] with at most [decimals] decimals, without trailing zeros,
  /// and with a proper minus sign.
  static String _number(double value, int decimals) {
    if (value.abs() >= 1e15) return value.toStringAsExponential(2);
    var text = value.toStringAsFixed(decimals);
    if (text.contains('.')) text = text.replaceFirst(RegExp(r'\.?0+$'), '');
    if (text == '-0') return '0';
    return text.startsWith('-') ? '−${text.substring(1)}' : text;
  }

  @override
  bool shouldRepaint(GraphPainter oldDelegate) =>
      !listEquals(oldDelegate.functions, functions) ||
      oldDelegate.viewport != viewport ||
      oldDelegate.trace != trace;
}

/// A graph drawn to a PNG.
class RenderedGraph {
  const new({required this.png, required this.pixelSize});

  /// The size of a graph's PNG in logical pixels: 3:2.
  static const logicalSize = Size(360, 240);

  /// The resolution of a graph's PNG relative to [logicalSize].
  static const pixelRatio = 3.0;

  /// The PNG, with a transparent background.
  final Uint8List png;

  /// The size of [png] in pixels.
  final Size pixelSize;
}

/// Draws [functions] in [viewport] (see [GraphPainter]) to a PNG with a
/// transparent background, [size] logical pixels at [pixelRatio].
Future<RenderedGraph> renderGraph({
  required List<double Function(double)?> functions,
  required GraphViewport viewport,
  Size size = RenderedGraph.logicalSize,
  double pixelRatio = RenderedGraph.pixelRatio,
}) => renderPainter(
  GraphPainter(functions: functions, viewport: viewport),
  size: size,
  pixelRatio: pixelRatio,
);

/// Draws [painter] to a PNG with a transparent background, [size] logical
/// pixels at [pixelRatio].
Future<RenderedGraph> renderPainter(
  CustomPainter painter, {
  Size size = RenderedGraph.logicalSize,
  double pixelRatio = RenderedGraph.pixelRatio,
}) async {
  final recorder = ui.PictureRecorder();
  final canvas = Canvas(recorder)..scale(pixelRatio);
  painter.paint(canvas, size);
  final picture = recorder.endRecording();
  final width = (size.width * pixelRatio).round();
  final height = (size.height * pixelRatio).round();
  final ui.Image image;
  try {
    image = await picture.toImage(width, height);
  } finally {
    picture.dispose();
  }
  try {
    final bytes = await image.toByteData(format: .png);
    if (bytes == null) throw StateError('Failed to encode the graph');
    return RenderedGraph(
      png: bytes.buffer.asUint8List(),
      pixelSize: Size(width.toDouble(), height.toDouble()),
    );
  } finally {
    image.dispose();
  }
}
