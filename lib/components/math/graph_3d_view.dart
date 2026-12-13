import 'dart:math' as math;

import 'package:flutter/gestures.dart' show PointerScrollEvent;
import 'package:material_ui/material_ui.dart';
import 'package:saber/components/canvas/image/graph_3d_editor_image.dart';
import 'package:saber/components/canvas/invert_widget.dart';
import 'package:saber/components/math/graph_view.dart';
import 'package:saber/components/math/math_graph.dart';
import 'package:saber/components/math/math_graph_3d.dart';
import 'package:saber/components/math/math_typesetter.dart';
import 'package:saber/data/prefs.dart';
import 'package:saber/i18n/strings.g.dart';

/// A full-screen, interactive view of a 3D [graph].
///
/// Dragging turns the graph. Pinching or scrolling zooms: the box keeps its
/// size and shows a smaller or larger domain, with z fitted to it. Tapping
/// a surface shows the point's coordinates. Each parameter has a slider
/// that changes the surfaces here, not in the note.
///
/// Done pops the viewport to save into the graph; closing pops null.
class Graph3DView extends StatefulWidget {
  const new({super.key, required this.graph, required this.variables});

  final Graph3DEditorImage graph;

  /// The note's variables, which give the parameters their first values.
  final Map<String, double> variables;

  /// How far dragging turns the graph, in degrees per logical pixel.
  static const degreesPerPixel = 0.4;

  @override
  State<Graph3DView> createState() => _Graph3DViewState();
}

class _Graph3DViewState extends State<Graph3DView> {
  late var viewport = widget.graph.view;

  late final surfaces = widget.graph.surfacesWith(widget.variables);

  late final parameters = {
    for (final surface in surfaces) ...?surface?.parameters,
  }.toList()..sort();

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

  late var _bound = _bind();

  /// The surfaces sampled for [viewport]. Turning the graph doesn't
  /// sample them again.
  late var _mesh = SurfaceMesh.sample(_bound, viewport);

  Graph3DTrace? trace;

  // The current gesture.
  var _startViewport = Graph3DViewport.standard;
  var _startFocal = Offset.zero;
  var _pinched = false;

  List<double Function(double, double)?> _bind() => [
    for (final surface in surfaces) surface?.bind(values),
  ];

  Graph3DPainter get _painter => Graph3DPainter(
    mesh: _mesh,
    viewport: viewport,
    surfaces: _bound,
    axisNames: axisNamesOf(surfaces),
    trace: trace,
  );

  /// Shows [next], sampling the surfaces again unless only the rotation
  /// changed.
  void _show(Graph3DViewport next) {
    final resample =
        next.domain != viewport.domain ||
        next.zMin != viewport.zMin ||
        next.zMax != viewport.zMax;
    setState(() {
      viewport = next;
      trace = null;
      if (resample) _mesh = SurfaceMesh.sample(_bound, next);
    });
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = ColorScheme.of(context);
    final invert =
        stows.editorAutoInvert.value &&
        widget.graph.invertible &&
        Theme.brightnessOf(context) == .dark;

    return Scaffold(
      appBar: AppBar(
        title: Text(t.math.graph.title),
        actions: [
          IconButton(
            tooltip: t.math.graph.resetView,
            icon: const Icon(Icons.fit_screen),
            onPressed: () => _show(Graph3DViewport.fit(_bound)),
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
                    child: _buildGraph(invert, colorScheme),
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
                        onChanged: (value) => setState(() {
                          values[parameter] = value;
                          _bound = _bind();
                          _mesh = SurfaceMesh.sample(_bound, viewport);
                        }),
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

  Widget _buildGraph(bool invert, ColorScheme colorScheme) {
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
                final painter = _painter;
                return Listener(
                  onPointerSignal: (event) {
                    if (event is PointerScrollEvent) {
                      _zoom(math.exp(-event.scrollDelta.dy / 400));
                    }
                  },
                  child: GestureDetector(
                    behavior: .opaque,
                    onTapUp: (details) => setState(() {
                      trace = painter.traceAt(details.localPosition, size);
                    }),
                    onScaleStart: _onScaleStart,
                    onScaleUpdate: _onScaleUpdate,
                    onScaleEnd: (details) {
                      if (details.pointerCount == 0) _pinched = false;
                    },
                    child: RepaintBoundary(
                      child: CustomPaint(size: size, painter: painter),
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
    final byHeight = SurfaceMesh.colorsByHeight(functions.length);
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
                      color: byHeight ? null : GraphPainter.colorOf(i),
                      gradient: byHeight
                          ? const LinearGradient(
                              begin: Alignment.bottomCenter,
                              end: Alignment.topCenter,
                              colors: SurfaceMesh.heightColors,
                            )
                          : null,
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

  void _onScaleStart(ScaleStartDetails details) {
    _startViewport = viewport;
    _startFocal = details.localFocalPoint;
    if (details.pointerCount >= 2) _pinched = true;
  }

  void _onScaleUpdate(ScaleUpdateDetails details) {
    if (details.pointerCount >= 2) {
      final next = _startViewport.zoomed(details.scale, _bound);
      if (next != null) _show(next);
      return;
    }
    if (_pinched) return; // a finger is still down after pinching
    final moved = details.localFocalPoint - _startFocal;
    _show(
      _startViewport.rotated(
        -moved.dx * Graph3DView.degreesPerPixel,
        moved.dy * Graph3DView.degreesPerPixel,
      ),
    );
  }

  /// Zooms in [factor] times (out if it's below 1).
  void _zoom(double factor) {
    final next = viewport.zoomed(factor, _bound);
    if (next != null) _show(next);
  }
}
