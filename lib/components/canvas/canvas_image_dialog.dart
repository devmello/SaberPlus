import 'dart:convert';
import 'dart:typed_data';

import 'package:cupertino_ui/cupertino_ui.dart' show CupertinoIcons;
import 'package:flutter/services.dart' show Clipboard, ClipboardData;
import 'package:flutter_svg/flutter_svg.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';
import 'package:saber/components/canvas/image/editor_image.dart';
import 'package:saber/components/canvas/image/graph_editor_image.dart';
import 'package:saber/components/canvas/image/math_editor_image.dart';
import 'package:saber/components/canvas/image/table_editor_image.dart';
import 'package:saber/components/math/math_conversion.dart';
import 'package:saber/components/math/math_graphs.dart';
import 'package:saber/components/scan/image_text_actions.dart';
import 'package:saber/components/tables/table_editing.dart';
import 'package:saber/components/theming/adaptive_icon.dart';
import 'package:saber/components/theming/adaptive_switch.dart';
import 'package:saber/components/theming/saber_theme.dart';
import 'package:saber/data/file_manager/file_manager.dart';
import 'package:saber/data/prefs.dart';
import 'package:saber/data/scan/image_text.dart';
import 'package:saber/data/tables/table_data.dart';
import 'package:saber/i18n/strings.g.dart';
import 'package:saber/pages/editor/editor.dart';

class CanvasImageDialog extends StatefulWidget {
  const new({
    super.key,
    required this.filePath,
    required this.image,
    required this.redrawImage,
    required this.isBackground,
    required this.toggleAsBackground,
    this.singleRow = false,
    this.editor,
  });

  final String filePath;
  final EditorImage image;
  final VoidCallback redrawImage;

  final bool isBackground;
  final VoidCallback? toggleAsBackground;

  final bool singleRow;

  /// Used to edit equations and open graphs, or null if they can't be
  /// edited here.
  final EditorState? editor;

  @override
  State<CanvasImageDialog> createState() => _CanvasImageDialogState();
}

class _CanvasImageDialogState extends State<CanvasImageDialog> {
  /// The LaTeX of an equation, or of a plain image that used to be one.
  late String? latex = switch (widget.image) {
    final MathEditorImage image => image.latex,
    _ => null,
  };

  /// The table of a table, or of a plain image that used to be one.
  late TableData? table = switch (widget.image) {
    final TableEditorImage image => image.table,
    _ => null,
  };

  @override
  void initState() {
    super.initState();
    if (latex == null) {
      MathConversion.latexOf(widget.image).then((latex) {
        if (mounted && latex != null) setState(() => this.latex = latex);
      });
    }
    if (table == null) {
      TableEditing.tableOf(widget.image).then((table) {
        if (mounted && table != null) setState(() => this.table = table);
      });
    }
  }

  void setInvertible([bool? value]) => setState(() {
    widget.image.invertible = value ?? !widget.image.invertible;
    widget.image.onMiscChange?.call();
    widget.redrawImage();
  });

  @override
  Widget build(BuildContext context) {
    final platform = Theme.of(context).platform;
    final children = <Widget>[
      if (widget.editor != null && widget.image is GraphEditorImage)
        _CanvasImageDialogItem(
          onTap: () {
            Navigator.of(context).pop();
            MathGraphs.openGraph(
              widget.editor!,
              widget.image as GraphEditorImage,
            );
          },
          title: t.math.graph.open,
          child: const Icon(Icons.show_chart),
        ),
      if (widget.editor != null && table != null)
        _CanvasImageDialogItem(
          onTap: () {
            Navigator.of(context).pop();
            TableEditing.editTable(
              widget.editor!,
              widget.image as PngEditorImage,
            );
          },
          title: t.tables.edit,
          child: const Icon(Symbols.table_edit),
        ),
      if (latex != null) ...[
        if (widget.editor != null && widget.image is PngEditorImage)
          _CanvasImageDialogItem(
            onTap: () {
              Navigator.of(context).pop();
              MathConversion.editEquation(
                widget.editor!,
                widget.image as PngEditorImage,
              );
            },
            title: t.math.imageOptions.editEquation,
            child: const Icon(Icons.functions),
          ),
        _CanvasImageDialogItem(
          onTap: () {
            Clipboard.setData(ClipboardData(text: latex!));
            ScaffoldMessenger.maybeOf(context)
                ?.showSnackBar(SnackBar(content: Text(t.math.editor.copied)));
            Navigator.of(context).pop();
          },
          title: t.math.actions.copyLatex,
          child: const Icon(Icons.content_copy),
        ),
      ],
      if (widget.editor != null && ImageText.hasTextActions(widget.image)) ...[
        _CanvasImageDialogItem(
          onTap: () {
            Navigator.of(context).pop();
            ImageTextActions.copyText(widget.editor!, widget.image);
          },
          title: t.scan.copyText,
          child: const Icon(Icons.copy_all),
        ),
        if (!widget.editor!.coreInfo.readOnly)
          _CanvasImageDialogItem(
            onTap: () {
              Navigator.of(context).pop();
              ImageTextActions.insertText(widget.editor!, widget.image);
            },
            title: t.scan.insertText,
            child: const Icon(Icons.text_fields),
          ),
      ],
      MergeSemantics(
        child: _CanvasImageDialogItem(
          onTap: stows.editorAutoInvert.value ? setInvertible : null,
          title: t.editor.imageOptions.invertible,
          child: AdaptiveSwitch(
            value: widget.image.invertible,
            onChanged: stows.editorAutoInvert.value ? setInvertible : null,
            thumbIcon: WidgetStateProperty.all(
              widget.image.invertible
                  ? const Icon(Icons.invert_colors)
                  : const Icon(Icons.invert_colors_off),
            ),
          ),
        ),
      ),
      _CanvasImageDialogItem(
        onTap: () async {
          final filePathSanitized = widget.filePath.replaceAll(
            RegExp(r'[^a-zA-Z\d]'),
            '_',
          );
          final imageFileName =
              'image$filePathSanitized${widget.image.id}${widget.image.extension}';
          final Uint8List bytes;
          switch (widget.image) {
            case final PdfEditorImage image:
              bytes =
                  image.pdfBytes ??
                  await image.pdfFile?.readAsBytes() ??
                  (throw ArgumentError.value(
                    image,
                    'image',
                    'PDF image has no bytes or file',
                  ));
            case final SvgEditorImage image:
              bytes = switch (image.svgLoader) {
                (final SvgStringLoader loader) => utf8.encode(
                  loader.provideSvg(null),
                ),
                (final SvgFileLoader loader) => await loader.file.readAsBytes(),
                (_) => throw ArgumentError.value(
                  image.svgLoader,
                  'svgLoader',
                  'Unknown SVG loader type',
                ),
              };
            case final PngEditorImage image:
              if (image.imageProvider is MemoryImage) {
                bytes = (image.imageProvider as MemoryImage).bytes;
              } else if (image.imageProvider is FileImage) {
                bytes = await (image.imageProvider as FileImage).file
                    .readAsBytes();
              } else {
                throw ArgumentError.value(
                  image.imageProvider,
                  'imageProvider',
                  'Unknown image provider type',
                );
              }
          }
          if (!context.mounted) return;
          FileManager.exportFile(
            imageFileName,
            bytes,
            isImage: true,
            context: context,
          );
          Navigator.of(context).pop();
        },
        title: t.editor.imageOptions.download,
        child: const AdaptiveIcon(
          icon: Icons.download,
          cupertinoIcon: CupertinoIcons.arrow_down_circle_fill,
        ),
      ),
      if (widget.toggleAsBackground != null)
        _CanvasImageDialogItem(
          onTap: () {
            widget.toggleAsBackground?.call();
            Navigator.of(context).pop();
          },
          title: widget.isBackground
              ? t.editor.imageOptions.removeAsBackground
              : t.editor.imageOptions.setAsBackground,
          child: const AdaptiveIcon(
            icon: Icons.wallpaper,
            cupertinoIcon: CupertinoIcons.photo_fill_on_rectangle_fill,
          ),
        ),
      _CanvasImageDialogItem(
        onTap: () {
          widget.image.onDeleteImage?.call(widget.image);
          widget.redrawImage();
          Navigator.of(context).pop();
        },
        title: t.editor.imageOptions.delete,
        child: const AdaptiveIcon(
          icon: Icons.delete,
          cupertinoIcon: CupertinoIcons.trash_fill,
        ),
      ),
    ];

    final gridView = GridView.count(
      crossAxisCount: widget.singleRow ? children.length : 2,
      crossAxisSpacing: 8,
      mainAxisSpacing: 8,
      shrinkWrap: true,
      children: children,
    );
    // issues with intrinsic sizes with each type of dialog
    if (platform.isCupertino) {
      return AspectRatio(
        aspectRatio: widget.singleRow ? children.length / 1 : 2,
        child: gridView,
      );
    } else {
      return SizedBox(width: 250, child: gridView);
    }
  }
}

class _CanvasImageDialogItem extends StatelessWidget {
  const new({required this.onTap, required this.title, required this.child});

  final VoidCallback? onTap;
  final String title;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final colorScheme = ColorScheme.of(context);
    return Material(
      color: colorScheme.primary.withValues(alpha: 0.05),
      borderRadius: const .all(.circular(8)),
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const .symmetric(horizontal: 8, vertical: 16),
          child: Column(
            children: [
              Expanded(child: child),
              Text(title, textAlign: .center),
            ],
          ),
        ),
      ),
    );
  }
}
