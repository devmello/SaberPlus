import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:fixnum/fixnum.dart';
import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:saber/components/math/math_graph.dart';
import 'package:saber/data/math/latex_calculator.dart';

/// A function to graph in 3D, such as `z = x^{2} - y^{2}`: an assignment
/// whose expression is plotted over two of its variables, [axes].
class SurfaceFunction {
  new _({
    required this.latex,
    required this.name,
    required this.expr,
    required this.axes,
  });

  /// Parses [latex] as a surface, or returns null if it isn't one.
  ///
  /// It's a surface if it's an assignment such as `z = x^{2} - y^{2}` or
  /// `z = a \sin x \cos y` whose expression uses exactly two variables that
  /// the note's [variables] don't define. Those are the [axes], and the
  /// others are [parameters].
  static SurfaceFunction? tryParse(
    String latex, {
    Map<String, double> variables = const {},
  }) {
    if (LatexCalculator.parseLine(latex) case AssignmentLine(
      :final name,
      :final expr,
    )) {
      final free = expr.variables.where((v) => !variables.containsKey(v));
      if (free.length == 2) {
        return SurfaceFunction._(
          latex: latex,
          name: name,
          expr: expr,
          axes: _axesOf(free),
        );
      }
    }
    return null;
  }

  /// Reads a surface saved in a graph, or returns null if [latex] isn't an
  /// assignment with at least two variables.
  ///
  /// It's plotted over the two variables that [variables] don't define, as
  /// when it was added. If that's ambiguous (e.g. the note's variables
  /// aren't known yet), it's plotted over [previous] if it still uses
  /// them, or else over the first two of x, y, s, t, u, v and the others.
  static SurfaceFunction? load(
    String latex, {
    Map<String, double> variables = const {},
    (String, String)? previous,
  }) {
    final line = LatexCalculator.parseLine(latex);
    if (line is! AssignmentLine) return null;
    final used = line.expr.variables;
    if (used.length < 2) return null;
    final free = used.where((v) => !variables.containsKey(v));
    final (String, String) axes;
    if (free.length == 2) {
      axes = _axesOf(free);
    } else if (previous != null &&
        used.contains(previous.$1) &&
        used.contains(previous.$2)) {
      axes = previous;
    } else {
      axes = _axesOf(used);
    }
    return SurfaceFunction._(
      latex: latex,
      name: line.name,
      expr: line.expr,
      axes: axes,
    );
  }

  /// The usual names of the horizontal axes, in order.
  static const _preferred = ['x', 'y', 's', 't', 'u', 'v'];

  /// The first two of [names]: the [_preferred] ones first, then the
  /// others in alphabetical order.
  static (String, String) _axesOf(Iterable<String> names) {
    int rank(String name) {
      final index = _preferred.indexOf(name);
      return index < 0 ? _preferred.length : index;
    }

    final sorted = names.toList()
      ..sort((a, b) {
        final byRank = rank(a).compareTo(rank(b));
        return byRank != 0 ? byRank : a.compareTo(b);
      });
    return (sorted[0], sorted[1]);
  }

  /// The LaTeX, e.g. `z=x^{2}-y^{2}`.
  final String latex;

  /// The name it assigns, e.g. `z`: the vertical axis.
  final String name;

  /// The expression, e.g. `x^{2}-y^{2}`.
  final MathExpr expr;

  /// The variables on the two horizontal axes, e.g. `x` and `y`.
  final (String, String) axes;

  /// The other variables [expr] uses, which take their values from the note.
  late final Set<String> parameters = expr.variables.difference({
    axes.$1,
    axes.$2,
  });

  /// This function of its [axes], with the [parameters] taken from
  /// [values]. Returns null if [values] lacks one of them.
  double Function(double, double)? bind(Map<String, double> values) {
    if (!parameters.every(values.containsKey)) return null;
    final scope = Map.of(values);
    final (u, v) = axes;
    return (x, y) {
      scope[u] = x;
      scope[v] = y;
      try {
        return expr.evaluate(scope);
      } on UndefinedVariable {
        return double.nan;
      }
    };
  }

  @override
  String toString() => 'SurfaceFunction($latex of $axes)';
}

/// The names of a 3D graph's axes: the horizontal axes of the first of
/// [surfaces] and the name it assigns, or else x, y and z.
(String, String, String) axisNamesOf(Iterable<SurfaceFunction?> surfaces) {
  for (final surface in surfaces) {
    if (surface == null) continue;
    return (surface.axes.$1, surface.axes.$2, surface.name);
  }
  return ('x', 'y', 'z');
}

/// The part of space a 3D graph shows, and from where: a box over [domain]
/// from [zMin] to [zMax], seen from [azimuth] and [elevation].
@immutable
class Graph3DViewport {
  const new({
    required this.domain,
    required this.zMin,
    required this.zMax,
    this.azimuth = defaultAzimuth,
    this.elevation = defaultElevation,
  });

  /// The rotation of a new graph, in degrees: from the front right,
  /// slightly above.
  static const defaultAzimuth = -60.0, defaultElevation = 30.0;

  /// x and y from −3 to 3, where the grid is fine enough for functions
  /// such as sin(x² + y²).
  static const standardDomain = GraphViewport(-3, 3, -3, 3);

  static const standard = Graph3DViewport(
    domain: standardDomain,
    zMin: -3,
    zMax: 3,
  );

  /// A box over [domain] with z fitted to [surfaces] there, leaving out
  /// outliers such as the values near a pole. A flat graph gets a range
  /// that is symmetric about 0.
  factory fit(
    List<double Function(double, double)?> surfaces, {
    GraphViewport domain = standardDomain,
    double azimuth = defaultAzimuth,
    double elevation = defaultElevation,
  }) {
    const n = SurfaceMesh.resolution;
    final values = <double>[];
    for (final f in surfaces) {
      if (f == null) continue;
      for (var i = 0; i <= n; i++) {
        final x = domain.xMin + domain.width * i / n;
        for (var j = 0; j <= n; j++) {
          final z = f(x, domain.yMin + domain.height * j / n);
          if (z.isFinite) values.add(z);
        }
      }
    }

    var zMin = standard.zMin, zMax = standard.zMax;
    if (values.isNotEmpty) {
      values.sort();
      final low = values[((values.length - 1) * 0.02).round()];
      final high = values[((values.length - 1) * 0.98).round()];
      final span = high - low;
      final magnitude = math.max(low.abs(), high.abs());
      if (span <= 1e-9 * math.max(1, magnitude)) {
        final half = math.max(standard.zMax, 1.5 * magnitude);
        zMin = -half;
        zMax = half;
      } else {
        // The extremes, unless they're far out.
        zMin = math.max(values.first, low - span / 4);
        zMax = math.min(values.last, high + span / 4);
      }
    }
    final fitted = Graph3DViewport(
      domain: domain,
      zMin: zMin,
      zMax: zMax,
      azimuth: azimuth,
      elevation: elevation,
    );
    if (fitted.isValid) return fitted;
    return Graph3DViewport(
      domain: domain.isValid ? domain : standardDomain,
      zMin: standard.zMin,
      zMax: standard.zMax,
      azimuth: azimuth,
      elevation: elevation,
    );
  }

  /// The ranges of x and y.
  final GraphViewport domain;

  /// The range of z, the vertical axis.
  final double zMin, zMax;

  /// The rotation, in degrees: [azimuth] around the vertical axis, from −180
  /// to 180, and [elevation] above the floor, from −90 to 90.
  final double azimuth, elevation;

  /// Whether this can be drawn: finite, and not empty or too large.
  bool get isValid =>
      domain.isValid &&
      zMin.isFinite &&
      zMax - zMin >= GraphViewport.minExtent &&
      zMax - zMin <= GraphViewport.maxExtent &&
      azimuth.isFinite &&
      elevation.abs() <= 90;

  /// A point in box coordinates (see [Graph3DProjection]).
  (double, double, double) toBox(double x, double y, double z) => (
    (2 * x - domain.xMin - domain.xMax) / domain.width,
    (2 * y - domain.yMin - domain.yMax) / domain.height,
    (2 * z - zMin - zMax) / (zMax - zMin) * Graph3DProjection.boxHeight,
  );

  /// The x and y of a point in box coordinates.
  (double, double) fromBox(double x, double y) => (
    domain.xMin + (x + 1) / 2 * domain.width,
    domain.yMin + (y + 1) / 2 * domain.height,
  );

  /// This viewport turned by [azimuth] and tilted by [elevation] degrees.
  Graph3DViewport rotated(double azimuth, double elevation) => Graph3DViewport(
    domain: domain,
    zMin: zMin,
    zMax: zMax,
    azimuth: _wrap(this.azimuth + azimuth),
    elevation: (this.elevation + elevation).clamp(-90.0, 90.0),
  );

  /// This viewport zoomed in [scale] times (out if [scale] is below 1)
  /// around the middle of its domain, with z fitted to [surfaces] there.
  /// Null if the domain would be too small or too large.
  Graph3DViewport? zoomed(
    double scale,
    List<double Function(double, double)?> surfaces,
  ) {
    if (!(scale > 0)) return null;
    final x = (domain.xMin + domain.xMax) / 2;
    final y = (domain.yMin + domain.yMax) / 2;
    final halfWidth = domain.width / 2 / scale;
    final halfHeight = domain.height / 2 / scale;
    final next = GraphViewport(
      x - halfWidth,
      x + halfWidth,
      y - halfHeight,
      y + halfHeight,
    );
    if (!next.isValid) return null;
    return Graph3DViewport.fit(
      surfaces,
      domain: next,
      azimuth: azimuth,
      elevation: elevation,
    );
  }

  static double _wrap(double degrees) => (degrees + 180) % 360 - 180;

  /// The keys saved in a note: `v`, the domain as `[xMin, xMax, yMin,
  /// yMax]` like a 2D graph's viewport; `z`, `[zMin, zMax]`; and `r`, the
  /// rotation `[azimuth, elevation]` in degrees.
  Map<String, List<double>> toJson() => {
    'v': domain.toJson(),
    'z': [zMin, zMax],
    'r': [azimuth, elevation],
  };

  /// Reads [toJson]. Each part that's missing or invalid is replaced by
  /// that of [standard].
  factory fromJson(Map<dynamic, dynamic> json) {
    final domain = GraphViewport.fromJson(json['v']) ?? standardDomain;
    final (zMin, zMax) = switch (_pair(json['z'])) {
      (final low, final high)
          when low.isFinite &&
              high - low >= GraphViewport.minExtent &&
              high - low <= GraphViewport.maxExtent =>
        (low, high),
      _ => (standard.zMin, standard.zMax),
    };
    final (azimuth, elevation) = switch (_pair(json['r'])) {
      (final turn, final tilt) when turn.isFinite && tilt.abs() <= 90 => (
        _wrap(turn),
        tilt,
      ),
      _ => (defaultAzimuth, defaultElevation),
    };
    return Graph3DViewport(
      domain: domain,
      zMin: zMin,
      zMax: zMax,
      azimuth: azimuth,
      elevation: elevation,
    );
  }

  static (double, double)? _pair(Object? json) {
    if (json is! List || json.length != 2) return null;
    double number(Object? value) => switch (value) {
      final num n => n.toDouble(),
      final Int64 n => n.toDouble(),
      _ => double.nan,
    };
    return (number(json[0]), number(json[1]));
  }

  @override
  bool operator ==(Object other) =>
      other is Graph3DViewport &&
      other.domain == domain &&
      other.zMin == zMin &&
      other.zMax == zMax &&
      other.azimuth == azimuth &&
      other.elevation == elevation;

  @override
  int get hashCode => Object.hash(domain, zMin, zMax, azimuth, elevation);

  @override
  String toString() =>
      'Graph3DViewport($domain, z: $zMin…$zMax, '
      'azimuth: $azimuth°, elevation: $elevation°)';
}

/// Surfaces sampled for drawing: polygons in box coordinates (see
/// [Graph3DProjection]), with each corner's colour before shading.
///
/// Sampling depends on the box but not on the rotation, so turning a graph
/// only projects and sorts the polygons again.
class SurfaceMesh {
  new _({
    required this.points,
    required this.colors,
    required this.wires,
    required this.starts,
    required this.normals,
    required this.surfaceOf,
  });

  /// The number of grid cells along each side of the domain.
  static const resolution = 40;

  /// The wireframe has a line on every this many grid lines.
  static const wireEvery = 4;

  /// The colours of a single surface, from the bottom of the box to the top
  /// (viridis).
  static const heightColors = [
    Color(0xFF440154),
    Color(0xFF3B528B),
    Color(0xFF21918C),
    Color(0xFF5EC962),
    Color(0xFFFDE725),
  ];

  /// Whether a graph of this many surfaces is coloured by height. Otherwise
  /// each surface has its own colour (see [GraphPainter.colorOf]).
  static bool colorsByHeight(int surfaces) => surfaces == 1;

  /// Samples [surfaces] on a grid over the domain of [viewport], and clips
  /// them to its box.
  ///
  /// Where a surface is undefined (NaN or infinite), it has a hole whose
  /// edges are found by bisection, so they're smooth. A grid cell where it
  /// jumps from above the box to below it, as at the pole of 1/x, is left
  /// out rather than drawn as a wall.
  factory sample(
    List<double Function(double, double)?> surfaces,
    Graph3DViewport viewport,
  ) {
    final builder = _MeshBuilder(
      viewport,
      byHeight: colorsByHeight(surfaces.length),
    );
    for (var i = 0; i < surfaces.length; i++) {
      final f = surfaces[i];
      if (f != null) builder.addSurface(f, i);
    }
    return builder.build();
  }

  /// The colour at [t] of the height of the box (see [heightColors]), as
  /// ARGB.
  static int heightColor(double t) {
    final scaled = t.clamp(0.0, 1.0) * (heightColors.length - 1);
    final k = scaled.floor().clamp(0, heightColors.length - 2);
    final from = heightColors[k].toARGB32(),
        to = heightColors[k + 1].toARGB32();
    final f = scaled - k;
    int channel(int shift) {
      final a = (from >> shift) & 0xFF, b = (to >> shift) & 0xFF;
      return (a + (b - a) * f).round() << shift;
    }

    return 0xFF000000 | channel(16) | channel(8) | channel(0);
  }

  /// The corners' x, y and z.
  final Float64List points;

  /// The corners' colours before shading, as ARGB.
  final Int32List colors;

  /// For each corner, 1 if the edge from it to the next corner of its
  /// polygon is part of the wireframe.
  final Uint8List wires;

  /// Polygon k has the corners from `starts[k]` until `starts[k + 1]`.
  final Int32List starts;

  /// The polygons' unit normals: x, y and z.
  final Float64List normals;

  /// The index of the surface each polygon belongs to.
  final Int32List surfaceOf;

  /// The number of polygons.
  int get length => starts.length - 1;
}

/// A corner of a polygon while sampling, in the graph's coordinates.
class _Corner {
  const new(this.x, this.y, this.z, this.wire);

  final double x, y, z;

  /// Whether the edge to the next corner is part of the wireframe.
  final bool wire;

  _Corner withWire(bool wire) => _Corner(x, y, z, wire);
}

class _MeshBuilder {
  new(this.viewport, {required this.byHeight});

  final Graph3DViewport viewport;
  final bool byHeight;

  final _points = <double>[];
  final _colors = <int>[];
  final _wires = <int>[];
  final _starts = <int>[0];
  final _normals = <double>[];
  final _surfaceOf = <int>[];

  void addSurface(double Function(double, double) f, int surface) {
    const n = SurfaceMesh.resolution, every = SurfaceMesh.wireEvery;
    final domain = viewport.domain;
    final xs = [
      for (var i = 0; i <= n; i++) domain.xMin + domain.width * i / n,
    ];
    final ys = [
      for (var j = 0; j <= n; j++) domain.yMin + domain.height * j / n,
    ];
    final zs = [
      for (final x in xs) [for (final y in ys) f(x, y)],
    ];
    _Corner corner(int i, int j, bool wire) =>
        _Corner(xs[i], ys[j], zs[i][j], wire);

    for (var i = 0; i < n; i++) {
      for (var j = 0; j < n; j++) {
        // Two triangles, split along the diagonal from (i, j) to
        // (i + 1, j + 1). Only grid lines are in the wireframe.
        _triangle(f, surface, [
          corner(i, j, j % every == 0),
          corner(i + 1, j, (i + 1) % every == 0),
          corner(i + 1, j + 1, false),
        ]);
        _triangle(f, surface, [
          corner(i, j, false),
          corner(i + 1, j + 1, (j + 1) % every == 0),
          corner(i, j + 1, i % every == 0),
        ]);
      }
    }
  }

  void _triangle(
    double Function(double, double) f,
    int surface,
    List<_Corner> corners,
  ) {
    final zMin = viewport.zMin, zMax = viewport.zMax;
    if (_jumps(f, corners, zMax - zMin)) return; // across a pole
    var polygon = corners;
    final defined = corners.where((corner) => corner.z.isFinite).length;
    if (defined == 0) return;
    if (defined < corners.length) {
      polygon = _clip(
        polygon,
        (corner) => corner.z.isFinite,
        (inside, outside) => _domainEdge(f, inside, outside),
      );
    }

    final above = polygon.any((corner) => corner.z > zMax);
    final below = polygon.any((corner) => corner.z < zMin);
    if (above && below) return; // a jump across the box
    if (above) {
      polygon = _clip(
        polygon,
        (corner) => corner.z <= zMax,
        (inside, outside) => _atHeight(inside, outside, zMax),
      );
    }
    if (below) {
      polygon = _clip(
        polygon,
        (corner) => corner.z >= zMin,
        (inside, outside) => _atHeight(inside, outside, zMin),
      );
    }
    if (polygon.length >= 3) _add(polygon, surface);
  }

  /// Whether [f] changes by more than [height] along an edge of [corners]
  /// and is beyond both ends in its middle, as it is across a pole.
  static bool _jumps(
    double Function(double, double) f,
    List<_Corner> corners,
    double height,
  ) {
    for (var k = 0; k < corners.length; k++) {
      final a = corners[k], b = corners[(k + 1) % corners.length];
      if (!a.z.isFinite || !b.z.isFinite || (a.z - b.z).abs() <= height) {
        continue;
      }
      final middle = f((a.x + b.x) / 2, (a.y + b.y) / 2);
      if (!(middle >= math.min(a.z, b.z) && middle <= math.max(a.z, b.z))) {
        return true;
      }
    }
    return false;
  }

  /// The part of the convex [polygon] where [inside] holds
  /// (Sutherland–Hodgman), where [cut] finds the point where an edge
  /// leaves it. Edges along the cut aren't part of the wireframe.
  static List<_Corner> _clip(
    List<_Corner> polygon,
    bool Function(_Corner) inside,
    _Corner Function(_Corner inside, _Corner outside) cut,
  ) {
    final result = <_Corner>[];
    for (var k = 0; k < polygon.length; k++) {
      final a = polygon[k], b = polygon[(k + 1) % polygon.length];
      final aInside = inside(a), bInside = inside(b);
      if (aInside) {
        result.add(a);
        if (!bInside) result.add(cut(a, b).withWire(false));
      } else if (bInside) {
        result.add(cut(b, a).withWire(a.wire));
      }
    }
    return result;
  }

  /// The point nearest [outside] where [f] is still finite, searching from
  /// [inside], where it is.
  static _Corner _domainEdge(
    double Function(double, double) f,
    _Corner inside,
    _Corner outside,
  ) {
    var a = 0.0, b = 1.0, z = inside.z;
    for (var i = 0; i < 30; i++) {
      final m = (a + b) / 2;
      final value = f(
        _lerp(inside.x, outside.x, m),
        _lerp(inside.y, outside.y, m),
      );
      if (value.isFinite) {
        a = m;
        z = value;
      } else {
        b = m;
      }
    }
    return _Corner(
      _lerp(inside.x, outside.x, a),
      _lerp(inside.y, outside.y, a),
      z,
      false,
    );
  }

  /// The point at height [z] between [inside] and [outside].
  static _Corner _atHeight(_Corner inside, _Corner outside, double z) {
    final t = (z - inside.z) / (outside.z - inside.z);
    return _Corner(
      _lerp(inside.x, outside.x, t),
      _lerp(inside.y, outside.y, t),
      z,
      false,
    );
  }

  static double _lerp(double a, double b, double t) => a + (b - a) * t;

  void _add(List<_Corner> polygon, int surface) {
    final box = [
      for (final corner in polygon)
        viewport.toBox(corner.x, corner.y, corner.z),
    ];
    // The normal by Newell's method, which also works for slivers.
    var nx = 0.0, ny = 0.0, nz = 0.0;
    for (var k = 0; k < box.length; k++) {
      final (ax, ay, az) = box[k];
      final (bx, by, bz) = box[(k + 1) % box.length];
      nx += (ay - by) * (az + bz);
      ny += (az - bz) * (ax + bx);
      nz += (ax - bx) * (ay + by);
    }
    final length = math.sqrt(nx * nx + ny * ny + nz * nz);
    if (!(length > 1e-12)) return; // no area

    final color = GraphPainter.colorOf(surface).toARGB32();
    for (var k = 0; k < box.length; k++) {
      final (x, y, z) = box[k];
      _points
        ..add(x)
        ..add(y)
        ..add(z);
      _colors.add(
        byHeight
            ? SurfaceMesh.heightColor((z / Graph3DProjection.boxHeight + 1) / 2)
            : color,
      );
      _wires.add(polygon[k].wire ? 1 : 0);
    }
    _starts.add(_points.length ~/ 3);
    _normals
      ..add(nx / length)
      ..add(ny / length)
      ..add(nz / length);
    _surfaceOf.add(surface);
  }

  SurfaceMesh build() => SurfaceMesh._(
    points: Float64List.fromList(_points),
    colors: Int32List.fromList(_colors),
    wires: Uint8List.fromList(_wires),
    starts: Int32List.fromList(_starts),
    normals: Float64List.fromList(_normals),
    surfaceOf: Int32List.fromList(_surfaceOf),
  );
}

/// How a [Graph3DViewport] is drawn in a graph of a given size: an
/// orthographic view of its box, turned by its rotation and scaled to fit,
/// with room for labels.
///
/// Box coordinates: x and y go from −1 to 1 across the domain, and z from
/// −[boxHeight] to [boxHeight] across the range of z.
class Graph3DProjection {
  factory(Graph3DViewport viewport, Size size) {
    final azimuth = viewport.azimuth * math.pi / 180;
    final elevation = viewport.elevation * math.pi / 180;
    final cosA = math.cos(azimuth), sinA = math.sin(azimuth);
    final cosE = math.cos(elevation), sinE = math.sin(elevation);

    // The scale fits the box at any azimuth, so turning doesn't zoom.
    const halfWidth = math.sqrt2;
    final halfHeight = sinE.abs() * math.sqrt2 + cosE * boxHeight;
    final width = size.width - 2 * sideMargin;
    final height = size.height - topMargin - bottomMargin;
    final scale = math.max(
      0.0,
      math.min(width / (2 * halfWidth), height / (2 * halfHeight)),
    );

    final right = (-sinA, cosA, 0.0);
    final up = (-sinE * cosA, -sinE * sinA, cosE);
    final toward = (cosE * cosA, cosE * sinA, sinE);
    // Light from above left of the viewer.
    var (lx, ly, lz) = (
      -0.35 * right.$1 + 0.55 * up.$1 + 0.75 * toward.$1,
      -0.35 * right.$2 + 0.55 * up.$2 + 0.75 * toward.$2,
      -0.35 * right.$3 + 0.55 * up.$3 + 0.75 * toward.$3,
    );
    final length = math.sqrt(lx * lx + ly * ly + lz * lz);
    lx /= length;
    ly /= length;
    lz /= length;

    return Graph3DProjection._(
      scale: scale,
      center: Offset(size.width / 2, topMargin + height / 2),
      right: right,
      up: up,
      toward: toward,
      light: (lx, ly, lz),
    );
  }

  new _({
    required this.scale,
    required this.center,
    required this.right,
    required this.up,
    required this.toward,
    required this.light,
  });

  /// Half the height of the box, in box coordinates.
  static const boxHeight = 0.8;

  /// The room left around the box for labels, in logical pixels: the tick
  /// labels of z on the side, and those of x and y at the bottom.
  static const sideMargin = 36.0, topMargin = 12.0, bottomMargin = 36.0;

  /// Logical pixels per unit of box coordinates.
  final double scale;

  /// Where the middle of the box is drawn.
  final Offset center;

  /// Unit vectors in box coordinates: to the right of the screen, up the
  /// screen, and toward the viewer.
  final (double, double, double) right, up, toward;

  /// The unit vector toward the light, in box coordinates.
  final (double, double, double) light;

  /// Where a point in box coordinates is drawn.
  Offset project(double x, double y, double z) => Offset(
    center.dx + scale * (x * right.$1 + y * right.$2 + z * right.$3),
    center.dy - scale * (x * up.$1 + y * up.$2 + z * up.$3),
  );

  /// How near a point in box coordinates is to the viewer.
  double depth(double x, double y, double z) =>
      x * toward.$1 + y * toward.$2 + z * toward.$3;
}

/// A point on one of a 3D graph's surfaces, highlighted with its value:
/// the surface's [index], and the point's [x] and [y].
typedef Graph3DTrace = ({int index, double x, double y});

/// Draws a 3D graph: the far walls of its box with a light grid, the
/// surfaces of [mesh] shaded and with a light wireframe, and labels along
/// the edges of the box.
///
/// The surfaces' polygons are drawn from the farthest to the nearest, in
/// one batch of triangles. One surface is coloured by height; several each
/// have their own colour (see [GraphPainter.colorOf]). Like 2D graphs, the
/// colours suit a light page, and are inverted in dark mode.
class Graph3DPainter extends CustomPainter {
  new({
    required this.mesh,
    required this.viewport,
    required this.surfaces,
    this.axisNames = ('x', 'y', 'z'),
    this.trace,
  });

  /// The surfaces, sampled for [viewport].
  final SurfaceMesh mesh;

  final Graph3DViewport viewport;

  /// The surfaces bound to their parameters, for the value of [trace].
  /// Null entries can't be drawn.
  final List<double Function(double, double)?> surfaces;

  /// The names of the x, y and z axes, as the calculator writes them.
  final (String, String, String) axisNames;

  /// The point to highlight, if any.
  final Graph3DTrace? trace;

  static const wallColor = Color(0x0A000000);
  static const edgeColor = Color(0x40000000);

  /// The rough distance between ticks, in logical pixels: wider for x and
  /// y, whose labels are side by side, than for z, whose labels are stacked.
  static const tickSpacing = Size(44, 30);

  /// How bright a surface is where the light doesn't reach it.
  static const ambient = 0.45;

  /// How much darker the wireframe is than the surface.
  static const wireShade = 0.72;

  /// The width of the wireframe's lines, in logical pixels.
  static const wireWidth = 0.8;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty || !viewport.isValid) return;
    final projection = Graph3DProjection(viewport, size);
    final ticks = _Ticks(viewport, projection);
    canvas.save();
    canvas.clipRect(Offset.zero & size);
    _paintWalls(canvas, projection, ticks);
    _paintSurfaces(canvas, projection);
    _paintLabels(canvas, projection, ticks);
    _paintTrace(canvas, size, projection);
    canvas.restore();
  }

  void _paintWalls(Canvas canvas, Graph3DProjection p, _Ticks ticks) {
    const h = Graph3DProjection.boxHeight;
    final (towardX, towardY, towardZ) = p.toward;
    // The walls on the far side of the box, and the floor (or the ceiling
    // if seen from below).
    final wallX = towardX > 0 ? -1.0 : 1.0;
    final wallY = towardY > 0 ? -1.0 : 1.0;
    final floor = towardZ >= 0 ? -h : h;
    final walls = [
      [(wallX, -1.0, -h), (wallX, 1.0, -h), (wallX, 1.0, h), (wallX, -1.0, h)],
      [(-1.0, wallY, -h), (1.0, wallY, -h), (1.0, wallY, h), (-1.0, wallY, h)],
      [
        (-1.0, -1.0, floor),
        (1.0, -1.0, floor),
        (1.0, 1.0, floor),
        (-1.0, 1.0, floor),
      ],
    ];
    final paths = [
      for (final wall in walls)
        Path()..addPolygon([
          for (final (x, y, z) in wall) p.project(x, y, z),
        ], true),
    ];
    final fill = Paint()..color = wallColor;
    for (final path in paths) {
      canvas.drawPath(path, fill);
    }

    final grid = Paint()
      ..color = GraphPainter.gridColor
      ..strokeWidth = 1;
    void line((double, double, double) from, (double, double, double) to) =>
        canvas.drawLine(
          p.project(from.$1, from.$2, from.$3),
          p.project(to.$1, to.$2, to.$3),
          grid,
        );
    for (final (x, _) in ticks.x) {
      line((x, wallY, -h), (x, wallY, h));
      line((x, -1, floor), (x, 1, floor));
    }
    for (final (y, _) in ticks.y) {
      line((wallX, y, -h), (wallX, y, h));
      line((-1, y, floor), (1, y, floor));
    }
    for (final (z, _) in ticks.z) {
      line((wallX, -1, z), (wallX, 1, z));
      line((-1, wallY, z), (1, wallY, z));
    }

    final edge = Paint()
      ..color = edgeColor
      ..style = .stroke
      ..strokeWidth = 1;
    for (final path in paths) {
      canvas.drawPath(path, edge);
    }
  }

  void _paintSurfaces(Canvas canvas, Graph3DProjection p) {
    final mesh = this.mesh;
    if (mesh.length == 0) return;
    final screen = _project(p);
    final order = _backToFront(p);
    final starts = mesh.starts, wires = mesh.wires;
    final colors = mesh.colors, normals = mesh.normals;

    var triangles = 0;
    for (var k = 0; k < mesh.length; k++) {
      triangles += starts[k + 1] - starts[k] - 2;
      for (var v = starts[k]; v < starts[k + 1]; v++) {
        if (wires[v] != 0) triangles += 2;
      }
    }
    final positions = Float32List(triangles * 6);
    final vertexColors = Int32List(triangles * 3);
    var count = 0;
    void vertex(double x, double y, int color) {
      positions[2 * count] = x;
      positions[2 * count + 1] = y;
      vertexColors[count++] = color;
    }

    final (lx, ly, lz) = p.light;
    const halfWidth = wireWidth / 2;
    for (final k in order) {
      final lit =
          (normals[3 * k] * lx +
                  normals[3 * k + 1] * ly +
                  normals[3 * k + 2] * lz)
              .abs();
      final shade = ambient + (1 - ambient) * lit;
      final first = starts[k], end = starts[k + 1];
      for (var v = first + 1; v < end - 1; v++) {
        for (final c in [first, v, v + 1]) {
          vertex(screen[2 * c], screen[2 * c + 1], _shaded(colors[c], shade));
        }
      }
      // The polygon's wireframe edges, over it but under nearer polygons.
      for (var v = first; v < end; v++) {
        if (wires[v] == 0) continue;
        final w = v + 1 < end ? v + 1 : first;
        final ax = screen[2 * v], ay = screen[2 * v + 1];
        final bx = screen[2 * w], by = screen[2 * w + 1];
        final length = math.sqrt((bx - ax) * (bx - ax) + (by - ay) * (by - ay));
        final ox = length > 0 ? -(by - ay) / length * halfWidth : 0.0;
        final oy = length > 0 ? (bx - ax) / length * halfWidth : 0.0;
        final from = _shaded(colors[v], shade * wireShade);
        final to = _shaded(colors[w], shade * wireShade);
        vertex(ax + ox, ay + oy, from);
        vertex(bx + ox, by + oy, to);
        vertex(bx - ox, by - oy, to);
        vertex(ax + ox, ay + oy, from);
        vertex(bx - ox, by - oy, to);
        vertex(ax - ox, ay - oy, from);
      }
    }

    final vertices = ui.Vertices.raw(
      .triangles,
      positions,
      colors: vertexColors,
    );
    canvas.drawVertices(vertices, .dst, Paint());
    vertices.dispose();
  }

  /// [argb] with its colour channels scaled by [factor], opaque.
  static int _shaded(int argb, double factor) {
    int channel(int shift) =>
        (((argb >> shift) & 0xFF) * factor).round().clamp(0, 255) << shift;
    return 0xFF000000 | channel(16) | channel(8) | channel(0);
  }

  /// Where each corner of [mesh] is drawn: x and y.
  Float32List _project(Graph3DProjection p) {
    final points = mesh.points;
    final screen = Float32List(points.length ~/ 3 * 2);
    for (var v = 0; v < points.length ~/ 3; v++) {
      final position = p.project(
        points[3 * v],
        points[3 * v + 1],
        points[3 * v + 2],
      );
      screen[2 * v] = position.dx;
      screen[2 * v + 1] = position.dy;
    }
    return screen;
  }

  /// The indices of [mesh]'s polygons, from the farthest to the nearest.
  List<int> _backToFront(Graph3DProjection p) {
    final points = mesh.points, starts = mesh.starts;
    final depths = Float64List(mesh.length);
    for (var k = 0; k < mesh.length; k++) {
      var sum = 0.0;
      for (var v = starts[k]; v < starts[k + 1]; v++) {
        sum += p.depth(points[3 * v], points[3 * v + 1], points[3 * v + 2]);
      }
      depths[k] = sum / (starts[k + 1] - starts[k]);
    }
    return List.generate(mesh.length, (k) => k)
      ..sort((a, b) => depths[a].compareTo(depths[b]));
  }

  void _paintLabels(Canvas canvas, Graph3DProjection p, _Ticks ticks) {
    const h = Graph3DProjection.boxHeight;
    final placed = <Rect>[];
    final (xName, yName, zName) = axisNames;
    // x and y along the lowest of their edges on screen, z along the
    // leftmost vertical edge.
    _paintAxis(
      canvas,
      p,
      placed,
      edges: [
        for (final y in const [-1.0, 1.0])
          for (final z in const [-h, h]) ((-1.0, y, z), (1.0, y, z)),
      ],
      ticks: ticks.x,
      step: ticks.xStep,
      name: xName,
    );
    _paintAxis(
      canvas,
      p,
      placed,
      edges: [
        for (final x in const [-1.0, 1.0])
          for (final z in const [-h, h]) ((x, -1.0, z), (x, 1.0, z)),
      ],
      ticks: ticks.y,
      step: ticks.yStep,
      name: yName,
    );
    _paintAxis(
      canvas,
      p,
      placed,
      edges: [
        for (final x in const [-1.0, 1.0])
          for (final y in const [-1.0, 1.0]) ((x, y, -h), (x, y, h)),
      ],
      ticks: ticks.z,
      step: ticks.zStep,
      name: zName,
      vertical: true,
    );
  }

  /// Labels [ticks] and the axis [name] along one of [edges]: the lowest on
  /// screen, or the leftmost if [vertical], and else the nearest. Labels
  /// that would overlap those already [placed] are left out.
  void _paintAxis(
    Canvas canvas,
    Graph3DProjection p,
    List<Rect> placed, {
    required List<((double, double, double), (double, double, double))> edges,
    required List<(double, double)> ticks,
    required double step,
    required String name,
    bool vertical = false,
  }) {
    Offset project((double, double, double) point) =>
        p.project(point.$1, point.$2, point.$3);
    double depth((double, double, double) point) =>
        p.depth(point.$1, point.$2, point.$3);

    var edge = edges.first;
    var best = double.negativeInfinity, bestDepth = double.negativeInfinity;
    for (final candidate in edges) {
      final middle = (project(candidate.$1) + project(candidate.$2)) / 2;
      final score = vertical ? -middle.dx : middle.dy;
      final nearness = depth(candidate.$1) + depth(candidate.$2);
      if (score > best + 0.5 || (score > best - 0.5 && nearness > bestDepth)) {
        edge = candidate;
        best = score;
        bestDepth = nearness;
      }
    }

    final start = project(edge.$1), end = project(edge.$2);
    final middle = (start + end) / 2;
    var outward = middle - p.center;
    outward = outward.distance > 1e-6
        ? outward / outward.distance
        : const Offset(0, 1);
    const gap = 4.0;

    /// Where a label of [size] goes, just beyond [anchor] and the
    /// [distance] from it.
    Rect beside(Offset anchor, Size size, double distance) {
      final along =
          (outward.dx.abs() * size.width + outward.dy.abs() * size.height) / 2;
      return Rect.fromCenter(
        center: anchor + outward * (distance + along),
        width: size.width,
        height: size.height,
      );
    }

    // The edges go from −1 to 1 in x or y, or from −h to h in z.
    final halfLength = vertical ? Graph3DProjection.boxHeight : 1.0;
    var farthest = 0.0;
    for (final (position, value) in ticks) {
      final label = _text(
        GraphPainter.formatTick(value, step),
        GraphPainter.labelColor,
        11,
      );
      final t = (position + halfLength) / (2 * halfLength);
      final rect = beside(Offset.lerp(start, end, t)!, label.size, gap);
      if (!placed.any((other) => other.overlaps(rect.inflate(1)))) {
        label.paint(canvas, rect.topLeft);
        placed.add(rect);
        farthest = math.max(
          farthest,
          outward.dx.abs() * rect.width + outward.dy.abs() * rect.height,
        );
      }
      label.dispose();
    }

    final label = _text(_plain(name), GraphPainter.axisColor, 13, italic: true);
    final rect = beside(middle, label.size, gap + farthest + gap);
    label.paint(canvas, rect.topLeft);
    placed.add(rect);
    label.dispose();
  }

  void _paintTrace(Canvas canvas, Size size, Graph3DProjection p) {
    final trace = this.trace;
    if (trace == null || trace.index >= surfaces.length) return;
    final z = surfaces[trace.index]?.call(trace.x, trace.y) ?? double.nan;
    if (!z.isFinite || z < viewport.zMin || z > viewport.zMax) return;
    final (bx, by, bz) = viewport.toBox(trace.x, trace.y, z);
    final color = SurfaceMesh.colorsByHeight(surfaces.length)
        ? const Color(0xFF000000)
        : GraphPainter.colorOf(trace.index);

    // Rounded to about a pixel along each axis.
    final domain = viewport.domain;
    final pixels = 2 * p.scale;
    String format(double value, double range, double length) =>
        GraphPainter.formatCoordinate(value, range / math.max(1, length));
    final text =
        '(${format(trace.x, domain.width, pixels)}, '
        '${format(trace.y, domain.height, pixels)}, '
        '${format(z, viewport.zMax - viewport.zMin, pixels * Graph3DProjection.boxHeight)})';
    GraphPainter.paintPoint(canvas, size, p.project(bx, by, bz), text, color);
  }

  /// The point of the surfaces drawn at [pixel] in a graph of [size], or
  /// null if there's none.
  Graph3DTrace? traceAt(Offset pixel, Size size) {
    if (size.isEmpty || !viewport.isValid || mesh.length == 0) return null;
    final p = Graph3DProjection(viewport, size);
    final screen = _project(p);
    final points = mesh.points, starts = mesh.starts;
    for (final k in _backToFront(p).reversed) {
      final first = starts[k];
      for (var v = first + 1; v < starts[k + 1] - 1; v++) {
        final weights = _barycentric(pixel, screen, first, v, v + 1);
        if (weights == null) continue;
        final (wa, wb, wc) = weights;
        double at(int axis) =>
            wa * points[3 * first + axis] +
            wb * points[3 * v + axis] +
            wc * points[3 * (v + 1) + axis];
        final (x, y) = viewport.fromBox(at(0), at(1));
        return (index: mesh.surfaceOf[k], x: x, y: y);
      }
    }
    return null;
  }

  /// The barycentric coordinates of [point] in the triangle of corners
  /// [a], [b] and [c] in [screen], or null if it's outside.
  static (double, double, double)? _barycentric(
    Offset point,
    Float32List screen,
    int a,
    int b,
    int c,
  ) {
    final ax = screen[2 * a], ay = screen[2 * a + 1];
    final bx = screen[2 * b], by = screen[2 * b + 1];
    final cx = screen[2 * c], cy = screen[2 * c + 1];
    final det = (by - cy) * (ax - cx) + (cx - bx) * (ay - cy);
    if (det.abs() < 1e-9) return null;
    final wa =
        ((by - cy) * (point.dx - cx) + (cx - bx) * (point.dy - cy)) / det;
    final wb =
        ((cy - ay) * (point.dx - cx) + (ax - cx) * (point.dy - cy)) / det;
    final wc = 1 - wa - wb;
    const tolerance = -1e-6;
    if (wa < tolerance || wb < tolerance || wc < tolerance) return null;
    return (wa, wb, wc);
  }

  static TextPainter _text(
    String text,
    Color color,
    double fontSize, {
    bool italic = false,
  }) => TextPainter(
    text: TextSpan(
      text: text,
      style: TextStyle(
        color: color,
        fontSize: fontSize,
        fontStyle: italic ? .italic : .normal,
      ),
    ),
    textDirection: .ltr,
  )..layout();

  /// [name], a variable as the calculator writes it (`x`, `x_1` or
  /// `\theta`), as plain text.
  static String _plain(String name) {
    if (!name.startsWith(r'\')) return name;
    final index = _greekNames.indexOf(name.substring(1));
    return index < 0 ? name.substring(1) : _greekLetters[index];
  }

  static const _greekNames = [
    'alpha', 'beta', 'gamma', 'delta', 'epsilon', 'zeta', 'eta', 'theta', //
    'iota', 'kappa', 'lambda', 'mu', 'nu', 'xi', 'rho', 'sigma', 'tau',
    'upsilon', 'phi', 'chi', 'psi', 'omega', 'varphi', 'vartheta',
  ];
  static const _greekLetters = [
    'α', 'β', 'γ', 'δ', 'ε', 'ζ', 'η', 'θ', 'ι', 'κ', 'λ', 'μ', 'ν', 'ξ', //
    'ρ', 'σ', 'τ', 'υ', 'φ', 'χ', 'ψ', 'ω', 'φ', 'θ',
  ];

  @override
  bool shouldRepaint(Graph3DPainter oldDelegate) =>
      oldDelegate.mesh != mesh ||
      oldDelegate.viewport != viewport ||
      oldDelegate.trace != trace ||
      oldDelegate.axisNames != axisNames ||
      !listEquals(oldDelegate.surfaces, surfaces);
}

/// The ticks along each axis of a 3D graph, with round values about
/// [Graph3DPainter.tickSpacing] apart: (position in box coordinates, value).
class _Ticks {
  factory(Graph3DViewport viewport, Graph3DProjection p) {
    final domain = viewport.domain;
    const spacing = Graph3DPainter.tickSpacing;
    final xStep = _step(domain.width, 2 * p.scale, spacing.width);
    final yStep = _step(domain.height, 2 * p.scale, spacing.width);
    final zStep = _step(
      viewport.zMax - viewport.zMin,
      2 * Graph3DProjection.boxHeight * p.scale,
      spacing.height,
    );
    return _Ticks._(
      x: [
        for (final x in _values(domain.xMin, domain.xMax, xStep))
          (viewport.toBox(x, 0, viewport.zMin).$1, x),
      ],
      y: [
        for (final y in _values(domain.yMin, domain.yMax, yStep))
          (viewport.toBox(0, y, viewport.zMin).$2, y),
      ],
      z: [
        for (final z in _values(viewport.zMin, viewport.zMax, zStep))
          (viewport.toBox(0, 0, z).$3, z),
      ],
      xStep: xStep,
      yStep: yStep,
      zStep: zStep,
    );
  }

  new _({
    required this.x,
    required this.y,
    required this.z,
    required this.xStep,
    required this.yStep,
    required this.zStep,
  });

  final List<(double, double)> x, y, z;
  final double xStep, yStep, zStep;

  static double _step(double range, double pixels, double spacing) =>
      GraphPainter.niceStep(range * spacing / math.max(1, pixels));

  /// The multiples of [step] from [min] to [max].
  static Iterable<double> _values(double min, double max, double step) sync* {
    final first = (min / step).ceilToDouble();
    final last = (max / step).floorToDouble();
    if (!(last - first <= 100)) return;
    for (var k = first; k <= last; k++) {
      yield k * step;
    }
  }
}

/// Draws [surfaces] in [viewport] (see [Graph3DPainter]) to a PNG with a
/// transparent background, [size] logical pixels at [pixelRatio].
Future<RenderedGraph> renderGraph3D({
  required List<double Function(double, double)?> surfaces,
  required Graph3DViewport viewport,
  (String, String, String) axisNames = ('x', 'y', 'z'),
  Size size = RenderedGraph.logicalSize,
  double pixelRatio = RenderedGraph.pixelRatio,
}) => renderPainter(
  Graph3DPainter(
    mesh: SurfaceMesh.sample(surfaces, viewport),
    viewport: viewport,
    surfaces: surfaces,
    axisNames: axisNames,
  ),
  size: size,
  pixelRatio: pixelRatio,
);
