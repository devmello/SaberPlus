import 'dart:math' as math;

import 'package:flutter/gestures.dart' show PointerScrollEvent;
import 'package:material_ui/material_ui.dart';
import 'package:saber/components/canvas/image/graph_editor_image.dart';
import 'package:saber/components/canvas/invert_widget.dart';
import 'package:saber/components/math/math_graph.dart';
import 'package:saber/components/math/math_typesetter.dart';
import 'package:saber/data/math/latex_calculator.dart';
import 'package:saber/data/prefs.dart';
import 'package:saber/i18n/strings.g.dart';

/// A full-screen, interactive view of a [graph].
///
/// Dragging pans, or traces a curve if it starts on one. Pinching or
/// scrolling zooms. Tapping shows the point on the nearest curve. Each
/// parameter has a slider that changes the curves here, not in the note.
///
/// Done pops the viewport to save into the graph; closing pops null.
class GraphView extends StatefulWidget {
  const new({super.key, required this.graph, required this.variables});

  final GraphEditorImage graph;

  /// The note's variables, which give the parameters their first values.
  final Map<String, double> variables;

  /// How far a drag can start from a curve to trace it, in logical pixels.
  static const traceDistance = 24.0;

  /// The range of a parameter's slider: [value] ± max(5, 2 |[value]|).
  static (double, double) sliderRange(double value) {
    final radius = math.max(5.0, 2 * value.abs());
    return (value - radius, value + radius);
  }

  @override
  State<GraphView> createState() => _GraphViewState();
}

class _GraphViewState extends State<GraphView> {
  late var viewport = widget.graph.viewport;

  late final parameters = widget.graph.parameters.toList()..sort();

  /// The variables' values: the note's, with the sliders' on top.
  /// A parameter the note doesn't define starts at 1.
  late final values = {
    ...widget.variables,
    for (final parameter in parameters)
      parameter: widget.variables[parameter] ?? 1.0,
  };

  late final ranges = {
    for (final parameter in parameters)
      parameter: GraphView.sliderRange(values[parameter]!),
  };

  GraphTrace? trace;

  // The current gesture.
  var _startViewport = GraphViewport.standard;
  var _startFocal = Offset.zero;
  int? _tracing;
  var _pinched = false;

  List<double Function(double)?> get _functions => widget.graph.bind(values);

  @override
  Widget build(BuildContext context) {
    final colorScheme = ColorScheme.of(context);
    final invert =
        stows.editorAutoInvert.value &&
        widget.graph.invertible &&
        Theme.brightnessOf(context) == .dark;
    final functions = _functions;

    return Scaffold(
      appBar: AppBar(
        title: Text(t.math.graph.title),
        actions: [
          IconButton(
            tooltip: t.math.graph.resetView,
            icon: const Icon(Icons.fit_screen),
            onPressed: () => setState(() {
              viewport = GraphViewport.fit(functions);
            }),
          ),
          TextButton(
            onPressed: () => Navigator.of(context).pop(viewport),
            child: Text(t.common.done),
          ),
        ],
      ),
      body: SafeArea(
        child: Column(
          children: [
            // The same shape as the PNG, so Done saves what you see.
            Flexible(
              flex: 3,
              child: Padding(
                padding: const .all(16),
                child: Center(
                  heightFactor: 1,
                  child: AspectRatio(
                    aspectRatio: RenderedGraph.logicalSize.aspectRatio,
                    child: _buildGraph(functions, invert, colorScheme),
                  ),
                ),
              ),
            ),
            Flexible(
              flex: 2,
              child: SingleChildScrollView(
                padding: const .fromLTRB(16, 0, 16, 16),
                child: Column(
                  crossAxisAlignment: .stretch,
                  children: [
                    _buildLegend(invert, colorScheme),
                    for (final parameter in parameters)
                      GraphParameterSlider(
                        parameter: parameter,
                        value: values[parameter]!,
                        range: ranges[parameter]!,
                        onChanged: (value) =>
                            setState(() => values[parameter] = value),
                      ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildGraph(
    List<double Function(double)?> functions,
    bool invert,
    ColorScheme colorScheme,
  ) {
    const radius = BorderRadius.all(.circular(8));
    return DecoratedBox(
      position: .foreground,
      decoration: BoxDecoration(
        border: .all(color: colorScheme.outlineVariant),
        borderRadius: radius,
      ),
      child: ClipRRect(
        borderRadius: radius,
        child: InvertWidget(
          invert: invert,
          child: ColoredBox(
            color: Colors.white,
            child: LayoutBuilder(
              builder: (context, constraints) {
                final size = constraints.biggest;
                return Listener(
                  onPointerSignal: (event) {
                    if (event is PointerScrollEvent) {
                      _zoom(
                        event.localPosition,
                        math.exp(-event.scrollDelta.dy / 400),
                        size,
                      );
                    }
                  },
                  child: GestureDetector(
                    behavior: .opaque,
                    onTapUp: (details) => setState(() {
                      trace = _nearest(functions, details.localPosition, size);
                    }),
                    onScaleStart: (details) =>
                        _onScaleStart(details, functions, size),
                    onScaleUpdate: (details) => _onScaleUpdate(details, size),
                    onScaleEnd: (details) {
                      if (details.pointerCount == 0) _pinched = false;
                    },
                    child: CustomPaint(
                      size: size,
                      painter: GraphPainter(
                        functions: functions,
                        viewport: viewport,
                        trace: trace,
                      ),
                    ),
                  ),
                );
              },
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildLegend(bool invert, ColorScheme colorScheme) {
    final functions = widget.graph.functions;
    return Padding(
      padding: const .only(bottom: 8),
      child: Wrap(
        spacing: 24,
        runSpacing: 8,
        children: [
          for (var i = 0; i < functions.length; i++)
            Row(
              mainAxisSize: .min,
              children: [
                InvertWidget(
                  invert: invert,
                  child: Container(
                    width: 12,
                    height: 12,
                    decoration: BoxDecoration(
                      color: GraphPainter.colorOf(i),
                      shape: .circle,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                MathTypesetter(
                  latex: functions[i],
                  fontSize: 18,
                  color: colorScheme.onSurface,
                  onError: (context, error) => Text(functions[i]),
                ),
              ],
            ),
        ],
      ),
    );
  }

  void _onScaleStart(
    ScaleStartDetails details,
    List<double Function(double)?> functions,
    Size size,
  ) {
    _startViewport = viewport;
    _startFocal = details.localFocalPoint;
    _tracing = null;
    if (details.pointerCount >= 2) {
      _pinched = true;
      return;
    }
    if (_pinched) return; // a finger is still down after pinching
    final hit = _nearest(
      functions,
      details.localFocalPoint,
      size,
      within: GraphView.traceDistance,
    );
    if (hit != null) {
      _tracing = hit.index;
      setState(() => trace = hit);
    }
  }

  void _onScaleUpdate(ScaleUpdateDetails details, Size size) {
    final tracing = _tracing;
    if (tracing != null) {
      final x = viewport.toGraph(details.localFocalPoint, size).dx;
      setState(() => trace = (index: tracing, x: x));
      return;
    }
    final next = _startViewport.transformed(
      anchor: _startViewport.toGraph(_startFocal, size),
      pixel: details.localFocalPoint,
      scale: details.pointerCount >= 2 ? details.scale : 1,
      size: size,
    );
    if (next != null) setState(() => viewport = next);
  }

  /// Zooms in [factor] times (out if it's below 1) around [pixel].
  void _zoom(Offset pixel, double factor, Size size) {
    final next = viewport.transformed(
      anchor: viewport.toGraph(pixel, size),
      pixel: pixel,
      scale: factor,
      size: size,
    );
    if (next != null) setState(() => viewport = next);
  }

  /// The point on [functions] nearest [pixel] in a graph of [size]:
  /// within [within] pixels if given, otherwise on the nearest curve,
  /// or straight above or below [pixel] if none is near.
  GraphTrace? _nearest(
    List<double Function(double)?> functions,
    Offset pixel,
    Size size, {
    double? within,
  }) {
    const window = 48;
    GraphTrace? best;
    var bestDistance = double.infinity;
    for (var i = 0; i < functions.length; i++) {
      final f = functions[i];
      if (f == null) continue;
      for (var dx = -window; dx <= window; dx++) {
        final x = viewport.toGraph(pixel + Offset(dx.toDouble(), 0), size).dx;
        final y = f(x);
        if (!y.isFinite) continue;
        final distance =
            (viewport.toPixel(Offset(x, y), size) - pixel).distance;
        if (distance < bestDistance) {
          bestDistance = distance;
          best = (index: i, x: x);
        }
      }
    }
    if (bestDistance <= (within ?? window)) return best;
    if (within != null) return null;

    final x = viewport.toGraph(pixel, size).dx;
    best = null;
    bestDistance = double.infinity;
    for (var i = 0; i < functions.length; i++) {
      final y = functions[i]?.call(x) ?? double.nan;
      if (!y.isFinite) continue;
      final distance = (viewport.toPixel(Offset(x, y), size).dy - pixel.dy)
          .abs();
      if (distance < bestDistance) {
        bestDistance = distance;
        best = (index: i, x: x);
      }
    }
    return best;
  }
}

/// A slider for a graph's [parameter], with its name and [value].
class GraphParameterSlider extends StatelessWidget {
  const new({
    super.key,
    required this.parameter,
    required this.value,
    required this.range,
    required this.onChanged,
  });

  final String parameter;
  final double value;

  /// The slider's minimum and maximum (see [GraphView.sliderRange]).
  final (double, double) range;

  final ValueChanged<double> onChanged;

  @override
  Widget build(BuildContext context) {
    final (min, max) = range;
    return Row(
      children: [
        ConstrainedBox(
          constraints: const BoxConstraints(minWidth: 96),
          child: Row(
            mainAxisSize: .min,
            children: [
              MathTypesetter(
                latex: parameter,
                fontSize: 18,
                color: ColorScheme.of(context).onSurface,
                onError: (context, error) => Text(parameter),
              ),
              Text(' = ${_format(value)}'),
            ],
          ),
        ),
        Expanded(
          child: Slider(
            key: ValueKey('graph-parameter-$parameter'),
            value: value.clamp(min, max),
            min: min,
            max: max,
            onChanged: onChanged,
          ),
        ),
      ],
    );
  }

  static String _format(double value) =>
      LatexCalculator.format(double.parse(value.toStringAsPrecision(3))) ??
      '$value';
}
