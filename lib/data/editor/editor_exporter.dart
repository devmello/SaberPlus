import 'dart:async';
import 'dart:io';
import 'dart:math';
import 'dart:ui' as ui;

import 'package:flutter_quill/flutter_quill.dart';
import 'package:image/image.dart' as im;
import 'package:material_ui/material_ui.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:pool/pool.dart';
import 'package:saber/components/canvas/_circle_stroke.dart';
import 'package:saber/components/canvas/_rectangle_stroke.dart';
import 'package:saber/components/canvas/_stroke.dart';
import 'package:saber/components/canvas/canvas_preview.dart';
import 'package:saber/components/canvas/infinite_canvas.dart';
import 'package:saber/components/canvas/inner_canvas.dart';
import 'package:saber/components/math/math_pdf_export.dart';
import 'package:saber/data/editor/editor_core_info.dart';
import 'package:saber/data/editor/infinite_canvas_geometry.dart';
import 'package:saber/data/is_this_a_test.dart';
import 'package:screenshot/screenshot.dart';

abstract class EditorExporter {
  /// Most* strokes can be drawn to the PDF canvas as vector graphics.
  /// This function returns true if [stroke] is one of those strokes.
  ///
  /// Strokes that can't be drawn as vector graphics include:
  /// - Highlighter strokes, because PDFs don't support transparency
  /// - Pencil strokes, which need a special shader to look correct
  static bool shouldRasterizeStroke(Stroke stroke) {
    return stroke.toolId == .highlighter || stroke.toolId == .pencil;
  }

  /// The largest width or height of a PDF page, in points.
  static const _maxPdfPageSize = 14400.0;

  /// The largest width or height of a screenshot of an infinite canvas,
  /// in physical pixels, to avoid running out of memory.
  static const maxInfiniteCanvasRasterSize = 4096.0;

  /// [math] says how handwritten math appears, see [PdfMath].
  static Future<pw.Document> generatePdf(
    EditorCoreInfo coreInfo,
    BuildContext context, {
    PdfMath math = .handwriting,
  }) async {
    if (math == .typeset) coreInfo = await MathPdfExport.typeset(coreInfo);
    final hiddenLatex = math == .hiddenLatex;
    if (coreInfo.isInfinite) {
      return _generateInfiniteCanvasPdf(coreInfo, hiddenLatex: hiddenLatex);
    }

    if (coreInfo.pages.isNotEmpty && coreInfo.pages.last.isEmpty) {
      // don't export the empty last page
      coreInfo = coreInfo.copyWith(
        pages: coreInfo.pages.toList()..removeLast(),
      );
    }

    final pdf = pw.Document();

    // screenshot each page
    final pool = Pool((Platform.numberOfProcessors ~/ 2).clamp(1, 4));
    final pageScreenshots = await Future.wait(
      List.generate(
        coreInfo.pages.length,
        (pageIndex) => pool.withResource(
          () async => _toPdfImage(
            await screenshotPage(coreInfo: coreInfo, pageIndex: pageIndex),
          ),
        ),
      ),
    );
    final backgroundColor = _pdfBackgroundColor(coreInfo);

    for (int pageIndex = 0; pageIndex < pageScreenshots.length; ++pageIndex) {
      final page = coreInfo.pages[pageIndex];
      final pageSize = page.size;
      pdf.addPage(
        pw.Page(
          pageFormat: PdfPageFormat(pageSize.width, pageSize.height),
          build: (pw.Context context) {
            return pw.SizedBox(
              width: pageSize.width,
              height: pageSize.height,
              child: pw.Stack(
                children: [
                  pw.CustomPaint(
                    foregroundPainter:
                        (PdfGraphics pdfGraphics, PdfPoint size) {
                          _drawVectorStrokes(
                            pdfGraphics,
                            page.strokes,
                            pageHeight: pageSize.height,
                            backgroundColor: backgroundColor,
                          );
                        },
                    child: pw.Image(
                      pw.ImageImage(pageScreenshots[pageIndex]),
                      width: pageSize.width,
                      height: pageSize.height,
                    ),
                  ),
                  if (hiddenLatex) ...MathPdfExport.invisibleLatex(page),
                ],
              ),
            );
          },
        ),
      );
    }

    return pdf;
  }

  /// Exports all of the content of an infinite canvas as one PDF page.
  static Future<pw.Document> _generateInfiniteCanvasPdf(
    EditorCoreInfo coreInfo, {
    required bool hiddenLatex,
  }) async {
    final page = coreInfo.pages.first;
    final region = InfiniteCanvasGeometry.exportRegion(
      page,
      lineHeight: coreInfo.lineHeight,
    );
    // Canvas units are points, unless the content is too big for a PDF page
    final scale = min(1.0, _maxPdfPageSize / region.longestSide);
    final pageSize = region.size * scale;

    final screenshot = await _toPdfImage(
      await screenshotInfiniteCanvas(
        coreInfo: coreInfo,
        region: region,
        pixelRatio: min(2.0, maxInfiniteCanvasRasterSize / region.longestSide),
      ),
    );
    final backgroundColor = _pdfBackgroundColor(coreInfo);

    return pw.Document()..addPage(
      pw.Page(
        pageFormat: PdfPageFormat(pageSize.width, pageSize.height),
        build: (pw.Context context) {
          final content = pw.SizedBox(
            width: pageSize.width,
            height: pageSize.height,
            child: pw.CustomPaint(
              foregroundPainter: (PdfGraphics pdfGraphics, PdfPoint size) {
                // [_drawVectorStrokes] flips the y axis using the height of
                // the strokes' page, so map that onto the exported region.
                final strokesPageHeight = page.size.height;
                pdfGraphics
                  ..saveContext()
                  ..setTransform(
                    Matrix4.translationValues(
                      -region.left * scale,
                      pageSize.height -
                          (strokesPageHeight - region.top) * scale,
                      0,
                    )..scaleByDouble(scale, scale, 1, 1),
                  );
                _drawVectorStrokes(
                  pdfGraphics,
                  page.strokes,
                  pageHeight: strokesPageHeight,
                  backgroundColor: backgroundColor,
                );
                pdfGraphics.restoreContext();
              },
              child: pw.Image(
                pw.ImageImage(screenshot),
                width: pageSize.width,
                height: pageSize.height,
              ),
            ),
          );
          if (!hiddenLatex) return content;
          return pw.Stack(
            children: [
              content,
              ...MathPdfExport.invisibleLatex(
                page,
                region: region,
                scale: scale,
              ),
            ],
          );
        },
      ),
    );
  }

  static PdfColor _pdfBackgroundColor(EditorCoreInfo coreInfo) =>
      PdfColor.fromInt(
        coreInfo.backgroundColor?.toARGB32() ??
            InnerCanvas.defaultBackgroundColor.toARGB32(),
      ).flatten();

  /// Draws the [strokes] that aren't in the screenshots
  /// (see [shouldRasterizeStroke]) as vector graphics.
  ///
  /// The y axis is flipped using [pageHeight] since PDFs start at the bottom.
  static void _drawVectorStrokes(
    PdfGraphics pdfGraphics,
    Iterable<Stroke> strokes, {
    required double pageHeight,
    required PdfColor backgroundColor,
  }) {
    for (final stroke in strokes) {
      if (shouldRasterizeStroke(stroke)) continue;

      final strokeColor = PdfColor.fromInt(stroke.color.toARGB32())
          .flatten(background: backgroundColor);

      /// Whether we need to fill the shape, or draw its stroke
      final bool shouldFillShape;
      if (stroke is CircleStroke) {
        shouldFillShape = false;
        pdfGraphics.drawEllipse(
          stroke.center.dx,
          pageHeight - stroke.center.dy,
          stroke.radius,
          stroke.radius,
          clockwise: false,
        );
      } else if (stroke is RectangleStroke) {
        shouldFillShape = false;
        final strokeSize = stroke.options.size;
        pdfGraphics.drawRRect(
          stroke.rect.left,
          pageHeight - stroke.rect.bottom,
          stroke.rect.width,
          stroke.rect.height,
          strokeSize / 4,
          strokeSize / 4,
        );
      } else {
        shouldFillShape = true;
        pdfGraphics.drawShape(stroke.toSvgPath());
      }

      if (shouldFillShape) {
        // fill
        pdfGraphics.setFillColor(strokeColor);
        pdfGraphics.fillPath();
      } else {
        // stroke
        pdfGraphics.setStrokeColor(strokeColor);
        pdfGraphics.setLineWidth(stroke.options.size);
        pdfGraphics.strokePath();
      }
    }
  }

  /// Converts [uiImage] to an image that can be put in a PDF,
  /// and disposes [uiImage].
  static Future<im.Image> _toPdfImage(ui.Image uiImage) async {
    final byteData = await uiImage.toByteData(
      format: ui.ImageByteFormat.rawRgba,
    );
    assert(byteData != null, 'Judging by the code, this should never be null.');
    final imImage = im.Image.fromBytes(
      width: uiImage.width,
      height: uiImage.height,
      bytes: byteData!.buffer,
      order: im.ChannelOrder.rgba,
    );
    uiImage.dispose();
    return imImage;
  }

  /// Returns a screenshot of the page at [pageIndex] in [coreInfo].
  ///
  /// Note that screenshots do not include most* strokes
  /// because they're added separately to the PDF as vector graphics.
  /// See [shouldRasterizeStroke] for more details, or set
  /// [rasterizeAllStrokes] to true to include all strokes in the screenshot.
  ///
  /// You must dispose this image when you're done.
  static Future<ui.Image> screenshotPage({
    required EditorCoreInfo coreInfo,
    required int pageIndex,
    bool rasterizeAllStrokes = false,
    Size? targetSize,
    double? cropHeight,
    double pixelRatio = 2,
  }) async {
    final page = coreInfo.pages[pageIndex].cloneForRasterization(
      rasterizeAllStrokes: rasterizeAllStrokes,
    );

    final imagesToLoad = [
      ?page.backgroundImage,
      ...page.images,
    ].where((image) => !image.loadedIn).toList(growable: false);
    await Future.wait(imagesToLoad.map((image) => image.loadIn()))
        .timeout(const Duration(seconds: 10), onTimeout: () => const []);

    try {
      targetSize ??= page.size;
      coreInfo = coreInfo.copyWith(
        pages: [for (var i = 0; i < coreInfo.pages.length; ++i) page],
      );
      return await ScreenshotController.widgetToUiImage(
        EditorExporterTheme(
          targetSize: targetSize,
          child: CanvasPreview(
            pageIndex: pageIndex,
            height: cropHeight,
            coreInfo: coreInfo,
          ),
        ),
        pixelRatio: pixelRatio,
        targetSize: targetSize,
        delay: isThisATest ? .zero : const Duration(milliseconds: 200),
      );
    } finally {
      for (final image in imagesToLoad) unawaited(image.loadOut());
      page.disposeClonedData();
    }
  }

  /// Returns a screenshot of [region] (in canvas units)
  /// of the infinite canvas in [coreInfo].
  ///
  /// The screenshot is [targetWidth] logical pixels wide,
  /// or one logical pixel per canvas unit by default.
  ///
  /// Like [screenshotPage], this leaves out most* strokes
  /// unless [rasterizeAllStrokes] is true.
  ///
  /// You must dispose this image when you're done.
  static Future<ui.Image> screenshotInfiniteCanvas({
    required EditorCoreInfo coreInfo,
    required Rect region,
    bool rasterizeAllStrokes = false,
    double? targetWidth,
    double pixelRatio = 2,
  }) async {
    assert(coreInfo.isInfinite);
    final page = coreInfo.pages.first.cloneForRasterization(
      rasterizeAllStrokes: rasterizeAllStrokes,
    );

    final imagesToLoad = page.images
        .where((image) => !image.loadedIn && image.dstRect.overlaps(region))
        .toList(growable: false);
    await Future.wait(imagesToLoad.map((image) => image.loadIn()))
        .timeout(const Duration(seconds: 10), onTimeout: () => const []);

    try {
      final scale = (targetWidth ?? region.width) / region.width;
      final targetSize = region.size * scale;
      return await ScreenshotController.widgetToUiImage(
        EditorExporterTheme(
          targetSize: targetSize,
          child: InfiniteCanvasRegion(
            coreInfo: coreInfo.copyWith(pages: [page]),
            region: region,
            screenScale: scale * pixelRatio,
          ),
        ),
        pixelRatio: pixelRatio,
        targetSize: targetSize,
        delay: isThisATest ? .zero : const Duration(milliseconds: 200),
      );
    } finally {
      for (final image in imagesToLoad) unawaited(image.loadOut());
      page.disposeClonedData();
    }
  }
}

/// Applies a consistent theme to its [child] so that exports
/// look the same regardless of the user's current theme or device.
class EditorExporterTheme extends StatelessWidget {
  const new({super.key, required this.targetSize, required this.child});

  final Size targetSize;
  final Widget child;

  static final theme = ThemeData(
    brightness: .light,
    colorScheme: const ColorScheme.light(
      primary: Colors.blue,
      secondary: Colors.red,
    ),
  );

  @override
  Widget build(BuildContext context) {
    return MediaQuery(
      data: MediaQueryData(size: targetSize),
      child: Localizations(
        // needed to avoid errors with Quill, but not actually used
        locale: const Locale('en', 'US'),
        delegates: const [
          ...GlobalMaterialLocalizations.delegates,
          FlutterQuillLocalizations.delegate,
        ],
        child: Theme(
          data: theme,
          child: DefaultTextStyle(
            style: theme.textTheme.bodyMedium!,
            child: SizedBox(
              width: targetSize.width,
              height: targetSize.height,
              child: FittedBox(
                fit: BoxFit.cover,
                alignment: Alignment.topLeft,
                child: child,
              ),
            ),
          ),
        ),
      ),
    );
  }
}
