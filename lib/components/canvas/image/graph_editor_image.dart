import 'package:flutter/foundation.dart';
import 'package:logging/logging.dart';
import 'package:material_ui/material_ui.dart';
import 'package:saber/components/canvas/_asset_cache.dart';
import 'package:saber/components/canvas/image/editor_image.dart';
import 'package:saber/components/math/math_graph.dart';

/// A graph of functions such as `y = 2x + 1` on a page.
///
/// It's saved as an ordinary PNG image entry plus one extra key,
/// [graphKey]: `{"f": ["y=2x+1", …], "v": [xMin, xMax, yMin, yMax]}`,
/// so older Saber versions show the PNG as a still picture.
///
/// The page shows the PNG. The functions' parameters (e.g. `a` in
/// `y = ax^{2}`) take their values from the note's variables, and
/// [refresh] redraws the PNG when those change.
class GraphEditorImage extends PngEditorImage {
  new({
    required super.id,
    required super.assetCache,
    required super.imageProvider,
    required List<String> functions,
    required this.viewport,
    Map<String, double> variables = const {},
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
  }) : functions = List.unmodifiable(functions),
       _variables = Map.unmodifiable(variables),
       super(extension: '.png');

  static final log = Logger('GraphEditorImage');

  /// The JSON key for the graph.
  /// This would clash if upstream Saber ever adds an image key `graph`.
  static const graphKey = 'graph';

  static const _functionsKey = 'f';
  static const _viewportKey = 'v';

  /// The functions' LaTeX, e.g. `y=2x+1`, in the order of their colours
  /// (see [GraphPainter.colorOf]).
  final List<String> functions;

  /// The part of the plane the PNG shows.
  GraphViewport viewport;

  /// The values of the note's variables that the PNG was drawn with.
  Map<String, double> get variables => _variables;
  Map<String, double> _variables;

  /// [functions], parsed with [variables], or null where one can't be read.
  List<GraphFunction?> get parsed => _parsed;
  late var _parsed = _parse(const []);

  /// Counts redraws, so that only the latest one is shown.
  var _redraws = 0;

  /// The variables the functions use, other than each function's plotted
  /// variable. Their values come from the note.
  Set<String> get parameters => {
    for (final function in _parsed) ...?function?.parameters,
  };

  /// Redraws the PNG with these values of the note's [variables],
  /// keeping the placement ([dstRect]), and saves the note.
  Future<void> refresh(Map<String, double> variables) async {
    _variables = Map.unmodifiable(variables);
    _parsed = _parse(_plotted);
    final redraw = ++_redraws;
    final RenderedGraph rendered;
    try {
      rendered = await render();
    } catch (e, st) {
      log.severe('Failed to draw the graph', e, st);
      return;
    }
    if (redraw != _redraws) return; // a newer refresh is drawing
    _show(rendered);
    onMiscChange?.call();
  }

  /// Draws the PNG for [viewport] and [variables].
  Future<RenderedGraph> render() =>
      renderGraph(functions: bind(_variables), viewport: viewport);

  /// The functions bound to [values] for drawing (see [GraphFunction.bind]).
  List<double Function(double)?> bind(Map<String, double> values) => [
    for (final function in _parsed) function?.bind(values),
  ];

  /// A new graph like this one with [latex] added, drawn with [variables]
  /// and ready to replace this one.
  Future<GraphEditorImage> withFunction(
    String latex, {
    required int id,
    required Map<String, double> variables,
  }) async {
    final graph = GraphEditorImage(
      id: id,
      assetCache: assetCache,
      imageProvider: imageProvider,
      functions: [...functions, latex],
      viewport: viewport,
      variables: variables,
      pageIndex: pageIndex,
      pageSize: pageSize,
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
    );
    graph._parsed = graph._parse(_plotted);
    graph._show(await graph.render());
    return graph;
  }

  void _show(RenderedGraph rendered) {
    imageProvider = MemoryImage(rendered.png);
    naturalSize = rendered.pixelSize;
    srcRect = Offset.zero & rendered.pixelSize;
    notifyListeners();
  }

  /// Each function's plotted variable, to keep it when it's ambiguous.
  List<String?> get _plotted => [for (final f in _parsed) f?.variable];

  List<GraphFunction?> _parse(List<String?> previous) => [
    for (var i = 0; i < functions.length; i++)
      GraphFunction.load(
        functions[i],
        variables: _variables,
        previous: i < previous.length ? previous[i] : null,
      ),
  ];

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
    final graph = json[graphKey] as Map;
    return GraphEditorImage(
      id: png.id,
      assetCache: assetCache,
      imageProvider: png.imageProvider,
      functions: switch (graph[_functionsKey]) {
        final List list => [
          for (final f in list)
            if (f is String) f,
        ],
        _ => const [],
      },
      viewport:
          GraphViewport.fromJson(graph[_viewportKey]) ?? GraphViewport.standard,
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
    assert(!json.containsKey(graphKey));
    json[graphKey] = {
      _functionsKey: functions,
      _viewportKey: viewport.toJson(),
    };
    return json;
  }

  @override
  Future<void> loadIn() async => await super.loadIn();
  @override
  Future<bool> loadOut() async => await super.loadOut();

  @override
  GraphEditorImage copy() => GraphEditorImage(
    id: id,
    assetCache: assetCache,
    imageProvider: imageProvider,
    functions: functions,
    viewport: viewport,
    variables: _variables,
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
  ).._parsed = _parse(_plotted);
}
