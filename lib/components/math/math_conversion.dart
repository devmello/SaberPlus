import 'dart:async';
import 'dart:io';
import 'dart:math';
import 'dart:ui' as ui;

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter/foundation.dart';
import 'package:go_router/go_router.dart';
import 'package:logging/logging.dart';
import 'package:material_ui/material_ui.dart';
import 'package:saber/components/canvas/_stroke.dart';
import 'package:saber/components/canvas/canvas_image.dart';
import 'package:saber/components/canvas/image/editor_image.dart';
import 'package:saber/components/canvas/image/math_editor_image.dart';
import 'package:saber/components/math/math_edit_dialog.dart';
import 'package:saber/components/math/math_typesetter.dart';
import 'package:saber/components/theming/adaptive_alert_dialog.dart';
import 'package:saber/data/editor/editor_history.dart';
import 'package:saber/data/math/math_prefs.dart';
import 'package:saber/data/math/math_recognizer.dart';
import 'package:saber/data/math/png_text_chunk.dart';
import 'package:saber/data/math/selection_rasterizer.dart';
import 'package:saber/data/routes.dart';
import 'package:saber/data/tools/select.dart';
import 'package:saber/i18n/strings.g.dart';
import 'package:saber/pages/editor/editor.dart';
import 'package:saber/pages/home/home.dart';
import 'package:screenshot/screenshot.dart';
import 'package:stow_plain/stow_plain.dart';

/// A typeset equation rendered to its fallback PNG.
class RenderedEquation {
  const new({required this.png, required this.pixelSize, required this.size});

  /// Includes the LaTeX in a `saber-latex` iTXt chunk.
  final Uint8List png;

  /// The size of [png].
  final Size pixelSize;

  /// The size of the typeset equation in logical pixels, including padding.
  final Size size;
}

/// Converts handwriting to equations and edits equations.
///
/// Changes go through the editor's history as a single [HistoricReplace],
/// so each conversion or edit is one undo step.
abstract final class MathConversion {
  static final log = Logger('MathConversion');

  /// The resolution of the fallback PNG relative to the typeset equation.
  static const pixelRatio = 3.0;

  /// The longest side of the fallback PNG.
  static const maxPngSide = 4096;

  /// Converts the handwriting selected with the select tool to an equation.
  ///
  /// [recognizer] overrides the one from settings, for tests.
  static Future<void> convertSelection(
    EditorState editor, {
    @visibleForTesting MathRecognizer? recognizer,
  }) async {
    final context = editor.context;
    final select = Select.currentSelect;
    if (!select.doneSelecting) return;
    final pageIndex = select.selectResult.pageIndex;
    final strokes = SelectionRasterizer.recognizableStrokes(
      select.selectResult.strokes,
    );
    if (strokes.isEmpty) {
      _showSnackBar(context, t.math.errors.noStrokes);
      return;
    }
    final color =
        select.getDominantStrokeColor() ?? MathEditorImage.defaultColor;

    final raster = await SelectionRasterizer.rasterize(strokes);
    final activeRecognizer = recognizer ?? await mathStows.createRecognizer();
    if (!context.mounted) return;
    final input = MathInput(png: raster.png, strokes: strokes);

    final MathRecognition? recognition;
    if (activeRecognizer == null) {
      final typed = await _showNotSetUp(context);
      recognition = typed == null ? null : _typed;
    } else {
      recognition = await _recognize(context, activeRecognizer, input);
    }
    if (recognition == null || !context.mounted) return;

    final edited = await showDialog<String>(
      context: context,
      builder: (_) => MathEditDialog(
        initialLatex: recognition!.latex,
        tokens: recognition.tokens,
        handwriting: raster.png,
        confirmLabel: t.math.editor.insert,
        onRetry: activeRecognizer == null
            ? null
            : () async {
                final retried = await _recognize(
                  context,
                  activeRecognizer,
                  input,
                );
                return retried == null || retried.latex.isEmpty
                    ? null
                    : retried;
              },
      ),
    );
    if (edited == null || !context.mounted) return;

    final inserted = await insertEquation(
      editor,
      latex: edited,
      color: color,
      strokes: strokes,
      pageIndex: pageIndex,
      inkBounds: raster.bounds,
    );
    if (!inserted && context.mounted) {
      _showSnackBar(context, t.math.errors.render);
    }
  }

  /// Typesets [latex] and puts it in place of the handwriting [strokes]
  /// (or below it, see [MathStows.replaceStrokes]), as one undo step.
  ///
  /// [shouldApply] is checked just before the note changes.
  /// Returns false if the equation couldn't be rendered or wasn't applied.
  static Future<bool> insertEquation(
    EditorState editor, {
    required String latex,
    required Color color,
    required List<Stroke> strokes,
    required int pageIndex,
    required Rect inkBounds,
    bool Function()? shouldApply,
  }) async {
    final RenderedEquation rendered;
    try {
      rendered = await renderEquation(latex, color);
    } catch (e, st) {
      log.severe('Failed to render equation', e, st);
      return false;
    }
    final replaceStrokes = await _read(mathStows.replaceStrokes);
    if (!editor.mounted || !(shouldApply?.call() ?? true)) return false;

    final page = editor.coreInfo.pages[pageIndex];
    final equation = _newEquation(
      editor,
      latex: latex,
      color: color,
      rendered: rendered,
      pageIndex: pageIndex,
      pageSize: page.size,
      dstRect: placeEquation(
        inkBounds: inkBounds,
        equationSize: rendered.size,
        pageSize: editor.coreInfo.isInfinite ? .infinite : page.size,
        below: !replaceStrokes,
      ),
    );
    _apply(
      editor,
      HistoricReplace(
        removedStrokes: replaceStrokes ? strokes : const [],
        removedImages: const [],
        addedStrokes: const [],
        addedImages: [equation],
      ),
    );
    return true;
  }

  /// Edits [image]: an equation, or a plain image whose PNG still holds
  /// the LaTeX (see [latexOf]).
  static Future<void> editEquation(
    EditorState editor,
    PngEditorImage image,
  ) async {
    final context = editor.context;
    final latex = await latexOf(image);
    if (latex == null || !context.mounted) return;

    final edited = await showDialog<String>(
      context: context,
      builder: (_) =>
          MathEditDialog(initialLatex: latex, confirmLabel: t.math.editor.save),
    );
    if (edited == null || !context.mounted) return;
    if (image is MathEditorImage && edited == image.latex) return;

    final color = image is MathEditorImage
        ? image.color
        : MathEditorImage.defaultColor;
    final RenderedEquation rendered;
    try {
      rendered = await renderEquation(edited, color);
    } catch (e, st) {
      log.severe('Failed to render equation', e, st);
      if (context.mounted) _showSnackBar(context, t.math.errors.render);
      return;
    }
    if (!context.mounted) return;

    // Keep the position and the size of the text.
    final srcHeight = image.srcRect.height > 0
        ? image.srcRect.height
        : image.naturalSize.height;
    final scale = srcHeight > 0 ? image.dstRect.height / srcHeight : 1.0;
    final replacement = _newEquation(
      editor,
      latex: edited,
      color: color,
      rendered: rendered,
      pageIndex: image.pageIndex,
      pageSize: editor.coreInfo.pages[image.pageIndex].size,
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

  /// The LaTeX of [image]: its source if it's an equation, or the
  /// `saber-latex` chunk of its PNG if an older Saber version re-saved it
  /// as a plain image. Null if there is none.
  static Future<String?> latexOf(EditorImage image) async {
    if (image is MathEditorImage) return image.latex;
    if (image is! PngEditorImage) return null;
    try {
      final bytes = switch (image.imageProvider) {
        final MemoryImage provider => provider.bytes,
        final FileImage provider => await provider.file.readAsBytes(),
        _ => null,
      };
      if (bytes == null) return null;
      return PngTextChunk.read(bytes, PngTextChunk.latexKeyword);
    } on FileSystemException {
      return null;
    }
  }

  /// Typesets [latex] and renders it to a PNG with a transparent
  /// background, embedding the LaTeX in the PNG.
  static Future<RenderedEquation> renderEquation(
    String latex,
    Color color,
  ) async {
    Future<ui.Image> render(double pixelRatio) =>
        ScreenshotController.widgetToUiImage(
          MathEditorImage.buildEquation(latex: latex, color: color),
          pixelRatio: pixelRatio,
          targetSize: const Size(4000, 4000),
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
      if (bytes == null) throw StateError('Failed to encode the equation');
      final pixelSize = Size(image.width.toDouble(), image.height.toDouble());
      return RenderedEquation(
        png: PngTextChunk.write(
          bytes.buffer.asUint8List(),
          PngTextChunk.latexKeyword,
          latex,
        ),
        pixelSize: pixelSize,
        size: pixelSize / ratio,
      );
    } finally {
      image.dispose();
    }
  }

  /// Where to put an equation of [equationSize] (including its padding)
  /// that replaces handwriting with [inkBounds]: the equation's glyphs are
  /// scaled to the ink's height and start where the ink starts, or just
  /// below the ink if [below]. It's kept within the page, unless
  /// [pageSize] is infinite (an infinite canvas).
  @visibleForTesting
  static Rect placeEquation({
    required Rect inkBounds,
    required Size equationSize,
    required Size pageSize,
    required bool below,
  }) {
    const padding =
        MathTypesetter.defaultFontSize * MathEditorImage.paddingFactor;
    final glyphHeight = max(equationSize.height - 2 * padding, 1.0);
    var scale =
        max(inkBounds.height, CanvasImage.minImageSize.toDouble()) /
        glyphHeight;
    if (equationSize.width * scale > pageSize.width) {
      scale = pageSize.width / equationSize.width;
    }
    final size = equationSize * scale;
    final left = inkBounds.left - padding * scale;
    final top = below ? inkBounds.bottom : inkBounds.top - padding * scale;
    if (!pageSize.isFinite) return Offset(left, top) & size;
    return Offset(
          left.clamp(0, max(0, pageSize.width - size.width)),
          top.clamp(0, max(0, pageSize.height - size.height)),
        ) &
        size;
  }

  static MathEditorImage _newEquation(
    EditorState editor, {
    required String latex,
    required Color color,
    required RenderedEquation rendered,
    required int pageIndex,
    required Size pageSize,
    required Rect dstRect,
  }) => MathEditorImage(
    id: editor.coreInfo.nextImageId++,
    assetCache: editor.coreInfo.assetCache,
    imageProvider: MemoryImage(rendered.png),
    latex: latex,
    color: color,
    pageIndex: pageIndex,
    pageSize: pageSize,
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

  /// Stands for "the user will type the LaTeX themselves".
  static const _typed = MathRecognition(latex: '', engine: 'typed');

  /// Recognizes [input], showing progress and errors as Convert math does.
  /// If [recognizer] is null, recognition isn't set up: says so and offers
  /// to type the LaTeX instead.
  ///
  /// Returns the recognition, one with empty LaTeX if the user chose to
  /// type the LaTeX themselves, or null if they cancelled.
  static Future<MathRecognition?> recognizeWithProgress(
    BuildContext context,
    MathRecognizer? recognizer,
    MathInput input,
  ) async {
    if (recognizer == null) {
      return await _showNotSetUp(context) == null ? null : _typed;
    }
    return _recognize(context, recognizer, input);
  }

  /// Recognizes [input], showing progress and errors.
  ///
  /// Returns the recognition, [_typed] if the user chose to type the
  /// LaTeX themselves, or null if they cancelled.
  static Future<MathRecognition?> _recognize(
    BuildContext context,
    MathRecognizer recognizer,
    MathInput input,
  ) async {
    while (true) {
      if (!context.mounted) return null;
      try {
        return await _withProgress(context, recognizer.recognize(input));
      } on MathRecognitionException catch (e) {
        log.info('Math recognition failed: $e');
        if (!context.mounted) return null;
        switch (await _showError(context, e)) {
          case .retry:
            continue;
          case .typeLatex:
            return _typed;
          case .openSettings:
            if (context.mounted) _openSettings(context);
            return null;
          case .cancel || null:
            return null;
        }
      }
    }
  }

  /// Shows a cancellable progress dialog until [future] completes.
  /// Returns null if cancelled.
  static Future<T?> _withProgress<T>(
    BuildContext context,
    Future<T> future,
  ) async {
    final navigator = Navigator.of(context);
    var open = true;
    var cancelled = false;
    unawaited(
      showDialog<void>(
        context: context,
        barrierDismissible: false,
        builder: (context) => AdaptiveAlertDialog(
          title: Text(t.math.recognizing),
          content: const Padding(
            padding: .all(16),
            child: Row(
              mainAxisAlignment: .center,
              children: [CircularProgressIndicator.adaptive()],
            ),
          ),
          actions: [
            CupertinoDialogAction(
              onPressed: () {
                cancelled = true;
                Navigator.of(context).pop();
              },
              child: Text(t.common.cancel),
            ),
          ],
        ),
      ).whenComplete(() => open = false),
    );
    try {
      final result = await future;
      return cancelled ? null : result;
    } catch (_) {
      if (cancelled) return null;
      rethrow;
    } finally {
      if (open && !cancelled) navigator.pop();
    }
  }

  static Future<_ErrorAction?> _showError(
    BuildContext context,
    MathRecognitionException error,
  ) {
    final (message, actions) = switch (error) {
      MathServerUnreachable() => (
        t.math.errors.unreachable(url: mathStows.serverUrl.value),
        [_ErrorAction.retry, _ErrorAction.typeLatex, _ErrorAction.openSettings],
      ),
      MathTimeout() => (
        t.math.errors.timeout,
        [_ErrorAction.retry, _ErrorAction.typeLatex],
      ),
      MathUnauthorized() => (
        t.math.errors.unauthorized,
        [_ErrorAction.openSettings],
      ),
      MathServerError(:final message) => (
        t.math.errors.server(message: message),
        [_ErrorAction.retry],
      ),
      MathBadResponse() => (t.math.errors.badResponse, [_ErrorAction.retry]),
      MathModelError(:final message) => (
        t.math.errors.model(message: message),
        [_ErrorAction.typeLatex, _ErrorAction.openSettings],
      ),
      MathEmptyResult() => (
        t.math.errors.empty,
        [_ErrorAction.retry, _ErrorAction.typeLatex],
      ),
    };
    return showDialog<_ErrorAction>(
      context: context,
      builder: (context) => AdaptiveAlertDialog(
        title: Text(t.math.errors.title),
        content: Text(message),
        actions: [
          for (final action in [...actions, _ErrorAction.cancel])
            CupertinoDialogAction(
              isDefaultAction: action == actions.first,
              onPressed: () => Navigator.of(context).pop(action),
              child: Text(action.label),
            ),
        ],
      ),
    );
  }

  /// Returns an empty string if the user chose to type the LaTeX,
  /// or null otherwise.
  static Future<String?> _showNotSetUp(BuildContext context) async {
    final action = await showDialog<_ErrorAction>(
      context: context,
      builder: (context) => AdaptiveAlertDialog(
        title: Text(t.math.errors.title),
        content: Text(t.math.errors.notSetUp),
        actions: [
          for (final action in const [
            _ErrorAction.openSettings,
            _ErrorAction.typeLatex,
            _ErrorAction.cancel,
          ])
            CupertinoDialogAction(
              onPressed: () => Navigator.of(context).pop(action),
              child: Text(action.label),
            ),
        ],
      ),
    );
    switch (action) {
      case .typeLatex:
        return '';
      case .openSettings:
        if (context.mounted) _openSettings(context);
        return null;
      case .retry || .cancel || null:
        return null;
    }
  }

  static void _openSettings(BuildContext context) =>
      context.push('${RoutePaths.prefixOfHome}/${HomePage.settingsSubpage}');

  static void _showSnackBar(BuildContext context, String message) =>
      ScaffoldMessenger.maybeOf(context)
          ?.showSnackBar(SnackBar(content: Text(message)));

  static Future<T> _read<T>(PlainStow<T> stow) async {
    if (!stow.loaded) await stow.waitUntilRead();
    return stow.value;
  }
}

enum _ErrorAction {
  retry,
  typeLatex,
  openSettings,
  cancel;

  String get label => switch (this) {
    retry => t.math.actions.retry,
    typeLatex => t.math.actions.typeLatex,
    openSettings => t.math.actions.openSettings,
    cancel => t.common.cancel,
  };
}
