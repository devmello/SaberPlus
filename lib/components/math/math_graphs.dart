import 'dart:math';

import 'package:logging/logging.dart';
import 'package:material_ui/material_ui.dart';
import 'package:saber/components/canvas/image/graph_3d_editor_image.dart';
import 'package:saber/components/canvas/image/graph_editor_image.dart';
import 'package:saber/components/math/graph_3d_view.dart';
import 'package:saber/components/math/graph_view.dart';
import 'package:saber/components/math/math_conversion.dart';
import 'package:saber/components/math/math_edit_dialog.dart';
import 'package:saber/components/math/math_graph.dart';
import 'package:saber/components/math/math_graph_3d.dart';
import 'package:saber/data/editor/editor_history.dart';
import 'package:saber/data/math/math_prefs.dart';
import 'package:saber/data/math/math_recognizer.dart';
import 'package:saber/data/math/selection_rasterizer.dart';
import 'package:saber/data/tools/select.dart';
import 'package:saber/i18n/strings.g.dart';
import 'package:saber/pages/editor/editor.dart';

/// Graphs handwritten functions such as `y = 2x + 1`, or `z = x^2 - y^2`
/// in 3D, and opens graphs.
///
/// Inserting a graph, or adding a function to one, is one undo step that
/// keeps the handwriting.
abstract final class MathGraphs {
  static final log = Logger('MathGraphs');

  /// The space between handwriting and the graph placed below it.
  static const gap = 16.0;

  /// Graphs the function written in the handwriting selected with the
  /// select tool. If the selection includes a graph, the function is added
  /// to it; otherwise a new graph goes below the handwriting. A function of
  /// two variables gets a 3D graph, which can't be mixed with 2D ones.
  ///
  /// [recognizer] overrides the one from settings, and [variables] the
  /// note's variables, for tests.
  static Future<void> graphSelection(
    EditorState editor, {
    @visibleForTesting MathRecognizer? recognizer,
    @visibleForTesting Map<String, double>? variables,
  }) async {
    final context = editor.context;
    final select = Select.currentSelect;
    if (!select.doneSelecting) return;
    final pageIndex = select.selectResult.pageIndex;
    final strokes = SelectionRasterizer.recognizableStrokes(
      select.selectResult.strokes,
    );
    final existing = select.selectResult.images
        .whereType<GraphEditorImage>()
        .firstOrNull;
    if (strokes.isEmpty) {
      _showSnackBar(context, t.math.graph.noStrokes);
      return;
    }

    final raster = await SelectionRasterizer.rasterize(strokes);
    final activeRecognizer = recognizer ?? await mathStows.createRecognizer();
    if (!context.mounted) return;
    final recognition = await MathConversion.recognizeWithProgress(
      context,
      activeRecognizer,
      MathInput(png: raster.png, strokes: strokes),
    );
    if (recognition == null || !context.mounted) return;
    var latex = recognition.latex;
    if (latex.isEmpty) {
      // The user chose to type the function.
      final typed = await showDialog<String>(
        context: context,
        builder: (_) => MathEditDialog(
          initialLatex: '',
          handwriting: raster.png,
          confirmLabel: t.math.graph.button,
        ),
      );
      if (typed == null || !context.mounted) return;
      latex = typed;
    }

    final noteVariables = variables ?? editor.mathAutoConverter.variables;
    final function = GraphFunction.tryParse(latex, variables: noteVariables);
    final surface = function == null
        ? SurfaceFunction.tryParse(latex, variables: noteVariables)
        : null;
    if (function == null && surface == null) {
      _showSnackBar(context, t.math.graph.notGraphable);
      return;
    }
    if (existing != null &&
        (existing is Graph3DEditorImage) != (surface != null)) {
      _showSnackBar(context, t.math.graph.mixed);
      return;
    }

    final GraphEditorImage graph;
    try {
      if (existing != null) {
        graph = await existing.withFunction(
          latex,
          id: editor.coreInfo.nextImageId++,
          variables: {...existing.variables, ...noteVariables},
        );
      } else if (surface != null) {
        graph = await _newGraph3D(
          editor,
          latex: latex,
          surface: surface,
          variables: noteVariables,
          pageIndex: pageIndex,
          inkBounds: raster.bounds,
        );
      } else {
        final bound = [function!.bind(noteVariables)];
        final viewport = GraphViewport.fit(bound);
        final rendered = await renderGraph(
          functions: bound,
          viewport: viewport,
        );
        final page = editor.coreInfo.pages[pageIndex];
        graph = GraphEditorImage(
          id: editor.coreInfo.nextImageId++,
          assetCache: editor.coreInfo.assetCache,
          imageProvider: MemoryImage(rendered.png),
          functions: [latex],
          viewport: viewport,
          variables: noteVariables,
          pageIndex: pageIndex,
          pageSize: page.size,
          onMoveImage: editor.onMoveImage,
          onDeleteImage: editor.onDeleteImage,
          onMiscChange: editor.autosaveAfterDelay,
          newImage: true,
          dstRect: placeGraph(
            inkBounds: raster.bounds,
            size: RenderedGraph.logicalSize,
            pageSize: editor.coreInfo.isInfinite ? .infinite : page.size,
          ),
          srcRect: Offset.zero & rendered.pixelSize,
          naturalSize: rendered.pixelSize,
        );
      }
    } catch (e, st) {
      log.severe('Failed to draw the graph', e, st);
      if (context.mounted) _showSnackBar(context, t.math.graph.render);
      return;
    }
    if (!editor.mounted) return;

    final change = HistoricReplace(
      removedStrokes: const [],
      removedImages: [?existing],
      addedStrokes: const [],
      addedImages: [graph],
    );
    // Applying a change is the same as undoing its reverse.
    editor.history.recordChange(change);
    editor.undo(change.reverse());
  }

  /// A new 3D graph of [surface], written as [latex], to go below
  /// handwriting with [inkBounds].
  static Future<Graph3DEditorImage> _newGraph3D(
    EditorState editor, {
    required String latex,
    required SurfaceFunction surface,
    required Map<String, double> variables,
    required int pageIndex,
    required Rect inkBounds,
  }) async {
    final bound = [surface.bind(variables)];
    final view = Graph3DViewport.fit(bound);
    final rendered = await renderGraph3D(
      surfaces: bound,
      viewport: view,
      axisNames: axisNamesOf([surface]),
    );
    final page = editor.coreInfo.pages[pageIndex];
    return Graph3DEditorImage(
      id: editor.coreInfo.nextImageId++,
      assetCache: editor.coreInfo.assetCache,
      imageProvider: MemoryImage(rendered.png),
      functions: [latex],
      view: view,
      variables: variables,
      pageIndex: pageIndex,
      pageSize: page.size,
      onMoveImage: editor.onMoveImage,
      onDeleteImage: editor.onDeleteImage,
      onMiscChange: editor.autosaveAfterDelay,
      newImage: true,
      dstRect: placeGraph(
        inkBounds: inkBounds,
        size: RenderedGraph.logicalSize,
        pageSize: editor.coreInfo.isInfinite ? .infinite : page.size,
      ),
      srcRect: Offset.zero & rendered.pixelSize,
      naturalSize: rendered.pixelSize,
    );
  }

  /// Where to put a graph of [size] below handwriting with [inkBounds]:
  /// aligned with its left edge, and kept within the page unless
  /// [pageSize] is infinite (an infinite canvas).
  @visibleForTesting
  static Rect placeGraph({
    required Rect inkBounds,
    required Size size,
    required Size pageSize,
  }) {
    final scaled = size.width > pageSize.width
        ? size * (pageSize.width / size.width)
        : size;
    if (!pageSize.isFinite) {
      return Offset(inkBounds.left, inkBounds.bottom + gap) & scaled;
    }
    return Offset(
          inkBounds.left.clamp(0, max(0, pageSize.width - scaled.width)),
          (inkBounds.bottom + gap).clamp(
            0,
            max(0, pageSize.height - scaled.height),
          ),
        ) &
        scaled;
  }

  /// Opens [graph] in the full-screen [GraphView], or [Graph3DView] if it's
  /// 3D. If the user taps Done, the graph keeps the viewport they chose and
  /// is redrawn.
  ///
  /// This isn't an undo step.
  static Future<void> openGraph(
    EditorState editor,
    GraphEditorImage graph,
  ) async {
    final variables = {
      ...graph.variables,
      ...editor.mathAutoConverter.variables,
    };
    if (graph is Graph3DEditorImage) {
      final view = await Navigator.of(editor.context).push<Graph3DViewport>(
        MaterialPageRoute(
          fullscreenDialog: true,
          builder: (_) => Graph3DView(graph: graph, variables: variables),
        ),
      );
      if (view == null) return;
      graph.view = view;
    } else {
      final viewport = await Navigator.of(editor.context).push<GraphViewport>(
        MaterialPageRoute(
          fullscreenDialog: true,
          builder: (_) => GraphView(graph: graph, variables: variables),
        ),
      );
      if (viewport == null) return;
      graph.viewport = viewport;
    }
    editor.history.markChangedOutsideHistory(); // so it's saved
    await graph.refresh(variables);
  }

  static void _showSnackBar(BuildContext context, String message) =>
      ScaffoldMessenger.maybeOf(context)
          ?.showSnackBar(SnackBar(content: Text(message)));
}
