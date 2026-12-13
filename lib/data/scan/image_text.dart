import 'dart:io';
import 'dart:math';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path_provider/path_provider.dart';
import 'package:pdfrx/pdfrx.dart';
import 'package:saber/components/canvas/image/editor_image.dart';
import 'package:saber/components/canvas/image/graph_editor_image.dart';
import 'package:saber/components/canvas/image/math_editor_image.dart';
import 'package:saber/data/handwriting/text_placement.dart';
import 'package:saber/data/scan/scan_backend.dart';

/// Finds the text in the pictures in a note: scans, photos and PDF pages.
///
/// The text is kept on the image as [EditorImage.ocr], which is saved with
/// the note, so it syncs and can be searched.
abstract final class ImageText {
  /// The longest side of a PDF page rendered to find its text, in pixels.
  static const pdfRenderSize = 2000;

  /// Whether text can be found in pictures on this device.
  static bool get canRecognize => ScanBackend.textRecognizer.isAvailable;

  /// Whether [image] is a picture that may have text in it.
  /// Equations and graphs have their LaTeX instead.
  static bool isPicture(EditorImage image) => switch (image) {
    MathEditorImage() || GraphEditorImage() || SvgEditorImage() => false,
    PngEditorImage() || PdfEditorImage() => true,
  };

  /// Whether to offer "Copy text" and "Insert as text" for [image]:
  /// if its text can be found, or was found on another device.
  static bool hasTextActions(EditorImage image) =>
      isPicture(image) && (canRecognize || (image.ocr?.isNotEmpty ?? false));

  /// Finds the text in [image]. This doesn't change [image].
  ///
  /// A PDF page's own text is used if it has any; otherwise the page is
  /// rendered and its text recognized, as for a scanned PDF.
  static Future<String> recognize(EditorImage image) async {
    final text = switch (image) {
      PdfEditorImage() => await _pdfPageText(image),
      PngEditorImage(:final imageProvider) => switch (imageProvider) {
        FileImage(:final file) =>
          await ScanBackend.textRecognizer.recognizeFile(file.path),
        MemoryImage(:final bytes) => await recognizeBytes(bytes),
        _ => throw ArgumentError.value(imageProvider, 'imageProvider'),
      },
      SvgEditorImage() => throw ArgumentError.value(image, 'image'),
    };
    return normalize(text);
  }

  /// Finds the text in an encoded image (e.g. a JPEG or PNG file's bytes).
  static Future<String> recognizeBytes(Uint8List bytes) async {
    final directory = await getTemporaryDirectory();
    final file = File(
      '${directory.path}/saber_text_${DateTime.now().microsecondsSinceEpoch}',
    );
    await file.writeAsBytes(bytes, flush: true);
    try {
      return await ScanBackend.textRecognizer.recognizeFile(file.path);
    } finally {
      try {
        await file.delete();
      } on FileSystemException {
        // it's in the cache folder, so the system will clean it up
      }
    }
  }

  /// Uses `\n` for line breaks and trims the text and each line.
  static String normalize(String text) => text
      .replaceAll('\r\n', '\n')
      .replaceAll('\r', '\n')
      .split('\n')
      .map((line) => line.trim())
      .join('\n')
      .trim();

  static Future<String> _pdfPageText(PdfEditorImage image) async {
    final document = await image.assetCache.pdfDocumentCache.load(
      image.pdfFile?.path ?? 'inline_pdf_${image.id}.pdf',
      pdfBytes: image.pdfBytes,
    );
    final page = await document.pages[image.pdfPage].ensureLoaded();
    final text = (await page.loadStructuredText()).fullText;
    if (text.trim().isNotEmpty || !canRecognize) return text;

    // No text in the PDF itself, e.g. a scanned PDF
    final scale = pdfRenderSize / max(page.width, page.height);
    final rendered = await page.render(
      fullWidth: page.width * scale,
      fullHeight: page.height * scale,
      backgroundColor: 0xffffffff,
    );
    if (rendered == null) return '';
    final ui.Image uiImage;
    try {
      uiImage = await rendered.createImage();
    } finally {
      rendered.dispose();
    }
    try {
      final png = await uiImage.toByteData(format: .png);
      if (png == null) return '';
      return await recognizeBytes(png.buffer.asUint8List());
    } finally {
      uiImage.dispose();
    }
  }

  /// The line of a page's text where [lineCount] lines of text from an
  /// image at [imageRect] go: just below the image, or at the image's top
  /// if they don't fit below it on a page [pageHeight] tall.
  ///
  /// [pageHeight] is null on an infinite canvas, which has no bottom.
  /// See [TextPlacement] for how lines map to heights.
  static int targetLine({
    required Rect imageRect,
    required double? pageHeight,
    required int lineHeight,
    required int lineCount,
  }) {
    const topPadding = TextPlacement.topPadding;
    final below = max(
      0,
      ((imageRect.bottom - topPadding * lineHeight) / lineHeight).ceil(),
    );
    if (pageHeight == null) return below;

    // The text has half a line of padding at the bottom of the page.
    final linesOnPage =
        ((pageHeight - (topPadding + 0.5) * lineHeight) / lineHeight).floor();
    if (below + lineCount <= linesOnPage) return below;
    return TextPlacement.lineIndexAt(imageRect.top, lineHeight: lineHeight);
  }
}
