import 'dart:math';

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:logging/logging.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:saber/components/canvas/_stroke.dart';
import 'package:saber/components/canvas/image/editor_image.dart';
import 'package:saber/components/canvas/image/math_editor_image.dart';
import 'package:saber/components/math/math_conversion.dart';
import 'package:saber/components/theming/adaptive_alert_dialog.dart';
import 'package:saber/data/editor/editor_core_info.dart';
import 'package:saber/data/editor/page.dart';
import 'package:saber/data/math/math_lines.dart';
import 'package:saber/data/math/selection_rasterizer.dart';
import 'package:saber/i18n/strings.g.dart';

/// How handwritten math appears in an exported PDF.
enum PdfMath {
  /// As written.
  handwriting,

  /// As typeset equations, in place of the handwriting.
  typeset,

  /// As written, with its LaTeX as invisible text to search and copy.
  hiddenLatex,
}

/// Some math on a page, and its LaTeX.
typedef PageLatex = ({Rect bounds, String latex});

/// Puts the LaTeX of a note's math in its PDF: the calculations and
/// definitions that Answers has read ([MathNoteLines]), and equations
/// ([MathEditorImage]). The note itself isn't changed.
abstract final class MathPdfExport {
  static final log = Logger('MathPdfExport');

  /// Whether [coreInfo] has math whose LaTeX is known.
  static bool hasMath(EditorCoreInfo coreInfo) =>
      coreInfo.pages.any((page) => latexOn(page).isNotEmpty);

  /// Asks how math should appear in the PDF of [coreInfo].
  /// Returns [PdfMath.handwriting] without asking if it has no math,
  /// or null if the user cancelled.
  static Future<PdfMath?> ask(
    BuildContext context,
    EditorCoreInfo coreInfo,
  ) async {
    if (!hasMath(coreInfo)) return .handwriting;
    return showDialog<PdfMath>(
      context: context,
      builder: (context) => AdaptiveAlertDialog(
        title: Text(t.math.pdf.title),
        content: Column(
          mainAxisSize: .min,
          children: [
            for (final option in PdfMath.values)
              ListTile(
                title: Text(switch (option) {
                  .handwriting => t.math.pdf.handwriting,
                  .typeset => t.math.pdf.typeset,
                  .hiddenLatex => t.math.pdf.hiddenLatex,
                }),
                subtitle: Text(switch (option) {
                  .handwriting => t.math.pdf.handwritingDescription,
                  .typeset => t.math.pdf.typesetDescription,
                  .hiddenLatex => t.math.pdf.hiddenLatexDescription,
                }),
                onTap: () => Navigator.pop(context, option),
              ),
          ],
        ),
        actions: [
          CupertinoDialogAction(
            onPressed: () => Navigator.pop(context),
            child: Text(MaterialLocalizations.of(context).cancelButtonLabel),
          ),
        ],
      ),
    );
  }

  /// The lines of [page] that are still all there.
  static Iterable<MathNoteLine> _lines(EditorPage page) {
    if (!MathNoteLines.hasLines(page)) return const [];
    final strokes = Set<Stroke>.identity()..addAll(page.strokes);
    return MathNoteLines.of(page).where(
      (line) =>
          line.active &&
          line.strokes.isNotEmpty &&
          line.strokes.every(strokes.contains),
    );
  }

  /// The LaTeX of [line], with the answer the app wrote after it.
  @visibleForTesting
  static String latexOf(MathNoteLine line) {
    final shown = line.shown;
    if (shown == null || line.answer.isEmpty) return line.latex;
    // `12\times4=` gets `48`; a solved `2x+3=7` gets `x = 2`
    if (line.latex.trimRight().endsWith('=')) return '${line.latex}$shown';
    return '${line.latex}\\qquad $shown';
  }

  /// The math on [page] and where it is.
  static List<PageLatex> latexOn(EditorPage page) => [
    for (final line in _lines(page))
      (
        bounds: SelectionRasterizer.bounds([...line.strokes, ...line.answer]),
        latex: latexOf(line),
      ),
    for (final image in page.images.whereType<MathEditorImage>())
      if (image.latex.trim().isNotEmpty)
        (bounds: image.dstRect, latex: image.latex),
  ];

  /// Invisible text with the LaTeX of the math on [page], each over the
  /// math it belongs to, for a [pw.Stack] the size of the PDF page.
  /// The page shows [region] of [page] (all of it by default) at [scale].
  static List<pw.Widget> invisibleLatex(
    EditorPage page, {
    Rect? region,
    double scale = 1,
  }) {
    final origin = region?.topLeft ?? Offset.zero;
    return [
      for (final (:bounds, :latex) in latexOn(page))
        if (region == null || region.overlaps(bounds))
          pw.Positioned(
            left: (bounds.left - origin.dx) * scale,
            top: (bounds.top - origin.dy) * scale,
            child: pw.SizedBox(
              width: max(bounds.width, 1.0) * scale,
              height: max(bounds.height, 1.0) * scale,
              child: pw.FittedBox(
                fit: .fill,
                child: pw.Text(
                  // The PDF's built-in font only has these characters
                  latex.replaceAll(RegExp(r'[^\x20-\x7E]'), ' '),
                  style: const pw.TextStyle(
                    renderingMode: PdfTextRenderingMode.invisible,
                  ),
                ),
              ),
            ),
          ),
    ];
  }

  /// A copy of [coreInfo] where the math Answers has read is typeset.
  /// Math that can't be typeset stays handwritten.
  static Future<EditorCoreInfo> typeset(EditorCoreInfo coreInfo) async {
    // Ids that can't clash with the note's images
    var nextId = -1;
    final pages = <EditorPage>[];
    for (final (pageIndex, page) in coreInfo.pages.indexed) {
      final lines = _lines(page).toList();
      if (lines.isEmpty) {
        pages.add(page);
        continue;
      }
      final removed = Set<Stroke>.identity();
      final equations = <EditorImage>[];
      for (final line in lines) {
        final latex = latexOf(line);
        final color = line.strokes.first.color;
        final RenderedEquation rendered;
        try {
          rendered = await MathConversion.renderEquation(latex, color);
        } catch (e, st) {
          log.warning('Failed to typeset $latex', e, st);
          continue;
        }
        removed
          ..addAll(line.strokes)
          ..addAll(line.answer);
        equations.add(
          MathEditorImage(
            id: nextId--,
            assetCache: coreInfo.assetCache,
            imageProvider: MemoryImage(rendered.png),
            latex: latex,
            color: color,
            pageIndex: pageIndex,
            pageSize: page.size,
            onMoveImage: null,
            onDeleteImage: null,
            onMiscChange: null,
            // Not selected when drawn
            newImage: false,
            dstRect: MathConversion.placeEquation(
              inkBounds: SelectionRasterizer.bounds(line.strokes),
              equationSize: rendered.size,
              pageSize: coreInfo.isInfinite ? .infinite : page.size,
              below: false,
            ),
            srcRect: Offset.zero & rendered.pixelSize,
            naturalSize: rendered.pixelSize,
          ),
        );
      }
      pages.add(
        page.copyWith(
          strokes: [
            for (final stroke in page.strokes)
              if (!removed.contains(stroke)) stroke,
          ],
          images: [...page.images, ...equations],
        ),
      );
    }
    return coreInfo.copyWith(pages: pages);
  }
}
