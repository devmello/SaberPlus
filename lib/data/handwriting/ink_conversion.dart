import 'dart:math';
import 'dart:ui' show Rect, Size;

import 'package:collection/collection.dart';
import 'package:perfect_freehand/perfect_freehand.dart';
import 'package:saber/components/canvas/_circle_stroke.dart';
import 'package:saber/components/canvas/_rectangle_stroke.dart';
import 'package:saber/components/canvas/_stroke.dart';
import 'package:saber/data/handwriting/handwriting_recognizer.dart';

/// One line of handwriting found in a selection.
class const HandwritingLine({
  /// The line, converted for a [HandwritingRecognizer].
  required final InkLine ink,

  /// The bounds of the line on the page.
  required final Rect bounds,

  /// The Saber strokes that make up this line.
  required final List<Stroke> strokes,
});

/// The result of [InkConversion.convert].
class const ConvertedInk({
  /// The lines of handwriting, top to bottom.
  required final List<HandwritingLine> lines,

  /// Strokes that were left out because they don't look like writing,
  /// e.g. shapes, highlighter strokes and long straight lines.
  required final List<Stroke> skipped,
}) {
  bool get isEmpty => lines.isEmpty;

  /// All strokes that were converted.
  List<Stroke> get strokes => [for (final line in lines) ...line.strokes];
}

/// Converts Saber [Stroke]s into the line-by-line format that
/// handwriting recognizers expect.
///
/// Saber doesn't store when points were drawn, and its stroke list is
/// sorted by tool rather than by drawing order. So this class:
/// - makes up timestamps at a fixed rate per point, which roughly keeps the
///   original writing speed since pointer events arrive at a steady rate;
/// - groups strokes into lines by their vertical position;
/// - orders strokes within a line by position, keeping the stored order
///   for strokes that overlap horizontally (e.g. a "t" and its cross).
abstract final class InkConversion {
  /// Made-up time between two points of a stroke.
  static const msPerPoint = 10;

  /// Made-up time between the end of a stroke and the start of the next.
  static const msBetweenStrokes = 150;

  /// Straight strokes longer than this many text heights are treated as
  /// underlines or dividers, and skipped.
  static const maxStraightLineLength = 4.0;

  /// A stroke counts as straight if its path is at most this much longer
  /// than the distance between its ends. Handwriting goes up and down,
  /// so its path is much longer.
  static const maxStraightness = 1.1;

  /// Strokes smaller than this many text heights (in both directions)
  /// are marks like dots, accents and punctuation. They are attached to
  /// the nearest line instead of being used to find lines.
  static const markSize = 0.35;

  /// A new line starts where the vertical centers of strokes jump by
  /// more than this many text heights.
  static const lineGap = 0.5;

  /// Marks above a line are more likely to belong to it (dots, accents)
  /// than marks below a line, so their distance counts for less.
  static const markAboveBias = 0.75;

  /// Splits [strokes] into lines of handwriting.
  ///
  /// Set [rightToLeft] for scripts like Arabic and Hebrew.
  static ConvertedInk convert(
    List<Stroke> strokes, {
    bool rightToLeft = false,
  }) {
    final skipped = <Stroke>[];
    final candidates = <_StrokeInfo>[];
    for (final (index, stroke) in strokes.indexed) {
      final points = _pointsOf(stroke);
      if (!_isWritingTool(stroke) || points.isEmpty) {
        skipped.add(stroke);
        continue;
      }
      candidates.add(_StrokeInfo(stroke, index, points));
    }
    if (candidates.isEmpty)
      return ConvertedInk(lines: const [], skipped: skipped);

    final textHeight = _estimateTextHeight(candidates);

    final kept = <_StrokeInfo>[];
    for (final info in candidates) {
      if (_isLongStraightLine(info, textHeight)) {
        skipped.add(info.stroke);
      } else {
        kept.add(info);
      }
    }
    if (kept.isEmpty) return ConvertedInk(lines: const [], skipped: skipped);

    final groups = _groupIntoLines(kept, textHeight);
    return ConvertedInk(
      lines: [
        for (final group in groups)
          _toHandwritingLine(group, textHeight, rightToLeft: rightToLeft),
      ],
      skipped: skipped,
    );
  }

  /// Estimates the height of the handwriting, from ascender to descender.
  ///
  /// Uses the 75th percentile of stroke heights, so that short strokes
  /// (dots, crossbars) don't pull it down.
  static double _estimateTextHeight(Iterable<_StrokeInfo> strokes) {
    final heights = strokes
        .map((info) => info.bounds.height)
        .sorted((a, b) => a.compareTo(b));
    final penSizes = strokes
        .map((info) => info.stroke.options.size)
        .sorted((a, b) => a.compareTo(b));
    final minimum = max(4 * penSizes[penSizes.length ~/ 2], 1.0);
    final percentile75 = heights[((heights.length - 1) * 0.75).round()];
    return max(percentile75, minimum);
  }

  static bool _isWritingTool(Stroke stroke) {
    if (stroke is CircleStroke || stroke is RectangleStroke) return false;
    return switch (stroke.toolId) {
      .fountainPen || .ballpointPen || .pencil || .shapePen => true,
      .highlighter ||
      .laserPointer ||
      .eraser ||
      .select ||
      .textEditing => false,
    };
  }

  static bool _isLongStraightLine(_StrokeInfo info, double textHeight) {
    final points = info.points.where((p) => p.isFinite).toList();
    if (points.length < 2) return false;

    final chord = (points.last - points.first).distance;
    if (chord <= maxStraightLineLength * textHeight) return false;

    var pathLength = 0.0;
    for (var i = 1; i < points.length; i++) {
      pathLength += (points[i] - points[i - 1]).distance;
    }
    return pathLength <= maxStraightness * chord;
  }

  static List<List<_StrokeInfo>> _groupIntoLines(
    List<_StrokeInfo> strokes,
    double textHeight,
  ) {
    final markLimit = markSize * textHeight;
    var body = <_StrokeInfo>[];
    var marks = <_StrokeInfo>[];
    for (final info in strokes) {
      final isMark =
          info.bounds.width < markLimit && info.bounds.height < markLimit;
      (isMark ? marks : body).add(info);
    }
    if (body.isEmpty) (body, marks) = (marks, body);

    // Start a new line wherever the vertical centers jump.
    body.sort((a, b) => a.bounds.center.dy.compareTo(b.bounds.center.dy));
    final lines = <List<_StrokeInfo>>[];
    double? previousCenter;
    for (final info in body) {
      final center = info.bounds.center.dy;
      if (previousCenter == null ||
          center - previousCenter > lineGap * textHeight) {
        lines.add([]);
      }
      lines.last.add(info);
      previousCenter = center;
    }

    // Attach each mark to the nearest line.
    final lineBounds = [for (final line in lines) _unionBounds(line)];
    for (final mark in marks) {
      final y = mark.bounds.center.dy;
      var bestLine = 0;
      var bestDistance = double.infinity;
      for (final (i, bounds) in lineBounds.indexed) {
        final distance = y < bounds.top
            ? (bounds.top - y) * markAboveBias
            : y > bounds.bottom
            ? y - bounds.bottom
            : 0.0;
        if (distance < bestDistance) {
          bestDistance = distance;
          bestLine = i;
        }
      }
      lines[bestLine].add(mark);
    }

    return lines;
  }

  static HandwritingLine _toHandwritingLine(
    List<_StrokeInfo> line,
    double textHeight, {
    required bool rightToLeft,
  }) {
    final ordered = _orderWithinLine(line, rightToLeft: rightToLeft);
    final bounds = _unionBounds(ordered);

    final inkStrokes = <InkStroke>[];
    var t = 0;
    for (final info in ordered) {
      final points = <InkPoint>[];
      for (final point in info.points) {
        if (!point.x.isFinite || !point.y.isFinite) continue;
        points.add(InkPoint(point.x - bounds.left, point.y - bounds.top, t));
        t += msPerPoint;
      }
      if (points.isEmpty) continue;
      inkStrokes.add(InkStroke(points));
      t += msBetweenStrokes;
    }

    return HandwritingLine(
      ink: InkLine(
        strokes: inkStrokes,
        writingArea: Size(max(bounds.width, 1), max(bounds.height, textHeight)),
      ),
      bounds: bounds,
      strokes: [for (final info in ordered) info.stroke],
    );
  }

  /// Orders the strokes of one line in writing order.
  ///
  /// Strokes that overlap horizontally (a letter, or a word written in one
  /// go plus its dots) form a cluster and keep their stored order.
  /// Clusters are ordered left to right, or right to left.
  static List<_StrokeInfo> _orderWithinLine(
    List<_StrokeInfo> line, {
    required bool rightToLeft,
  }) {
    final byLeft = line.sorted((a, b) {
      final cmp = a.bounds.left.compareTo(b.bounds.left);
      return cmp != 0 ? cmp : a.order.compareTo(b.order);
    });

    final clusters = <List<_StrokeInfo>>[];
    var clusterRight = double.negativeInfinity;
    for (final info in byLeft) {
      if (clusters.isEmpty || info.bounds.left > clusterRight) {
        clusters.add([]);
        clusterRight = info.bounds.right;
      } else {
        clusterRight = max(clusterRight, info.bounds.right);
      }
      clusters.last.add(info);
    }

    for (final cluster in clusters) {
      cluster.sort((a, b) => a.order.compareTo(b.order));
    }
    return [
      for (final cluster in rightToLeft ? clusters.reversed : clusters)
        ...cluster,
    ];
  }

  static Rect _unionBounds(Iterable<_StrokeInfo> strokes) =>
      strokes.map((info) => info.bounds).reduce((a, b) => a.expandToInclude(b));

  static List<PointVector> _pointsOf(Stroke stroke) =>
      // Reading points is safe; Stroke only protects them against writes
      // from outside its subclasses.
      // ignore: invalid_use_of_protected_member, invalid_use_of_visible_for_testing_member
      stroke.points;
}

class _StrokeInfo {
  new(this.stroke, this.order, this.points) : bounds = _boundsOf(points);

  final Stroke stroke;

  /// The stroke's position in the input list.
  final int order;

  final List<PointVector> points;
  final Rect bounds;

  static Rect _boundsOf(List<PointVector> points) {
    var minX = double.infinity, minY = double.infinity;
    var maxX = double.negativeInfinity, maxY = double.negativeInfinity;
    for (final point in points) {
      if (!point.x.isFinite || !point.y.isFinite) continue;
      minX = min(minX, point.x);
      minY = min(minY, point.y);
      maxX = max(maxX, point.x);
      maxY = max(maxY, point.y);
    }
    if (minX > maxX) return Rect.zero;
    return Rect.fromLTRB(minX, minY, maxX, maxY);
  }
}
