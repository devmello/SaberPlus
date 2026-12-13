import 'dart:io';
import 'dart:math';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:logging/logging.dart';
import 'package:material_ui/material_ui.dart';
import 'package:saber/components/canvas/image/editor_image.dart';
import 'package:saber/components/canvas/image/table_editor_image.dart';
import 'package:saber/components/tables/table_edit_dialog.dart';
import 'package:saber/data/editor/editor_history.dart';
import 'package:saber/data/editor/page.dart';
import 'package:saber/data/math/png_text_chunk.dart';
import 'package:saber/data/tables/table_data.dart';
import 'package:saber/data/tools/select.dart';
import 'package:saber/i18n/strings.g.dart';
import 'package:saber/pages/editor/editor.dart';
import 'package:screenshot/screenshot.dart';

/// A table rendered to its PNG.
class RenderedTable {
  const new({required this.png, required this.pixelSize, required this.size});

  /// Includes the table in a `saber-table` iTXt chunk.
  final Uint8List png;

  /// The size of [png].
  final Size pixelSize;

  /// The size of the laid out table in logical pixels.
  final Size size;
}

/// Inserts and edits tables.
///
/// Each insert or edit is one undo step (a [HistoricReplace]).
abstract final class TableEditing {
  static final log = Logger('TableEditing');

  /// The resolution of the PNG relative to the laid out table.
  static const pixelRatio = 3.0;

  /// The longest side of the PNG.
  static const maxPngSide = 4096;

  /// Asks for the size of a new table, lets the user fill it in, and puts
  /// it in the middle of the screen.
  static Future<void> insertTable(EditorState editor) async {
    if (editor.coreInfo.readOnly) return;
    final context = editor.context;
    final blank = await showDialog<TableData>(
      context: context,
      builder: (_) => const TableSizeDialog(),
    );
    if (blank == null || !context.mounted) return;
    final table = await TableEditDialog.open(
      context,
      table: blank,
      confirmLabel: t.tables.editor.insert,
    );
    if (table == null || !context.mounted) return;

    final rendered = await _render(context, table);
    if (rendered == null || !editor.mounted) return;

    final pageIndex = editor.currentPageIndex;
    final page = editor.coreInfo.pages[pageIndex];
    final image = _newTable(
      editor,
      table: table,
      rendered: rendered,
      pageIndex: pageIndex,
      dstRect: placeTable(
        size: rendered.size,
        center: _visibleCenter(editor, page),
        pageSize: editor.coreInfo.isInfinite ? .infinite : page.size,
        content: _contentRects(page, lineHeight: editor.coreInfo.lineHeight),
      ),
    );
    // Images can only be moved with the select tool.
    editor.currentTool = Select.currentSelect;
    _apply(
      editor,
      HistoricReplace(
        removedStrokes: const [],
        removedImages: const [],
        addedStrokes: const [],
        addedImages: [image],
      ),
    );
  }

  /// Edits [image]: a table, or a plain image whose PNG still holds the
  /// table (see [tableOf]).
  static Future<void> editTable(
    EditorState editor,
    PngEditorImage image,
  ) async {
    if (editor.coreInfo.readOnly) return;
    final context = editor.context;
    final table = await tableOf(image);
    if (table == null || !context.mounted) return;

    final edited = await TableEditDialog.open(
      context,
      table: table,
      confirmLabel: t.tables.editor.save,
    );
    if (edited == null || !context.mounted) return;
    if (image is TableEditorImage && edited == image.table) return;

    final rendered = await _render(context, edited);
    if (rendered == null || !editor.mounted) return;

    // Keep the position and the size of the text.
    final srcHeight = image.srcRect.height > 0
        ? image.srcRect.height
        : image.naturalSize.height;
    final scale = srcHeight > 0 ? image.dstRect.height / srcHeight : 1.0;
    final replacement = _newTable(
      editor,
      table: edited,
      rendered: rendered,
      pageIndex: image.pageIndex,
      dstRect: image.dstRect.topLeft & rendered.pixelSize * scale,
    )..invertible = image.invertible;
    _apply(
      editor,
      HistoricReplace(
        removedStrokes: const [],
        removedImages: [image],
        addedStrokes: const [],
        addedImages: [replacement],
      ),
    );
  }

  /// The table of [image]: its own if it's a table, or the one in the
  /// `saber-table` chunk of its PNG if an older Saber version re-saved it
  /// as a plain image. Null if there is none.
  static Future<TableData?> tableOf(EditorImage image) async {
    if (image is TableEditorImage) return image.table;
    // Tables are PNGs, so there's no need to read photos.
    if (image is! PngEditorImage || image.extension != '.png') return null;
    try {
      final bytes = switch (image.imageProvider) {
        final MemoryImage provider => provider.bytes,
        final FileImage provider => await provider.file.readAsBytes(),
        _ => null,
      };
      if (bytes == null) return null;
      final text = PngTextChunk.read(bytes, TableEditorImage.pngKeyword);
      return text == null ? null : TableData.decode(text);
    } on FileSystemException {
      return null;
    }
  }

  /// Lays out [table] and renders it to a PNG with a transparent
  /// background, embedding the table in the PNG.
  static Future<RenderedTable> renderTable(TableData table) async {
    Future<ui.Image> render(double pixelRatio) =>
        ScreenshotController.widgetToUiImage(
          TableEditorImage.buildTable(table),
          pixelRatio: pixelRatio,
          // Only limits the layout: the image is the size of the table.
          targetSize: const Size(20000, 20000),
          delay: Duration.zero,
        );

    var ratio = pixelRatio;
    var image = await render(ratio);
    final longestSide = max(image.width, image.height);
    if (longestSide > maxPngSide) {
      image.dispose();
      ratio *= maxPngSide / longestSide;
      image = await render(ratio);
    }
    try {
      final bytes = await image.toByteData(format: .png);
      if (bytes == null) throw StateError('Failed to encode the table');
      final pixelSize = Size(image.width.toDouble(), image.height.toDouble());
      return RenderedTable(
        png: PngTextChunk.write(
          bytes.buffer.asUint8List(),
          TableEditorImage.pngKeyword,
          table.encode(),
        ),
        pixelSize: pixelSize,
        size: pixelSize / ratio,
      );
    } finally {
      image.dispose();
    }
  }

  /// Where to put a new table of [size] around [center]: scaled down to
  /// fit the page and kept within it, unless [pageSize] is infinite
  /// (an infinite canvas).
  ///
  /// On a page, if that would cover any of [content] (what's already on
  /// the page), the table goes below the lowest content instead, if it
  /// fits there.
  @visibleForTesting
  static Rect placeTable({
    required Size size,
    required Offset center,
    required Size pageSize,
    List<Rect> content = const [],
  }) {
    if (!pageSize.isFinite) {
      return Rect.fromCenter(
        center: center,
        width: size.width,
        height: size.height,
      );
    }
    final scale = min(
      1.0,
      min(pageSize.width / size.width, pageSize.height / size.height),
    );
    final scaled = size * scale;
    final left = (center.dx - scaled.width / 2).clamp(
      0.0,
      pageSize.width - scaled.width,
    );
    final centered =
        Offset(
          left,
          (center.dy - scaled.height / 2).clamp(
            0.0,
            pageSize.height - scaled.height,
          ),
        ) &
        scaled;
    if (!content.any(centered.overlaps)) return centered;

    final below = Offset(left, content.map((r) => r.bottom).reduce(max) + _gap);
    if (below.dy + scaled.height > pageSize.height) return centered;
    return below & scaled;
  }

  /// The space between a new table and the content above it.
  static const _gap = 40.0;

  /// The areas of [page] that have ink, images or typed text.
  static List<Rect> _contentRects(EditorPage page, {required int lineHeight}) {
    return [
      for (final stroke in page.strokes)
        if (!stroke.isEmpty) stroke.lowQualityPath.getBounds(),
      for (final image in page.images) image.dstRect,
      if (!page.quill.controller.document.isEmpty())
        // Like EditorPage.previewHeight, this guesses the text's height
        // from its number of lines.
        Rect.fromLTWH(
          0,
          0,
          page.size.width,
          page.quill.controller.document.toPlainText().split('\n').length *
              lineHeight *
              1.5,
        ),
    ];
  }

  /// The point of [page] in the middle of the editor.
  static Offset _visibleCenter(EditorState editor, EditorPage page) {
    if (editor.currentInfiniteViewport case final viewport?) {
      return viewport.center;
    }
    final pageBox = page.renderBox;
    final editorBox = editor.context.findRenderObject();
    if (pageBox != null &&
        pageBox.attached &&
        editorBox is RenderBox &&
        editorBox.hasSize) {
      return pageBox.globalToLocal(
        editorBox.localToGlobal(editorBox.size.center(.zero)),
      );
    }
    return editor.coreInfo.isInfinite ? Offset.zero : page.size.center(.zero);
  }

  static Future<RenderedTable?> _render(
    BuildContext context,
    TableData table,
  ) async {
    try {
      return await renderTable(table);
    } catch (e, st) {
      log.severe('Failed to render table', e, st);
      if (context.mounted) {
        ScaffoldMessenger.maybeOf(context)
            ?.showSnackBar(SnackBar(content: Text(t.tables.render)));
      }
      return null;
    }
  }

  static TableEditorImage _newTable(
    EditorState editor, {
    required TableData table,
    required RenderedTable rendered,
    required int pageIndex,
    required Rect dstRect,
  }) => TableEditorImage(
    id: editor.coreInfo.nextImageId++,
    assetCache: editor.coreInfo.assetCache,
    imageProvider: MemoryImage(rendered.png),
    table: table,
    pageIndex: pageIndex,
    pageSize: editor.coreInfo.pages[pageIndex].size,
    onMoveImage: editor.onMoveImage,
    onDeleteImage: editor.onDeleteImage,
    onMiscChange: editor.autosaveAfterDelay,
    newImage: true,
    dstRect: dstRect,
    srcRect: Offset.zero & rendered.pixelSize,
    naturalSize: rendered.pixelSize,
  );

  /// Records [change] and applies it.
  /// Applying a change is the same as undoing its reverse.
  static void _apply(EditorState editor, HistoricReplace change) {
    editor.history.recordChange(change);
    editor.undo(change.reverse());
  }
}
