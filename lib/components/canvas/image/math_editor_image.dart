import 'package:fixnum/fixnum.dart';
import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:saber/components/canvas/_asset_cache.dart';
import 'package:saber/components/canvas/image/editor_image.dart';
import 'package:saber/components/canvas/invert_widget.dart';
import 'package:saber/components/math/math_typesetter.dart';

/// An equation on a page.
///
/// It's saved as an ordinary PNG image entry plus two extra keys,
/// [latexKey] and [colorKey], so older Saber versions show the
/// fallback PNG as a plain image. The PNG also stores the LaTeX source in a
/// `saber-latex` iTXt chunk (see `PngTextChunk`), so the equation can be
/// recovered if an older version re-saves the note without these keys.
///
/// The equation is rendered live from [latex], and falls back to the PNG
/// if it can't be typeset.
///
/// See docs/math_to_latex.md.
class MathEditorImage extends PngEditorImage {
  new({
    required super.id,
    required super.assetCache,
    required super.imageProvider,
    required this.latex,
    this.color = defaultColor,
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

  /// The JSON key for the LaTeX source.
  /// This would clash if upstream Saber ever adds an image key `latex`.
  static const latexKey = 'latex';

  /// The JSON key for the ink colour (ARGB int).
  static const colorKey = 'latexColor';

  static const defaultColor = Colors.black;

  /// Padding around the typeset equation, relative to its font size,
  /// so glyphs that overhang their box (e.g. an italic f) aren't clipped.
  static const paddingFactor = 0.2;

  /// The LaTeX source. This is the source of truth; the PNG is a fallback.
  final String latex;

  /// The ink colour of the equation.
  final Color color;

  late final _canTypeset = MathTypesetter.validate(latex) == null;

  factory fromJson(
    Map<String, dynamic> json, {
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
    return MathEditorImage(
      id: png.id,
      assetCache: assetCache,
      imageProvider: png.imageProvider,
      latex: json[latexKey] as String,
      color: switch (json[colorKey]) {
        final int value => Color(value),
        final Int64 value => Color(value.toInt()),
        _ => defaultColor,
      },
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
    assert(!json.containsKey(latexKey) && !json.containsKey(colorKey));
    json[latexKey] = latex;
    json[colorKey] = color.toARGB32();
    return json;
  }

  /// The equation as laid out both on the page and in the fallback PNG,
  /// so that both have the same aspect ratio.
  static Widget buildEquation({
    required String latex,
    required Color color,
    double fontSize = MathTypesetter.defaultFontSize,
    Widget Function(BuildContext context, String error)? onError,
  }) {
    return Padding(
      padding: EdgeInsets.all(fontSize * paddingFactor),
      child: MathTypesetter(
        latex: latex,
        fontSize: fontSize,
        color: color,
        onError: onError,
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
    Widget fallback() => super.buildImageWidget(
      context: context,
      overrideBoxFit: overrideBoxFit,
      isBackground: isBackground,
      invert: invert,
    );
    if (!_canTypeset) return fallback();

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
        child: InvertWidget(
          invert: invert,
          child: buildEquation(
            latex: latex,
            color: color,
            onError: (context, error) => fallback(),
          ),
        ),
      ),
    );
  }

  @override
  Future<void> loadIn() async => await super.loadIn();
  @override
  Future<bool> loadOut() async => await super.loadOut();

  @override
  MathEditorImage copy() => MathEditorImage(
    id: id,
    assetCache: assetCache,
    imageProvider: imageProvider,
    latex: latex,
    color: color,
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
