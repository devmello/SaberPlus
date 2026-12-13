import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:saber/components/canvas/_asset_cache.dart';
import 'package:saber/components/canvas/image/editor_image.dart';
import 'package:saber/components/canvas/image/graph_editor_image.dart';
import 'package:saber/components/math/math_graph.dart';
import 'package:saber/components/math/math_graph_3d.dart';

/// A 3D graph of surfaces such as `z = x^{2} - y^{2}` on a page.
///
/// It's saved as an ordinary PNG image entry plus one extra key,
/// [graph3dKey]: `{"f": ["z=x^{2}-y^{2}", …], "v": [xMin, xMax, yMin,
/// yMax], "z": [zMin, zMax], "r": [azimuth, elevation]}` (see
/// [Graph3DViewport.toJson]). It isn't saved under
/// [GraphEditorImage.graphKey], so every older version, including those
/// with 2D graphs, shows the PNG as a still picture and never redraws it.
///
/// It's a [GraphEditorImage] so that the editor treats it like a 2D graph:
/// tapping it opens it, and it's redrawn when the note's variables change.
class Graph3DEditorImage extends GraphEditorImage {
  new({
    required super.id,
    required super.assetCache,
    required super.imageProvider,
    required super.functions,
    required this.view,
    super.variables,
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
  }) : super(viewport: view.domain);

  /// The JSON key for the 3D graph.
  /// This would clash if upstream Saber ever adds an image key `graph3d`.
  static const graph3dKey = 'graph3d';

  static const _functionsKey = 'f';

  /// The box and the rotation that the PNG shows.
  Graph3DViewport view;

  /// The ranges of x and y: [view]'s domain.
  @override
  GraphViewport get viewport => view.domain;
  @override
  set viewport(GraphViewport domain) => view = Graph3DViewport(
    domain: domain,
    zMin: view.zMin,
    zMax: view.zMax,
    azimuth: view.azimuth,
    elevation: view.elevation,
  );

  /// [functions] as surfaces, parsed with [variables], or null where one
  /// can't be read.
  List<SurfaceFunction?> get surfaces => _surfaces;
  late var _surfaces = _parse(variables, const []);

  @override
  Set<String> get parameters => {
    for (final surface in _surfaces) ...?surface?.parameters,
  };

  /// [functions] parsed with these values of the note's [variables],
  /// keeping each surface's axes where that's ambiguous.
  List<SurfaceFunction?> surfacesWith(Map<String, double> variables) =>
      _parse(variables, [for (final surface in _surfaces) surface?.axes]);

  List<SurfaceFunction?> _parse(
    Map<String, double> variables,
    List<(String, String)?> previous,
  ) => [
    for (var i = 0; i < functions.length; i++)
      SurfaceFunction.load(
        functions[i],
        variables: variables,
        previous: i < previous.length ? previous[i] : null,
      ),
  ];

  @override
  Future<void> refresh(Map<String, double> variables) {
    _surfaces = surfacesWith(variables);
    return super.refresh(variables);
  }

  /// Draws the PNG for [view] and [variables].
  @override
  Future<RenderedGraph> render() => renderGraph3D(
    surfaces: bindSurfaces(variables),
    viewport: view,
    axisNames: axisNamesOf(_surfaces),
  );

  /// The surfaces bound to [values] for drawing (see [SurfaceFunction.bind]).
  List<double Function(double, double)?> bindSurfaces(
    Map<String, double> values,
  ) => [for (final surface in _surfaces) surface?.bind(values)];

  /// A new 3D graph like this one with [latex] added, drawn with
  /// [variables] and ready to replace this one.
  @override
  Future<Graph3DEditorImage> withFunction(
    String latex, {
    required int id,
    required Map<String, double> variables,
  }) async {
    final graph = Graph3DEditorImage(
      id: id,
      assetCache: assetCache,
      imageProvider: imageProvider,
      functions: [...functions, latex],
      view: view,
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
    graph._surfaces = graph._parse(variables, [
      for (final surface in _surfaces) surface?.axes,
    ]);
    final rendered = await graph.render();
    graph
      ..imageProvider = MemoryImage(rendered.png)
      ..naturalSize = rendered.pixelSize
      ..srcRect = Offset.zero & rendered.pixelSize;
    return graph;
  }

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
    final graph = json[graph3dKey] as Map;
    return Graph3DEditorImage(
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
      view: Graph3DViewport.fromJson(graph),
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
    // Not under GraphEditorImage.graphKey: versions with only 2D graphs
    // would read the surfaces as curves and could draw over the picture.
    final json = super.toJson(assets)..remove(GraphEditorImage.graphKey);
    assert(!json.containsKey(graph3dKey));
    json[graph3dKey] = {_functionsKey: functions, ...view.toJson()};
    return json;
  }

  @override
  Future<void> loadIn() async => await super.loadIn();
  @override
  Future<bool> loadOut() async => await super.loadOut();

  @override
  Graph3DEditorImage copy() => Graph3DEditorImage(
    id: id,
    assetCache: assetCache,
    imageProvider: imageProvider,
    functions: functions,
    view: view,
    variables: variables,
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
  ).._surfaces = _surfaces;
}
