import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:saber/components/canvas/_asset_cache.dart';
import 'package:saber/components/canvas/image/editor_image.dart';
import 'package:saber/components/canvas/invert_widget.dart';
import 'package:saber/data/tables/table_data.dart';
import 'package:sbn/font_fallbacks.dart';

/// A table of typed text on a page.
///
/// It's saved as an ordinary PNG image entry plus one extra key,
/// [tableKey] (see [TableData.toJson]), so older Saber versions show the
/// PNG as a still picture. The PNG also stores the table in a
/// `saber-table` iTXt chunk ([pngKeyword], see `PngTextChunk`), so it can
/// still be edited if an older version re-saves the note without
/// [tableKey].
///
/// The page lays the table out live from [table] with [buildTable],
/// which is also how the PNG is drawn. Like equations, it's drawn in black
/// and inverted in dark mode.
class TableEditorImage extends PngEditorImage {
  new({
    required super.id,
    required super.assetCache,
    required super.imageProvider,
    required this.table,
    required super.pageIndex,
    required super.pageSize,
    super.invertible,
    super.backgroundFit,
    required super.onMoveImage,
    required super.onDeleteImage,
    required super.onMiscChange,
    super.onLoad,
    super.newImage,
    super.dstRect,
    super.srcRect,
    super.naturalSize,
    super.isThumbnail,
  }) : super(extension: '.png');

  /// The JSON key for the table.
  /// This would clash if upstream Saber ever adds an image key `table`.
  static const tableKey = 'table';

  /// The keyword of the PNG's iTXt chunk holding [TableData.encode].
  static const pngKeyword = 'saber-table';

  /// The size of the cells' text when the table is laid out, which is
  /// the size of typed text at the default line height.
  static const fontSize = 28.0;

  static const _color = Colors.black;
  static const _headerColor = Color(0x1F000000);
  static const _borderWidth = 2.0;
  static const _cellPadding = EdgeInsets.symmetric(
    horizontal: fontSize * 0.4,
    vertical: fontSize * 0.2,
  );

  /// Columns fit their text, between these widths. Longer text wraps.
  static const _minColumnWidth = fontSize * 2.5;
  static const _maxColumnWidth = fontSize * 15;

  /// The font of typed text on the page.
  static const _textStyle = TextStyle(
    inherit: false,
    color: _color,
    fontSize: fontSize,
    height: 1.2,
    fontFamily: 'Neucha',
    fontFamilyFallback: saberHandwritingFontFallbacks,
    decoration: .none,
  );

  /// The table's contents. This is the source of truth; the PNG is a
  /// fallback for older versions.
  final TableData table;

  factory fromJson(
    Map<String, dynamic> json, {
    required TableData table,
    required List<Uint8List>? inlineAssets,
    bool isThumbnail = false,
    required String sbnPath,
    required AssetCache assetCache,
  }) {
    final png = PngEditorImage.fromJson(
      json,
      inlineAssets: inlineAssets,
      isThumbnail: isThumbnail,
      sbnPath: sbnPath,
      assetCache: assetCache,
    );
    return TableEditorImage(
      id: png.id,
      assetCache: assetCache,
      imageProvider: png.imageProvider,
      table: table,
      pageIndex: png.pageIndex,
      pageSize: png.pageSize,
      invertible: png.invertible,
      backgroundFit: png.backgroundFit,
      onMoveImage: null,
      onDeleteImage: null,
      onMiscChange: null,
      onLoad: null,
      newImage: false,
      dstRect: png.dstRect,
      srcRect: png.srcRect,
      naturalSize: png.naturalSize,
      isThumbnail: isThumbnail,
    );
  }

  @override
  Map<String, dynamic> toJson(OrderedAssetCache assets) {
    final json = super.toJson(assets);
    assert(!json.containsKey(tableKey));
    json[tableKey] = table.toJson();
    return json;
  }

  /// The table as laid out both on the page and in the PNG,
  /// so that both have the same aspect ratio.
  ///
  /// Columns are always in left-to-right order,
  /// so the table looks the same in every language.
  static Widget buildTable(TableData table) {
    return DefaultTextStyle(
      style: _textStyle,
      child: Directionality(
        textDirection: .ltr,
        child: Table(
          defaultColumnWidth: const MinColumnWidth(
            MaxColumnWidth(
              IntrinsicColumnWidth(),
              FixedColumnWidth(_minColumnWidth),
            ),
            FixedColumnWidth(_maxColumnWidth),
          ),
          border: TableBorder.all(color: _color, width: _borderWidth),
          children: [
            for (var r = 0; r < table.rows; r++)
              TableRow(
                decoration: r == 0 && table.headerRow
                    ? const BoxDecoration(color: _headerColor)
                    : null,
                children: [
                  for (final cell in table.cells[r])
                    Padding(
                      padding: _cellPadding,
                      child: Text(
                        cell,
                        textScaler: .noScaling,
                        style: r == 0 && table.headerRow
                            ? const TextStyle(fontWeight: .bold)
                            : null,
                      ),
                    ),
                ],
              ),
          ],
        ),
      ),
    );
  }

  @override
  Widget buildImageWidget({
    required BuildContext context,
    required BoxFit? overrideBoxFit,
    required bool isBackground,
    required bool invert,
  }) {
    final BoxFit boxFit;
    if (overrideBoxFit != null) {
      boxFit = overrideBoxFit;
    } else if (isBackground) {
      boxFit = backgroundFit;
    } else {
      boxFit = .fill;
    }

    return SizedBox.expand(
      child: FittedBox(
        fit: boxFit,
        child: InvertWidget(invert: invert, child: buildTable(table)),
      ),
    );
  }

  @override
  Future<void> loadIn() async => await super.loadIn();
  @override
  Future<bool> loadOut() async => await super.loadOut();

  @override
  TableEditorImage copy() => TableEditorImage(
    id: id,
    assetCache: assetCache,
    imageProvider: imageProvider,
    table: table,
    pageIndex: pageIndex,
    pageSize: .infinite,
    invertible: invertible,
    backgroundFit: backgroundFit,
    onMoveImage: onMoveImage,
    onDeleteImage: onDeleteImage,
    onMiscChange: onMiscChange,
    onLoad: onLoad,
    newImage: true,
    dstRect: dstRect,
    srcRect: srcRect,
    naturalSize: naturalSize,
    isThumbnail: isThumbnail,
  );
}
