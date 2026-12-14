import 'dart:math';
import 'dart:ui' as ui;

import 'package:defer_pointer/defer_pointer.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_quill/flutter_quill.dart';
import 'package:material_ui/material_ui.dart';
import 'package:onyxsdk_pen/onyxsdk_pen.dart';
import 'package:saber/components/canvas/_canvas_painter.dart';
import 'package:saber/components/canvas/_stroke.dart';
import 'package:saber/components/canvas/canvas.dart' as page_canvas;
import 'package:saber/components/canvas/canvas_image.dart';
import 'package:saber/components/canvas/inner_canvas.dart';
import 'package:saber/components/note_links/note_link_actions.dart';
import 'package:saber/data/editor/editor_core_info.dart';
import 'package:saber/data/editor/infinite_canvas_geometry.dart';
import 'package:saber/data/editor/page.dart';
import 'package:saber/data/extensions/color_extensions.dart';
import 'package:saber/data/prefs.dart';
import 'package:saber/data/tools/_tool.dart';
import 'package:saber/data/tools/select.dart';
import 'package:saber/i18n/strings.g.dart';
import 'package:sbn/canvas_background_pattern.dart';
import 'package:sbn/quill_styles.dart';

/// The drawing surface of an infinite canvas note.
///
/// This is the infinite counterpart of a page's [InnerCanvas].
/// Its top left corner is the origin of the canvas, and its content can be
/// anywhere around it, including at negative coordinates.
/// It has a tiny size of its own: use it inside a transform that moves it
/// around the screen, like the canvas viewer's.
class InfiniteCanvas extends StatefulWidget {
  const new({
    super.key,
    this.originKey,
    required this.page,
    required this.coreInfo,
    required this.visibleRect,
    required this.screenScale,
    required this.currentScale,
    this.textEditing = false,
    this.currentStroke,
    this.currentSelection,
    this.currentTool,
  });

  /// Attached to the widget at the canvas origin, so that
  /// [EditorPage.renderBox] converts to canvas coordinates.
  final Key? originKey;

  final EditorPage page;
  final EditorCoreInfo coreInfo;

  /// The area of the canvas that is visible, in canvas units.
  /// Only this area of the background pattern is painted.
  final Rect visibleRect;

  /// How many logical pixels one canvas unit takes up on screen.
  /// This is used to thin out the background pattern when zoomed out.
  final double screenScale;

  /// The zoom level of the canvas viewer, used to pick the stroke quality
  /// in the same way as for pages.
  final double currentScale;

  final bool textEditing;
  final Stroke? currentStroke;
  final SelectResult? currentSelection;

  /// The tool being used in the editor, or null if this canvas
  /// isn't being edited (e.g. when exporting).
  final Tool? currentTool;

  @override
  State<InfiniteCanvas> createState() => _InfiniteCanvasState();
}

class _InfiniteCanvasState extends State<InfiniteCanvas> {
  final _quillScrollController = ScrollController();

  @override
  void dispose() {
    _quillScrollController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final brightness = theme.brightness;
    final invert = stows.editorAutoInvert.value && brightness == .dark;
    final invertColorScheme =
        !stows.editorAutoInvert.value && brightness == .dark;
    final primaryColor = colorScheme.primary.withInversion(invertColorScheme);
    final secondaryColor = colorScheme.secondary.withInversion(
      invertColorScheme,
    );

    final coreInfo = widget.coreInfo;
    final page = widget.page;
    final readOnly = coreInfo.readOnly;
    final lineHeight = coreInfo.lineHeight;
    final currentTool = widget.currentTool;
    final currentToolIsSelect = currentTool is Select;
    final imagesCullRect = widget.visibleRect.inflate(
      widget.visibleRect.longestSide / 2,
    );

    return DeferredPointerHandler(
      child: _UnboundedStack(
        key: widget.originKey,
        children: [
          // Gives the stack a (tiny) size: everything else is positioned
          const SizedBox.square(dimension: 1),

          Positioned.fromRect(
            rect: widget.visibleRect,
            child: RepaintBoundary(
              child: CustomPaint(
                painter: InfiniteBackgroundPainter(
                  visibleRect: widget.visibleRect,
                  screenScale: widget.screenScale,
                  invert: invert,
                  backgroundColor:
                      coreInfo.backgroundColor ??
                      InnerCanvas.defaultBackgroundColor,
                  backgroundPattern: coreInfo.backgroundPattern,
                  lineHeight: lineHeight,
                  lineThickness: coreInfo.lineThickness,
                  primaryColor: primaryColor,
                  secondaryColor: secondaryColor,
                ),
              ),
            ),
          ),

          // Like each page (see [page_canvas.Canvas]), the visible area has
          // an Onyx pen area beneath the content for low latency drawing.
          // It's sized in screen pixels and scaled down to cover the visible
          // area, so zooming transforms its platform view (like on a page)
          // instead of resizing it every frame.
          if (currentTool != null && widget.screenScale > 0)
            Positioned(
              left: widget.visibleRect.left,
              top: widget.visibleRect.top,
              width: (widget.visibleRect.width * widget.screenScale)
                  .roundToDouble(),
              height: (widget.visibleRect.height * widget.screenScale)
                  .roundToDouble(),
              child: Transform.scale(
                scale: 1 / widget.screenScale,
                alignment: .topLeft,
                child: OnyxSdkPenArea(
                  refreshDelay: const Duration(seconds: 1),
                  strokeStyle: page_canvas.Canvas.onyxStrokeStyle(currentTool),
                  strokeColor: page_canvas.Canvas.onyxStrokeColor(currentTool),
                  strokeWidth: page_canvas.Canvas.onyxStrokeWidth(
                    currentTool,
                    widget.screenScale,
                  ),
                  child: const SizedBox.expand(),
                ),
              ),
            ),

          Positioned(
            left: 0,
            top: 0,
            width: InfiniteCanvasGeometry.textColumnWidth,
            child: IgnorePointer(
              ignoring: readOnly || !widget.textEditing,
              child: ConstrainedBox(
                constraints: BoxConstraints(minHeight: lineHeight * 4.0),
                child: QuillEditor(
                  controller: page.quill.controller,
                  config: QuillEditorConfig(
                    customStyles: SaberQuillStyles.get(
                      invert: invert,
                      secondary: colorScheme.secondary,
                      lineHeight: lineHeight,
                    ),
                    scrollable: false,
                    autoFocus: false,
                    expands: false,
                    placeholder: widget.textEditing
                        ? t.editor.quill.typeSomething
                        : null,
                    showCursor: true,
                    keyboardAppearance: invert ? .dark : .light,
                    padding: .only(
                      top: lineHeight * 1.2,
                      left: lineHeight * 0.5,
                      right: lineHeight * 0.5,
                      bottom: lineHeight * 0.5,
                    ),
                    showCodeBlockLineNumbers: false,
                    customRecognizerBuilder: noteLinkRecognizerBuilder(
                      context,
                      currentPath: widget.coreInfo.filePath,
                    ),
                  ),
                  scrollController: _quillScrollController,
                  focusNode: page.quill.focusNode,
                ),
              ),
            ),
          ),

          // Like pages, images are only built (and loaded) when near the screen
          for (final image in page.images)
            if (image.dstRect.overlaps(imagesCullRect))
              CanvasImage(
                filePath: coreInfo.filePath,
                image: image,
                // Images can be moved anywhere on an infinite canvas
                pageSize: .infinite,
                setAsBackground: null,
                readOnly: readOnly || !currentToolIsSelect,
                selected:
                    widget.currentSelection?.images.contains(image) ?? false,
              ),

          Positioned(
            left: 0,
            top: 0,
            width: 1,
            height: 1,
            child: IgnorePointer(
              child: RepaintBoundary(
                child: CustomPaint(
                  painter: CanvasPainter(
                    repaint: page,
                    invert: invert,
                    strokes: page.strokes,
                    laserStrokes: page.laserStrokes,
                    currentStroke: widget.currentStroke,
                    currentSelection: widget.currentSelection,
                    primaryColor: primaryColor,
                    page: page,
                    showPageIndicator: false,
                    pageIndex: 0,
                    totalPages: 1,
                    currentScale: widget.currentScale,
                    defaultTextStyle: theme.textTheme.bodyMedium!,
                    unbounded: true,
                    screenScale: widget.screenScale,
                  ),
                  isComplex: true,
                  willChange: true,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Shows the part of an infinite canvas inside [region],
/// e.g. for exporting or for thumbnails.
class InfiniteCanvasRegion extends StatelessWidget {
  const new({
    super.key,
    required this.coreInfo,
    required this.region,
    required this.screenScale,
  });

  final EditorCoreInfo coreInfo;

  /// The area of the canvas to show, in canvas units.
  final Rect region;

  /// How many logical pixels one canvas unit takes up in the output.
  final double screenScale;

  @override
  Widget build(BuildContext context) {
    return SizedBox.fromSize(
      size: region.size,
      child: ClipRect(
        child: Transform.translate(
          offset: -region.topLeft,
          child: InfiniteCanvas(
            page: coreInfo.pages.first,
            coreInfo: coreInfo,
            visibleRect: region,
            screenScale: screenScale,
            // always use high quality strokes when exporting
            currentScale: double.maxFinite,
          ),
        ),
      ),
    );
  }
}

/// A [Stack] that can be hit tested anywhere, even outside of its own bounds,
/// so its children can be positioned anywhere around its origin.
class _UnboundedStack extends Stack {
  const new({super.key, super.children})
    : super(alignment: Alignment.topLeft, clipBehavior: .none);

  @override
  RenderStack createRenderObject(BuildContext context) => _RenderUnboundedStack(
    alignment: alignment,
    textDirection: textDirection ?? Directionality.maybeOf(context),
    fit: fit,
    clipBehavior: clipBehavior,
  );
}

class _RenderUnboundedStack extends RenderStack {
  new({super.alignment, super.textDirection, super.fit, super.clipBehavior});

  @override
  bool hitTest(BoxHitTestResult result, {required Offset position}) {
    // Unlike [RenderBox.hitTest], [position] doesn't need to be inside [size].
    if (hitTestChildren(result, position: position)) {
      result.add(BoxHitTestEntry(this, position));
      return true;
    }
    return false;
  }
}

/// Paints the background color and pattern of an infinite canvas,
/// only inside [visibleRect].
///
/// When zoomed out, the pattern is gradually thinned out so that it doesn't
/// turn into noise (or slow down the app with millions of dots).
class InfiniteBackgroundPainter extends CustomPainter {
  const new({
    required this.visibleRect,
    required this.screenScale,
    required this.invert,
    required this.backgroundColor,
    required this.backgroundPattern,
    required this.lineHeight,
    required this.lineThickness,
    required this.primaryColor,
    required this.secondaryColor,
  });

  /// The area of the canvas to paint, in canvas units.
  /// The painter's canvas is expected to be positioned at its top left.
  final Rect visibleRect;
  final double screenScale;
  final bool invert;
  final Color backgroundColor;
  final CanvasBackgroundPattern backgroundPattern;
  final int lineHeight;
  final int lineThickness;
  final Color primaryColor, secondaryColor;

  /// Pattern lines that would be closer together than this many
  /// logical pixels on screen are thinned out.
  static const minLineSpacing = 10.0;

  /// Like [minLineSpacing] but for dots,
  /// which are more expensive and look busier.
  static const minDotSpacing = 16.0;

  /// The opacity of the pattern, matching [CanvasBackgroundPainter].
  static const patternAlpha = 0.2;

  /// Whether [pattern] makes sense on an infinite canvas.
  /// Others (e.g. Cornell notes) are designed around the edges of a page.
  static bool supportsPattern(CanvasBackgroundPattern pattern) =>
      switch (pattern) {
        .none || .lined || .grid || .dots || .staffs || .tablature => true,
        .collegeLtr || .collegeRtl || .cornell => false,
        // Fork: these are only drawn on pages for now.
        .graph ||
        .coordinate ||
        .polar ||
        .isometric ||
        .handwriting ||
        .checklist ||
        .planner => false,
      };

  /// Returns the spacing between pattern elements (in canvas units)
  /// after thinning, and the opacity (0 to 1) of the elements that will
  /// be thinned out next.
  ///
  /// The spacing is [lineHeight] times a power of two, so that thinned out
  /// patterns line up with the full pattern.
  @visibleForTesting
  static (double spacing, double fineOpacity) thinnedSpacing({
    required int lineHeight,
    required double screenScale,
    required double minSpacing,
  }) {
    var spacing = lineHeight.toDouble();
    if (!(screenScale > 0) || !screenScale.isFinite || spacing <= 0) {
      return (spacing, 1);
    }
    while (spacing * screenScale < minSpacing) {
      spacing *= 2;
    }
    // Fade out every other element as we approach the next thinning level
    final fineOpacity = ((spacing * screenScale - minSpacing) / minSpacing)
        .clamp(0.0, 1.0);
    return (spacing, fineOpacity);
  }

  @override
  void paint(Canvas canvas, Size size) {
    canvas.drawRect(
      Offset.zero & size,
      Paint()..color = backgroundColor.withInversion(invert),
    );
    if (backgroundPattern == .none) return;
    if (!(screenScale > 0) || !screenScale.isFinite) return;

    canvas.save();
    canvas.clipRect(Offset.zero & size);
    canvas.translate(-visibleRect.left, -visibleRect.top);

    // Lines are at least one physical-ish pixel wide so they don't vanish
    final strokeWidth = max(lineThickness.toDouble(), 1 / screenScale);
    final primary = primaryColor.withValues(alpha: patternAlpha);
    final secondary = secondaryColor.withValues(alpha: patternAlpha);

    switch (backgroundPattern) {
      case .none:
        break;
      case .lined:
      case .cornell:
        _paintHorizontalLines(canvas, primary, strokeWidth);
      case .collegeLtr:
      case .collegeRtl:
        _paintHorizontalLines(canvas, primary, strokeWidth);
        final x = backgroundPattern == .collegeLtr
            ? lineHeight * 2.0
            : InfiniteCanvasGeometry.textColumnWidth - lineHeight * 2.0;
        canvas.drawLine(
          Offset(x, visibleRect.top),
          Offset(x, visibleRect.bottom),
          Paint()
            ..color = secondary
            ..strokeWidth = strokeWidth,
        );
      case .grid:
        _paintHorizontalLines(canvas, primary, strokeWidth);
        _paintVerticalLines(canvas, primary, strokeWidth);
      case .dots:
        _paintDots(canvas, primary);
      case .staffs:
        _paintStaffs(canvas, primary, strokeWidth, staffSpaces: 4);
      case .tablature:
        _paintStaffs(canvas, primary, strokeWidth, staffSpaces: 5);
      // Fork: not offered here (see supportsPattern), but drawn as the
      // nearest pattern of Saber's if a note has one.
      case .graph:
      case .coordinate:
        _paintHorizontalLines(canvas, primary, strokeWidth);
        _paintVerticalLines(canvas, primary, strokeWidth);
      case .isometric:
        _paintDots(canvas, primary);
      case .handwriting:
      case .checklist:
      case .planner:
        _paintHorizontalLines(canvas, primary, strokeWidth);
      case .polar:
        break;
    }

    canvas.restore();
  }

  /// Paints lines at every multiple of the (thinned) spacing between
  /// [start] and [end], calling [drawLine] with a coarse or fine paint.
  void _forEachLine({
    required double start,
    required double end,
    required Color color,
    required double strokeWidth,
    required void Function(double position, Paint paint) drawLine,
  }) {
    final (spacing, fineOpacity) = thinnedSpacing(
      lineHeight: lineHeight,
      screenScale: screenScale,
      minSpacing: minLineSpacing,
    );
    final coarsePaint = Paint()
      ..color = color
      ..strokeWidth = strokeWidth;
    final finePaint = Paint()
      ..color = color.withValues(alpha: color.a * fineOpacity)
      ..strokeWidth = strokeWidth;

    final first = (start / spacing).ceil();
    final last = (end / spacing).floor();
    for (var i = first; i <= last; i++) {
      final isCoarse = i.isEven;
      if (!isCoarse && fineOpacity == 0) continue;
      drawLine(i * spacing, isCoarse ? coarsePaint : finePaint);
    }
  }

  void _paintHorizontalLines(Canvas canvas, Color color, double strokeWidth) {
    _forEachLine(
      start: visibleRect.top,
      end: visibleRect.bottom,
      color: color,
      strokeWidth: strokeWidth,
      drawLine: (y, paint) => canvas.drawLine(
        Offset(visibleRect.left, y),
        Offset(visibleRect.right, y),
        paint,
      ),
    );
  }

  void _paintVerticalLines(Canvas canvas, Color color, double strokeWidth) {
    _forEachLine(
      start: visibleRect.left,
      end: visibleRect.right,
      color: color,
      strokeWidth: strokeWidth,
      drawLine: (x, paint) => canvas.drawLine(
        Offset(x, visibleRect.top),
        Offset(x, visibleRect.bottom),
        paint,
      ),
    );
  }

  void _paintDots(Canvas canvas, Color color) {
    final (spacing, fineOpacity) = thinnedSpacing(
      lineHeight: lineHeight,
      screenScale: screenScale,
      minSpacing: minDotSpacing,
    );
    // Same size as the page dots, but always visible
    final diameter = max(lineThickness * 8 / 3, 2 / screenScale);

    final firstX = (visibleRect.left / spacing).ceil();
    final lastX = (visibleRect.right / spacing).floor();
    final firstY = (visibleRect.top / spacing).ceil();
    final lastY = (visibleRect.bottom / spacing).floor();

    final coarseDots = <Offset>[];
    final fineDots = <Offset>[];
    for (var j = firstY; j <= lastY; j++) {
      for (var i = firstX; i <= lastX; i++) {
        final isCoarse = i.isEven && j.isEven;
        (isCoarse ? coarseDots : fineDots).add(
          Offset(i * spacing, j * spacing),
        );
      }
    }

    Paint dotPaint(Color color) => Paint()
      ..color = color
      ..strokeCap = .round
      ..strokeWidth = diameter;
    // Draw all the dots at once if they're all fully opaque
    final allFine = fineOpacity == 1;
    canvas.drawPoints(
      ui.PointMode.points,
      allFine ? [...coarseDots, ...fineDots] : coarseDots,
      dotPaint(color),
    );
    if (!allFine && fineOpacity > 0) {
      canvas.drawPoints(
        ui.PointMode.points,
        fineDots,
        dotPaint(color.withValues(alpha: color.a * fineOpacity)),
      );
    }
  }

  void _paintStaffs(
    Canvas canvas,
    Color color,
    double strokeWidth, {
    required int staffSpaces,
  }) {
    // Staff lines that are too close together are just noise
    if (lineHeight * screenScale < minLineSpacing / 2) return;

    final staffHeight = lineHeight * staffSpaces;
    final staffSpacing = lineHeight * 3;
    final period = (staffHeight + staffSpacing).toDouble();
    // Same alignment as on a page: the first staff starts 2 lines down
    final offset = (staffSpacing - lineHeight).toDouble();

    final paint = Paint()
      ..color = color
      ..strokeWidth = strokeWidth;
    final firstStaff = ((visibleRect.top - offset - staffHeight) / period)
        .ceil();
    final lastStaff = ((visibleRect.bottom - offset) / period).floor();
    for (var staff = firstStaff; staff <= lastStaff; staff++) {
      final topOfStaff = offset + staff * period;
      for (var line = 0; line <= staffSpaces; line++) {
        final y = topOfStaff + line * lineHeight;
        canvas.drawLine(
          Offset(visibleRect.left, y),
          Offset(visibleRect.right, y),
          paint,
        );
      }
    }
  }

  @override
  bool shouldRepaint(InfiniteBackgroundPainter oldDelegate) =>
      oldDelegate.visibleRect != visibleRect ||
      oldDelegate.screenScale != screenScale ||
      oldDelegate.invert != invert ||
      oldDelegate.backgroundColor != backgroundColor ||
      oldDelegate.backgroundPattern != backgroundPattern ||
      oldDelegate.lineHeight != lineHeight ||
      oldDelegate.lineThickness != lineThickness ||
      oldDelegate.primaryColor != primaryColor ||
      oldDelegate.secondaryColor != secondaryColor;
}
