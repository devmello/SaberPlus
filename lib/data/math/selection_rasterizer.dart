import 'dart:math';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:saber/components/canvas/_circle_stroke.dart';
import 'package:saber/components/canvas/_rectangle_stroke.dart';
import 'package:saber/components/canvas/_stroke.dart';

/// Selected handwriting rendered for math recognition.
class RasterizedSelection {
  const new({required this.png, required this.bounds, required this.size});

  /// Black ink on an opaque white background.
  final Uint8List png;

  /// The bounds of the ink in page coordinates, including stroke widths.
  final Rect bounds;

  /// The size of [png] in pixels.
  final Size size;
}

/// Renders handwriting to a PNG for math recognition.
///
/// The ink is drawn black on white, whatever its colour, and scaled so it's
/// about [targetInkHeight] pixels tall, which suits recognition models that
/// were trained on typical line heights.
abstract final class SelectionRasterizer {
  static const targetInkHeight = 192.0;
  static const minScale = 0.25;
  static const maxScale = 4.0;

  /// The longest side of the PNG, including padding.
  static const maxSide = 1600.0;

  /// Padding on each side: [paddingFraction] of the ink's longer side,
  /// but at least [minPadding] pixels.
  static const paddingFraction = 0.1;
  static const minPadding = 16.0;

  /// The thickest a stroke is drawn, as a fraction of the typical size
  /// of the line's strokes. A pen that's thick for small writing blurs
  /// it once it's scaled up (a small `+` becomes a blob that the model
  /// misreads), so such strokes are drawn thinner. Normal writing, with
  /// strokes 5 or more pen widths long, is drawn as it is.
  static const maxPenFraction = 0.15;

  /// The strokes that can be converted: highlighter strokes are left out
  /// because they usually mark existing writing rather than being writing.
  static List<Stroke> recognizableStrokes(Iterable<Stroke> strokes) =>
      strokes.where((stroke) => stroke.toolId != .highlighter).toList();

  /// The bounds of [strokes] in page coordinates, including stroke widths.
  static Rect bounds(Iterable<Stroke> strokes) {
    Rect? bounds;
    for (final stroke in strokes) {
      final strokeBounds = switch (stroke) {
        CircleStroke() => Rect.fromCircle(
          center: stroke.center,
          radius: stroke.radius,
        ).inflate(stroke.options.size / 2),
        RectangleStroke() => stroke.rect.inflate(stroke.options.size / 2),
        _ => stroke.highQualityPath.getBounds(),
      };
      bounds = bounds?.expandToInclude(strokeBounds) ?? strokeBounds;
    }
    return bounds ?? .zero;
  }

  /// The largest pen size [rasterize] draws [strokes] with:
  /// [maxPenFraction] of the median stroke size (the longer side of the
  /// box around a stroke's points, without the pen width).
  @visibleForTesting
  static double maxPenSize(List<Stroke> strokes) {
    final sizes = <double>[];
    for (final stroke in strokes) {
      // ignore: invalid_use_of_protected_member, invalid_use_of_visible_for_testing_member
      final points = stroke.points;
      if (points.isEmpty) continue;
      var left = points.first.dx, right = left;
      var top = points.first.dy, bottom = top;
      for (final point in points) {
        left = min(left, point.dx);
        right = max(right, point.dx);
        top = min(top, point.dy);
        bottom = max(bottom, point.dy);
      }
      sizes.add(max(right - left, bottom - top));
    }
    if (sizes.isEmpty) return double.infinity;
    sizes.sort();
    return max(1.0, sizes[sizes.length ~/ 2] * maxPenFraction);
  }

  /// The scale from page coordinates to PNG pixels for ink of [inkSize].
  @visibleForTesting
  static double scaleFor(Size inkSize) {
    var scale = (targetInkHeight / max(inkSize.height, 1)).clamp(
      minScale,
      maxScale,
    );
    // Leave room for the padding within maxSide.
    const maxInkSide = maxSide / (1 + 2 * paddingFraction);
    final longestSide = max(inkSize.longestSide, 1);
    if (longestSide * scale > maxInkSide) scale = maxInkSide / longestSide;
    return scale;
  }

  /// Renders [strokes] (see [recognizableStrokes]) to a PNG.
  static Future<RasterizedSelection> rasterize(List<Stroke> strokes) async {
    assert(strokes.isNotEmpty);
    final inkBounds = bounds(strokes);
    final scale = scaleFor(inkBounds.size);
    final inkSize = inkBounds.size * scale;
    final padding = max(minPadding, inkSize.longestSide * paddingFraction);
    final width = max(1, (inkSize.width + 2 * padding).ceil());
    final height = max(1, (inkSize.height + 2 * padding).ceil());

    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder);
    canvas.drawRect(
      Rect.fromLTWH(0, 0, width.toDouble(), height.toDouble()),
      Paint()..color = Colors.white,
    );
    canvas.translate(padding, padding);
    canvas.scale(scale);
    canvas.translate(-inkBounds.left, -inkBounds.top);

    final fill = Paint()..color = Colors.black;
    final maxPen = maxPenSize(strokes);
    for (final stroke in strokes) {
      final outline = Paint()
        ..color = Colors.black
        ..style = .stroke
        ..strokeWidth = stroke.options.size;
      switch (stroke) {
        case CircleStroke():
          canvas.drawCircle(stroke.center, stroke.radius, outline);
        case RectangleStroke():
          canvas.drawRect(stroke.rect, outline);
        default:
          final drawn = stroke.options.size > maxPen
              ? (stroke.copy()..options.size = maxPen)
              : stroke;
          canvas.drawPath(drawn.highQualityPath, fill);
      }
    }

    final picture = recorder.endRecording();
    try {
      final image = await picture.toImage(width, height);
      try {
        final bytes = await image.toByteData(format: .png);
        if (bytes == null) throw StateError('Failed to encode PNG');
        return RasterizedSelection(
          png: bytes.buffer.asUint8List(),
          bounds: inkBounds,
          size: Size(width.toDouble(), height.toDouble()),
        );
      } finally {
        image.dispose();
      }
    } finally {
      picture.dispose();
    }
  }
}
