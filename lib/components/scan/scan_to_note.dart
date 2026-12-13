import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:logging/logging.dart';
import 'package:material_ui/material_ui.dart';
import 'package:saber/components/canvas/image/editor_image.dart';
import 'package:saber/components/handwriting/handwriting_dialogs.dart';
import 'package:saber/data/editor/editor_history.dart';
import 'package:saber/data/editor/infinite_canvas_geometry.dart';
import 'package:saber/data/editor/page.dart';
import 'package:saber/data/scan/image_text.dart';
import 'package:saber/data/scan/scan_backend.dart';
import 'package:saber/i18n/strings.g.dart';
import 'package:saber/pages/editor/editor.dart';

/// A scanned page, ready to be added to a note.
@visibleForTesting
class const ScannedPage({
  required final Uint8List bytes,
  required final Size size,
  required final String? text,
});

/// The "Scan" action: scans paper pages and adds them to the note.
///
/// Like an imported PDF, each scan becomes a new page at the end of the
/// note, with the scan as its background, so it can be written on.
/// On an infinite canvas, the scans are added as images where the user is
/// looking, in a column.
///
/// The text on each page is found right away and saved with the image
/// (see [ImageText]).
abstract final class ScanToNote {
  static final log = Logger('ScanToNote');

  /// Whether this device can scan.
  static bool get isAvailable => ScanBackend.scanner.isAvailable;

  /// Scans pages and adds them to the note, as one undo step.
  /// Returns whether any were added.
  static Future<bool> scan(EditorState editor) async {
    if (editor.coreInfo.readOnly) return false;
    final context = editor.context;

    final List<String> paths;
    try {
      paths = await ScanBackend.scanner.scanPages();
    } on ScanException catch (e) {
      log.warning('Scanning failed', e);
      if (context.mounted) {
        _showSnackBar(
          context,
          e.kind == .unavailable ? t.scan.unavailable : t.scan.failed,
        );
      }
      return false;
    }
    if (paths.isEmpty || !context.mounted) return false;

    final outcome = await runWithProgress(
      context,
      message: t.scan.recognizing,
      task: (onProgress) => loadPages(paths, onProgress: onProgress),
    );
    unawaited(_deleteFiles(paths));
    final List<ScannedPage> pages;
    switch (outcome) {
      case TaskSucceeded(:final value):
        pages = value;
      case TaskFailed(:final error):
        log.warning('Failed to read the scanned pages', error);
        if (context.mounted) _showSnackBar(context, t.scan.failed);
        return false;
      case TaskCancelled():
        return false;
    }
    if (!editor.mounted || editor.coreInfo.readOnly) return false;

    if (editor.coreInfo.isInfinite) {
      addToCanvas(editor, pages);
    } else {
      addPages(editor, pages);
      if (context.mounted) {
        _showSnackBar(context, t.scan.addedPages(n: pages.length));
      }
    }
    return true;
  }

  /// Reads the scans at [paths] and finds their text.
  /// The text is null if it couldn't be found.
  @visibleForTesting
  static Future<List<ScannedPage>> loadPages(
    List<String> paths, {
    ValueChanged<double?>? onProgress,
  }) async {
    final pages = <ScannedPage>[];
    for (final (i, path) in paths.indexed) {
      onProgress?.call(i / paths.length);
      final bytes = await File(path).readAsBytes();
      String? text;
      if (ImageText.canRecognize) {
        try {
          // The original scan, before it's scaled down for the note
          text = ImageText.normalize(
            await ScanBackend.textRecognizer.recognizeFile(path),
          );
        } catch (e, st) {
          log.warning('Failed to find the text in a scanned page', e, st);
        }
      }
      pages.add(
        ScannedPage(bytes: bytes, size: await _sizeOf(bytes), text: text),
      );
    }
    onProgress?.call(1);
    return pages;
  }

  /// Adds [scans] as new pages at the end of the note.
  @visibleForTesting
  static void addPages(EditorState editor, List<ScannedPage> scans) {
    final coreInfo = editor.coreInfo;
    // Like an imported PDF, before the empty page at the end
    final startIndex = coreInfo.pages.isNotEmpty && coreInfo.pages.last.isEmpty
        ? coreInfo.pages.length - 1
        : coreInfo.pages.length;
    final pages = <EditorPage>[];
    for (final (i, scan) in scans.indexed) {
      final pageSize = EditorPage.normalizePageSize(
        scan.size.width,
        scan.size.height,
      );
      pages.add(
        EditorPage(
          size: pageSize,
          backgroundImage: _newImage(
            editor,
            scan,
            pageIndex: startIndex + i,
            pageSize: pageSize,
            dstRect: .zero,
          ),
        ),
      );
    }

    final change = HistoricMultiplePageInsert(
      pageIndex: startIndex,
      pages: pages,
    );
    editor.history.recordChange(change);
    editor.undo(change.reverse()); // inserts the pages, redraws and saves
    // The new pages, and the page after them which has moved
    for (var i = startIndex; i < coreInfo.pages.length; i++) {
      editor.listenToQuillChanges(coreInfo.pages[i].quill, i);
    }
  }

  /// Adds [scans] to an infinite canvas, centered where the user is
  /// looking, one below the other.
  @visibleForTesting
  static void addToCanvas(EditorState editor, List<ScannedPage> scans) {
    final center = editor.currentInfiniteViewport?.center ?? Offset.zero;
    const gap = InfiniteCanvasGeometry.contentPadding;
    final images = <EditorImage>[];
    double? top;
    for (final scan in scans) {
      // The same size as a page
      final size = EditorPage.normalizePageSize(
        scan.size.width,
        scan.size.height,
      );
      top ??= center.dy - size.height / 2;
      images.add(
        _newImage(
          editor,
          scan,
          pageIndex: 0,
          pageSize: size,
          dstRect: Offset(center.dx - size.width / 2, top) & size,
        ),
      );
      top += size.height + gap;
    }

    final change = HistoricAdd(strokes: const [], images: images);
    editor.history.recordChange(change);
    editor.undo(change.reverse()); // adds the images, redraws and saves
  }

  static PngEditorImage _newImage(
    EditorState editor,
    ScannedPage scan, {
    required int pageIndex,
    required Size pageSize,
    required Rect dstRect,
  }) => PngEditorImage(
    id: editor.coreInfo.nextImageId++,
    assetCache: editor.coreInfo.assetCache,
    extension: '.jpg',
    imageProvider: MemoryImage(scan.bytes),
    pageIndex: pageIndex,
    pageSize: pageSize,
    dstRect: dstRect,
    onMoveImage: editor.onMoveImage,
    onDeleteImage: editor.onDeleteImage,
    onMiscChange: editor.autosaveAfterDelay,
  )..ocr = scan.text;

  /// The size of an encoded image in pixels, without decoding it.
  static Future<Size> _sizeOf(Uint8List bytes) async {
    final buffer = await ui.ImmutableBuffer.fromUint8List(bytes);
    try {
      final descriptor = await ui.ImageDescriptor.encoded(buffer);
      try {
        return Size(descriptor.width.toDouble(), descriptor.height.toDouble());
      } finally {
        descriptor.dispose();
      }
    } finally {
      buffer.dispose();
    }
  }

  /// Deletes the scanner's copies of the pages, now that they're in the note.
  static Future<void> _deleteFiles(List<String> paths) async {
    for (final path in paths) {
      try {
        await File(path).delete();
      } on FileSystemException catch (e) {
        log.fine('Failed to delete $path', e);
      }
    }
  }

  static void _showSnackBar(BuildContext context, String message) {
    ScaffoldMessenger.maybeOf(context)
        ?.showSnackBar(SnackBar(content: Text(message)));
  }
}
