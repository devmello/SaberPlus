import 'dart:math';

import 'package:material_ui/material_ui.dart';
import 'package:saber/data/editor/page.dart';
import 'package:saber/data/extensions/matrix4_extensions.dart';

/// Where the user was looking in an infinite canvas note.
///
/// This is stored in the note file so the note reopens
/// where the user left off, even on another device.
class InfiniteViewport {
  const new({required this.center, required this.scale});

  /// The canvas position at the center of the screen.
  final Offset center;

  /// How many logical pixels one canvas unit takes up on screen.
  final double scale;

  static InfiniteViewport? fromJson(Object? json) {
    if (json is! List || json.length != 3) return null;
    final values = json.whereType<num>().map((n) => n.toDouble()).toList();
    if (values.length != 3) return null;
    if (!values.every((v) => v.isFinite)) return null;
    if (values[2] <= 0) return null;
    return InfiniteViewport(
      center: Offset(values[0], values[1]),
      scale: values[2],
    );
  }

  List<double> toJson() => [center.dx, center.dy, scale];

  /// Interpolates between two viewports, zooming geometrically
  /// so that animated zooms feel uniform.
  factory lerp(InfiniteViewport a, InfiniteViewport b, double t) {
    final logScale = log(a.scale) + (log(b.scale) - log(a.scale)) * t;
    return InfiniteViewport(
      center: Offset.lerp(a.center, b.center, t)!,
      scale: exp(logScale),
    );
  }

  @override
  bool operator ==(Object other) =>
      other is InfiniteViewport &&
      other.center == center &&
      other.scale == scale;

  @override
  int get hashCode => Object.hash(center, scale);

  @override
  String toString() => 'InfiniteViewport($center, $scale)';
}

/// Conversions between screen space and canvas space for infinite canvases.
///
/// Infinite canvas content is stored in "canvas units", with the origin at
/// the top left of the text column. The [TransformationController] of the
/// canvas viewer maps canvas units to the screen, after the [baseScale].
abstract final class InfiniteCanvasGeometry {
  /// The width of the typed-text column, which starts at the origin.
  ///
  /// This is also used as the reference width when scaling down the canvas
  /// on narrow screens, in the same way that pages are scaled down to fit.
  static const double textColumnWidth = EditorPage.defaultWidth;

  /// The padding around the content when exporting or fitting it to the screen.
  static const double contentPadding = 40;

  /// The aspect ratios (height / width) that thumbnails are clamped to,
  /// so that very wide or very tall canvases still look good on the home page.
  static const minThumbnailAspectRatio = 9 / 16;
  static const maxThumbnailAspectRatio = 1.4;

  /// The widest area of the canvas (in canvas units) shown in a thumbnail.
  static const maxThumbnailWidth = textColumnWidth * 2;

  /// Pages are scaled down to fit narrow screens, so they look the same
  /// across devices. Infinite canvases are scaled by the same amount so that
  /// pens and text look the same size as they do in paged notes.
  static double baseScale(double viewportWidth) {
    if (!(viewportWidth > 0) || !viewportWidth.isFinite) return 1;
    return min(1.0, viewportWidth / textColumnWidth);
  }

  /// The transformation for the canvas viewer that shows [viewport].
  static Matrix4 matrixFor({
    required InfiniteViewport viewport,
    required Size viewportSize,
    required double baseScale,
  }) {
    final viewerScale = viewport.scale / baseScale;
    return Matrix4.translationValues(
      viewportSize.width / 2 - viewport.scale * viewport.center.dx,
      viewportSize.height / 2 - viewport.scale * viewport.center.dy,
      0,
    )..scaleByDouble(viewerScale, viewerScale, viewerScale, 1);
  }

  /// The viewport shown by the canvas viewer's [matrix].
  static InfiniteViewport viewportFrom({
    required Matrix4 matrix,
    required Size viewportSize,
    required double baseScale,
  }) {
    final scale = matrix.approxScale * baseScale;
    final translation = matrix.getTranslation();
    return InfiniteViewport(
      center: Offset(
        (viewportSize.width / 2 - translation.x) / scale,
        (viewportSize.height / 2 - translation.y) / scale,
      ),
      scale: scale,
    );
  }

  /// The area of the canvas (in canvas units) that is visible on screen.
  static Rect visibleRect({
    required Matrix4 matrix,
    required Size viewportSize,
    required double baseScale,
  }) {
    final scale = matrix.approxScale * baseScale;
    final translation = matrix.getTranslation();
    return Rect.fromLTWH(
      -translation.x / scale,
      -translation.y / scale,
      viewportSize.width / scale,
      viewportSize.height / scale,
    );
  }

  /// The viewport shown when an infinite canvas is opened for the first time:
  /// the text column fits the screen, just like a page would.
  static InfiniteViewport homeViewport(Size viewportSize) {
    final scale = baseScale(viewportSize.width);
    // Leave a small gap at the top, like the gap above the first page.
    const topGap = 32.0;
    return InfiniteViewport(
      center: Offset(
        textColumnWidth / 2,
        (viewportSize.height / 2 - topGap) / scale,
      ),
      scale: scale,
    );
  }

  /// The viewport that shows all of [content] (in canvas units) on screen,
  /// without zooming in further than [maxScale] or out further than
  /// [minScale] (both in logical pixels per canvas unit).
  static InfiniteViewport fitViewport({
    required Rect content,
    required Size viewportSize,
    required double minScale,
    required double maxScale,
  }) {
    const screenMargin = 24.0;
    final availableWidth = max(1.0, viewportSize.width - 2 * screenMargin);
    final availableHeight = max(1.0, viewportSize.height - 2 * screenMargin);
    final fitScale = min(
      availableWidth / max(content.width, 1),
      availableHeight / max(content.height, 1),
    );
    return InfiniteViewport(
      center: content.center,
      scale: fitScale.clamp(minScale, max(minScale, maxScale)),
    );
  }

  /// The area taken up by the typed text of [page], which flows down
  /// from the origin, or null if there is no text.
  static Rect? textBounds(EditorPage page, {required int lineHeight}) {
    final document = page.quill.controller.document;
    if (document.isEmpty()) return null;
    // Like [EditorPage.previewHeight], this doesn't account for wrapping,
    // so there's a fudge factor.
    final lines = document.toPlainText().split('\n').length;
    return Rect.fromLTWH(
      0,
      0,
      textColumnWidth,
      lineHeight * 1.2 + lines * lineHeight * 1.5,
    );
  }

  /// The bounding box of everything on [page], or null if it's empty.
  static Rect? contentBounds(EditorPage page, {required int lineHeight}) {
    Rect? bounds;
    void include(Rect rect) {
      if (!rect.isFinite) return;
      bounds = bounds?.expandToInclude(rect) ?? rect;
    }

    for (final stroke in page.strokes) {
      final polygon = stroke.lowQualityPolygon.where((p) => p.isFinite);
      if (polygon.isEmpty) continue;
      var left = double.infinity, top = double.infinity;
      var right = double.negativeInfinity, bottom = double.negativeInfinity;
      for (final point in polygon) {
        left = min(left, point.dx);
        top = min(top, point.dy);
        right = max(right, point.dx);
        bottom = max(bottom, point.dy);
      }
      include(Rect.fromLTRB(left, top, right, bottom));
    }
    for (final image in page.images) {
      include(image.dstRect);
    }
    final text = textBounds(page, lineHeight: lineHeight);
    if (text != null) include(text);

    return bounds;
  }

  /// The area of the canvas to export: all of the content plus some padding.
  /// An empty canvas exports the area at the top of the text column.
  static Rect exportRegion(EditorPage page, {required int lineHeight}) {
    final content = contentBounds(page, lineHeight: lineHeight);
    if (content == null) {
      return const Rect.fromLTWH(
        0,
        0,
        textColumnWidth,
        textColumnWidth * minThumbnailAspectRatio,
      );
    }
    return content.inflate(contentPadding);
  }

  /// Like [exportRegion], but with an aspect ratio between
  /// [minThumbnailAspectRatio] and [maxThumbnailAspectRatio],
  /// and at most [maxThumbnailWidth] wide.
  ///
  /// Like a page's thumbnail shows the top of the page, a big canvas's
  /// thumbnail shows the top left of its content, rather than all of it
  /// shrunk down. This also keeps thumbnails quick to render.
  static Rect thumbnailRegion(EditorPage page, {required int lineHeight}) {
    var region = exportRegion(page, lineHeight: lineHeight);
    if (region.width > maxThumbnailWidth) {
      region = region.topLeft & Size(maxThumbnailWidth, region.height);
    }

    final maxHeight = region.width * maxThumbnailAspectRatio;
    final minHeight = region.width * minThumbnailAspectRatio;
    if (region.height > maxHeight) {
      return region.topLeft & Size(region.width, maxHeight);
    } else if (region.height < minHeight) {
      return Rect.fromCenter(
        center: region.center,
        width: region.width,
        height: minHeight,
      );
    }
    return region;
  }
}
