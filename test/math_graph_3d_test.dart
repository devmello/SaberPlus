import 'dart:async';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:bson/bson.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:golden_screenshot/golden_screenshot.dart';
import 'package:image/image.dart' as img;
import 'package:material_ui/material_ui.dart';
import 'package:perfect_freehand/perfect_freehand.dart';
import 'package:saber/components/canvas/_asset_cache.dart';
import 'package:saber/components/canvas/_stroke.dart';
import 'package:saber/components/canvas/canvas_image.dart';
import 'package:saber/components/canvas/image/editor_image.dart';
import 'package:saber/components/canvas/image/graph_3d_editor_image.dart';
import 'package:saber/components/canvas/image/graph_editor_image.dart';
import 'package:saber/components/math/graph_3d_view.dart';
import 'package:saber/components/math/math_answers.dart';
import 'package:saber/components/math/math_auto_converter.dart';
import 'package:saber/components/math/math_graph.dart';
import 'package:saber/components/math/math_graph_3d.dart';
import 'package:saber/components/math/math_graphs.dart';
import 'package:saber/data/editor/editor_core_info.dart';
import 'package:saber/data/editor/editor_history.dart';
import 'package:saber/data/editor/page.dart';
import 'package:saber/data/file_manager/file_manager.dart';
import 'package:saber/data/flavor_config.dart';
import 'package:saber/data/math/handwriting_glyphs.dart';
import 'package:saber/data/math/math_recognizer.dart';
import 'package:saber/data/tools/select.dart';
import 'package:saber/i18n/strings.g.dart';
import 'package:saber/pages/editor/editor.dart';
import 'package:sbn/has_size.dart';

import 'utils/mock_math_recognizer.dart';
import 'utils/test_mock_channel_handlers.dart';

/// [latex] as a surface, bound to [variables].
double Function(double, double) _f(
  String latex, [
  Map<String, double> variables = const {},
]) => SurfaceFunction.tryParse(latex, variables: variables)!.bind(variables)!;

const _h = Graph3DProjection.boxHeight;

Uint8List _plainPng() => img.encodePng(img.Image(width: 30, height: 20));

const _view = Graph3DViewport(
  domain: GraphViewport(-2, 4, -3, 3),
  zMin: -5,
  zMax: 7,
  azimuth: 20,
  elevation: 45,
);

Graph3DEditorImage _graphImage({
  required AssetCache assetCache,
  required Uint8List png,
  List<String> functions = const ['z=x^{2}-y^{2}'],
  Graph3DViewport view = _view,
  Map<String, double> variables = const {},
  Size pixelSize = const Size(30, 20),
  int id = 5,
}) => Graph3DEditorImage(
  id: id,
  assetCache: assetCache,
  imageProvider: MemoryImage(png),
  functions: functions,
  view: view,
  variables: variables,
  pageIndex: 0,
  pageSize: EditorPage.defaultSize,
  onMoveImage: null,
  onDeleteImage: null,
  onMiscChange: null,
  newImage: false,
  dstRect: const Rect.fromLTWH(100, 300, 360, 240),
  srcRect: Offset.zero & pixelSize,
  naturalSize: pixelSize,
);

/// A 3D graph with a real PNG, like one inserted by [MathGraphs].
Future<Graph3DEditorImage> _renderedGraph(
  WidgetTester tester, {
  required AssetCache assetCache,
  required List<String> functions,
  Map<String, double> variables = const {},
  int id = 5,
}) async {
  final surfaces = [
    for (final f in functions) SurfaceFunction.load(f, variables: variables),
  ];
  final bound = [for (final s in surfaces) s?.bind(variables)];
  final view = Graph3DViewport.fit(bound);
  final rendered = (await tester.runAsync(
    () => renderGraph3D(
      surfaces: bound,
      viewport: view,
      axisNames: axisNamesOf(surfaces),
    ),
  ))!;
  return _graphImage(
    assetCache: assetCache,
    png: rendered.png,
    functions: functions,
    view: view,
    variables: variables,
    pixelSize: rendered.pixelSize,
    id: id,
  );
}

/// Saves [coreInfo] to BSON and loads it back, like opening a saved note.
Future<(EditorCoreInfo, Map<String, dynamic>, List<Uint8List>)> _saveAndLoad(
  EditorCoreInfo coreInfo,
) async {
  final (bson, assets) = coreInfo.saveToBinary(currentPageIndex: null);
  final assetBytes = [
    for (var i = 0; i < assets.length; i++)
      Uint8List.fromList(await assets.getBytes(i)),
  ];
  final json = BsonCodec.deserialize(BsonBinary.from(bson));
  final loaded = EditorCoreInfo.fromJson(
    {...json, 'a': assetBytes},
    filePath: '/test',
    onlyFirstPage: false,
  );
  return (loaded, json, assetBytes);
}

Stroke _stroke(List<Offset> points) {
  final stroke = Stroke(
    color: Colors.blue,
    pressureEnabled: false,
    options: StrokeOptions(size: 4),
    pageIndex: 0,
    page: const HasSize(EditorPage.defaultSize),
    toolId: .fountainPen,
  );
  for (final point in points) {
    stroke.addPoint(point);
  }
  stroke.options.isComplete = true;
  return stroke;
}

Future<EditorState> _pumpEditor(WidgetTester tester) async {
  setupMockPathProvider();
  setupMockPrinting();
  FlavorConfig.setup();
  EditorImage.shouldLoadOutImmediately = true;
  addTearDown(() => EditorImage.shouldLoadOutImmediately = false);
  await tester.runAsync(FileManager.init);

  await tester.pumpWidget(
    TranslationProvider(
      child: ScreenshotApp(
        device: GoldenScreenshotDevices.androidPhone.device,
        home: Editor(),
      ),
    ),
  );
  final editor = tester.state<EditorState>(find.byType(Editor));
  addTearDown(editor.cancelAutosaveAndMarkSaved);
  addTearDown(Select.currentSelect.unselect);
  return editor;
}

/// Writes two strokes on the first page and selects them with [images].
List<Stroke> _writeAndSelect(
  EditorState editor, {
  List<EditorImage> images = const [],
}) {
  final page = editor.coreInfo.pages.first;
  final strokes = [
    _stroke([const Offset(100, 100), const Offset(160, 160)]),
    _stroke([const Offset(100, 160), const Offset(160, 100)]),
  ];
  strokes.forEach(page.insertStroke);
  final select = Select.currentSelect;
  select.selectResult = SelectResult(
    pageIndex: 0,
    strokes: strokes,
    images: images,
    path: Path()..addRect(const Rect.fromLTRB(90, 90, 170, 170)),
    pageIndexStart: 0,
  );
  select.doneSelecting = true;
  return strokes;
}

/// Runs [MathGraphs.graphSelection] to the end. The parts that render
/// images need real async, so it runs in [WidgetTester.runAsync].
Future<void> _graphSelection(
  WidgetTester tester,
  EditorState editor,
  MathRecognizer recognizer, {
  Map<String, double> variables = const {},
}) async {
  late Future<void> graphing;
  await tester.runAsync(() async {
    graphing = MathGraphs.graphSelection(
      editor,
      recognizer: recognizer,
      variables: variables,
    );
    await Future<void>.delayed(const Duration(milliseconds: 300));
  });
  await tester.pump();
  await tester.runAsync(() => graphing);
  await tester.pump();
}

/// The x and y of every corner of [mesh]'s polygon [k], and its z in box
/// coordinates.
List<(double, double, double)> _corners(
  SurfaceMesh mesh,
  Graph3DViewport viewport,
  int k,
) => [
  for (var v = mesh.starts[k]; v < mesh.starts[k + 1]; v++)
    (
      viewport.fromBox(mesh.points[3 * v], mesh.points[3 * v + 1]).$1,
      viewport.fromBox(mesh.points[3 * v], mesh.points[3 * v + 1]).$2,
      mesh.points[3 * v + 2],
    ),
];

void main() {
  FlavorConfig.setup();

  group('SurfaceFunction', () {
    test('graphs an assignment with two undefined variables', () {
      final saddle = SurfaceFunction.tryParse('z=x^{2}-y^{2}')!;
      expect(saddle.name, 'z');
      expect(saddle.axes, ('x', 'y'));
      expect(saddle.parameters, isEmpty);
      expect(saddle.bind(const {})!(2, 1), 3);

      expect(SurfaceFunction.tryParse(r'z=\sin(x^{2}+y^{2})')!.axes, (
        'x',
        'y',
      ));
      expect(SurfaceFunction.tryParse('z=yx')!.axes, ('x', 'y'));
      expect(SurfaceFunction.tryParse('w=ts')!.axes, ('s', 't'));
      expect(SurfaceFunction.tryParse('y=xt')!.axes, ('x', 't'));
    });

    test("parameters take their values from the note's variables", () {
      expect(SurfaceFunction.tryParse('z=ax+y'), isNull, reason: 'a, x, y');
      final plane = SurfaceFunction.tryParse(
        'z=ax+y',
        variables: const {'a': 2},
      )!;
      expect(plane.axes, ('x', 'y'));
      expect(plane.parameters, {'a'});
      expect(plane.bind(const {}), isNull, reason: 'a is missing');
      expect(plane.bind(const {'a': 3})!(1, 2), 5);
      expect(
        plane.bind(const {'a': 3, 'x': 100})!(1, 2),
        5,
        reason: 'the axes override note variables',
      );
    });

    test('rejects lines that are not surfaces', () {
      for (final latex in [
        'y=2x+1',
        '2+3=',
        '1+2=3',
        'x=5',
        'z=abc',
        'z=x+y=',
        r'\frac{',
      ]) {
        expect(SurfaceFunction.tryParse(latex), isNull, reason: latex);
      }
      expect(
        SurfaceFunction.tryParse('z=x+y', variables: const {'y': 1}),
        isNull,
        reason: 'a function of x alone is 2D',
      );
    });

    test('load picks the axes without the note', () {
      expect(SurfaceFunction.load('z=ax+y')!.axes, ('x', 'y'));
      expect(SurfaceFunction.load('z=kst')!.axes, ('s', 't'));
      expect(SurfaceFunction.load('z=ab')!.axes, ('a', 'b'));
      expect(SurfaceFunction.load('z=abc', previous: ('b', 'c'))!.axes, (
        'b',
        'c',
      ));
      expect(SurfaceFunction.load('z=abc', variables: const {'a': 1})!.axes, (
        'b',
        'c',
      ));
      expect(SurfaceFunction.load('z=2x'), isNull, reason: 'one variable');
      expect(SurfaceFunction.load('1+2=3'), isNull);
    });

    test('axisNamesOf names the axes after the first surface', () {
      expect(axisNamesOf([null, SurfaceFunction.tryParse('w=ts')]), (
        's',
        't',
        'w',
      ));
      expect(axisNamesOf(const [null]), ('x', 'y', 'z'));
    });
  });

  group('Graph3DViewport', () {
    test('fits z to the whole of a smooth surface', () {
      final viewport = Graph3DViewport.fit([_f('z=x^{2}-y^{2}')]);
      expect(viewport.domain, Graph3DViewport.standardDomain);
      expect(viewport.zMin, -9);
      expect(viewport.zMax, 9);
      expect(viewport.azimuth, Graph3DViewport.defaultAzimuth);
      expect(viewport.elevation, Graph3DViewport.defaultElevation);
    });

    test('leaves out the values near a pole', () {
      final viewport = Graph3DViewport.fit([_f(r'z=\frac{1}{x^{2}+y^{2}}')]);
      expect(viewport.zMin, greaterThan(0));
      expect(viewport.zMax, inInclusiveRange(1, 20));
    });

    test('is symmetric if flat, and standard if nothing can be drawn', () {
      final flat = Graph3DViewport.fit([_f('z=0x+0y+3')]);
      expect(flat.zMin, -flat.zMax);
      expect(flat.zMax, greaterThan(3));
      final empty = Graph3DViewport.fit([_f(r'z=\sqrt{-1-x^{2}-y^{2}}')]);
      expect(empty.zMin, Graph3DViewport.standard.zMin);
      expect(empty.zMax, Graph3DViewport.standard.zMax);
      expect(Graph3DViewport.fit(const [null]), Graph3DViewport.standard);
    });

    test('rotated wraps the azimuth and stops at the poles', () {
      final turned = Graph3DViewport.standard.rotated(250, 100);
      expect(turned.azimuth, closeTo(-170, 1e-9));
      expect(turned.elevation, 90);
      expect(turned.domain, Graph3DViewport.standard.domain);
      expect(Graph3DViewport.standard.rotated(0, -500).elevation, -90);
    });

    test('zoomed scales the domain about its middle and fits z', () {
      final saddle = [_f('z=x^{2}-y^{2}')];
      final zoomed = _view.zoomed(2, saddle)!;
      expect(zoomed.domain, const GraphViewport(-0.5, 2.5, -1.5, 1.5));
      expect(zoomed.zMin, closeTo(-2.25, 1e-2));
      expect(zoomed.zMax, closeTo(6.25, 1e-2));
      expect(zoomed.azimuth, _view.azimuth);
      expect(zoomed.elevation, _view.elevation);
      expect(_view.zoomed(1e-30, saddle), isNull);
      expect(_view.zoomed(0, saddle), isNull);
    });

    test('converts to box coordinates and back', () {
      expect(_view.toBox(-2, 3, 7), (-1.0, 1.0, _h));
      expect(_view.toBox(1, 0, 1), (0.0, 0.0, 0.0));
      expect(_view.fromBox(-1, 1), (-2.0, 3.0));
      expect(_view.fromBox(0.5, -0.5), (2.5, -1.5));
    });

    test('reads its JSON, ints included, and replaces invalid parts', () {
      expect(_view.toJson(), {
        'v': [-2.0, 4.0, -3.0, 3.0],
        'z': [-5.0, 7.0],
        'r': [20.0, 45.0],
      });
      expect(Graph3DViewport.fromJson(_view.toJson()), _view);
      expect(
        Graph3DViewport.fromJson(const {
          'v': [-2, 4, -3, 3],
          'z': [-5, 7],
          'r': [380, 45],
        }),
        _view,
      );
      final damaged = Graph3DViewport.fromJson(const {
        'v': [-2, 4, -3, 3],
        'z': [7, -5],
        'r': [0, 120],
      });
      expect(damaged.domain, _view.domain);
      expect(damaged.zMin, Graph3DViewport.standard.zMin);
      expect(damaged.zMax, Graph3DViewport.standard.zMax);
      expect(damaged.azimuth, Graph3DViewport.defaultAzimuth);
      expect(damaged.elevation, Graph3DViewport.defaultElevation);
      expect(Graph3DViewport.fromJson(const {}), Graph3DViewport.standard);
    });
  });

  group('SurfaceMesh', () {
    test('samples a 40 by 40 grid, two triangles a cell, within the box', () {
      final surfaces = [_f('z=x^{2}-y^{2}')];
      final viewport = Graph3DViewport.fit(surfaces);
      final mesh = SurfaceMesh.sample(surfaces, viewport);
      expect(mesh.length, 2 * 40 * 40);
      for (var v = 0; v < mesh.points.length ~/ 3; v++) {
        expect(mesh.points[3 * v].abs(), lessThanOrEqualTo(1 + 1e-9));
        expect(mesh.points[3 * v + 1].abs(), lessThanOrEqualTo(1 + 1e-9));
        expect(mesh.points[3 * v + 2].abs(), lessThanOrEqualTo(_h + 1e-9));
      }
      for (var k = 0; k < mesh.length; k++) {
        final normal = [for (var i = 0; i < 3; i++) mesh.normals[3 * k + i]];
        expect(
          math.sqrt(normal.fold(0.0, (sum, n) => sum + n * n)),
          closeTo(1, 1e-9),
        );
      }
    });

    test('has a wireframe on every 4th grid line', () {
      final surfaces = [_f('z=x^{2}-y^{2}')];
      final mesh = SurfaceMesh.sample(surfaces, Graph3DViewport.fit(surfaces));
      bool onWireLine(double box) {
        final line = (box + 1) * 20 / SurfaceMesh.wireEvery;
        return (line - line.round()).abs() < 1e-9;
      }

      var wires = 0;
      for (var k = 0; k < mesh.length; k++) {
        final first = mesh.starts[k], end = mesh.starts[k + 1];
        for (var v = first; v < end; v++) {
          if (mesh.wires[v] == 0) continue;
          wires++;
          final w = v + 1 < end ? v + 1 : first;
          final (ax, ay) = (mesh.points[3 * v], mesh.points[3 * v + 1]);
          final (bx, by) = (mesh.points[3 * w], mesh.points[3 * w + 1]);
          expect(
            (ax == bx && onWireLine(ax)) || (ay == by && onWireLine(ay)),
            isTrue,
            reason: 'edge ($ax, $ay)–($bx, $by)',
          );
        }
      }
      // 11 lines each way, of 40 cells, each cell edge drawn by up to
      // two triangles.
      expect(wires, inInclusiveRange(2 * 11 * 40, 4 * 11 * 40));
    });

    test('ends smoothly where a surface is undefined', () {
      final surfaces = [_f(r'z=\sqrt{9-x^{2}-y^{2}}')];
      final viewport = Graph3DViewport.fit(surfaces);
      final mesh = SurfaceMesh.sample(surfaces, viewport);
      expect(mesh.length, greaterThan(1000));
      var widest = 0.0;
      for (var k = 0; k < mesh.length; k++) {
        for (final (x, y, _) in _corners(mesh, viewport, k)) {
          final radius = math.sqrt(x * x + y * y);
          expect(radius, lessThanOrEqualTo(3 + 1e-6));
          widest = math.max(widest, radius);
        }
      }
      expect(widest, greaterThan(2.9999), reason: 'reaches the rim');
    });

    test('clips to the box, and leaves out jumps across it', () {
      final spike = [_f(r'z=\frac{1}{x^{2}+y^{2}}')];
      final spikeView = Graph3DViewport.fit(spike);
      final spikeMesh = SurfaceMesh.sample(spike, spikeView);
      final heights = [
        for (var v = 0; v < spikeMesh.points.length ~/ 3; v++)
          spikeMesh.points[3 * v + 2],
      ];
      expect(heights.reduce(math.max), closeTo(_h, 1e-9), reason: 'cut');

      // The grid misses the pole of y/x at x = 0.
      final pole = [_f(r'z=\frac{y}{x}')];
      final poleView = Graph3DViewport.fit(
        pole,
        domain: const GraphViewport(-2.95, 3.05, -3, 3),
      );
      final poleMesh = SurfaceMesh.sample(pole, poleView);
      expect(poleMesh.length, greaterThan(2000));
      for (var k = 0; k < poleMesh.length; k++) {
        final zs = [for (final (_, _, z) in _corners(poleMesh, poleView, k)) z];
        final wall =
            zs.reduce(math.max) >= _h - 1e-9 &&
            zs.reduce(math.min) <= -_h + 1e-9;
        expect(wall, isFalse, reason: 'polygon $k spans the box');
      }
    });

    test('colours one surface by height, several by function', () {
      final one = [_f('z=x^{2}-y^{2}')];
      final oneMesh = SurfaceMesh.sample(one, Graph3DViewport.fit(one));
      expect(oneMesh.colors.toSet().length, greaterThan(20));
      expect(
        oneMesh.colors.toSet(),
        contains(SurfaceMesh.heightColors.first.toARGB32().toSigned(32)),
        reason: 'the bottom of the box',
      );

      final two = [_f('z=x^{2}+y^{2}'), _f('z=10-x-y')];
      final twoMesh = SurfaceMesh.sample(two, Graph3DViewport.fit(two));
      expect(twoMesh.colors.toSet(), {
        GraphPainter.colorOf(0).toARGB32().toSigned(32),
        GraphPainter.colorOf(1).toARGB32().toSigned(32),
      });
      expect(twoMesh.surfaceOf.toSet(), {0, 1});
    });
  });

  group('Graph3DPainter', () {
    testWidgets('renderGraph3D makes a 3:2 PNG with a transparent background', (
      tester,
    ) async {
      final surfaces = [_f('z=x^{2}-y^{2}')];
      final rendered = (await tester.runAsync(
        () => renderGraph3D(
          surfaces: surfaces,
          viewport: Graph3DViewport.fit(surfaces),
        ),
      ))!;
      expect(rendered.pixelSize, const Size(1080, 720));
      final decoded = img.decodePng(rendered.png)!;
      expect(decoded.width, 1080);
      expect(decoded.height, 720);
      var transparent = 0, coloured = 0;
      for (final pixel in decoded) {
        if (pixel.a == 0) transparent++;
        if (pixel.a > 200 && (pixel.g - pixel.r).abs() > 40) coloured++;
      }
      expect(transparent, greaterThan(decoded.width * decoded.height / 4));
      expect(coloured, greaterThan(50000), reason: 'the surface');
    });

    test('traceAt finds the point drawn under a pixel', () {
      final surfaces = [_f('z=x+y')];
      final viewport = Graph3DViewport.fit(surfaces);
      final painter = Graph3DPainter(
        mesh: SurfaceMesh.sample(surfaces, viewport),
        viewport: viewport,
        surfaces: surfaces,
      );
      const size = Size(600, 400);
      final projection = Graph3DProjection(viewport, size);
      final (bx, by, bz) = viewport.toBox(1, -0.5, 0.5);
      final trace = painter.traceAt(projection.project(bx, by, bz), size)!;
      expect(trace.index, 0);
      expect(trace.x, closeTo(1, 1e-3));
      expect(trace.y, closeTo(-0.5, 1e-3));
      expect(painter.traceAt(Offset.zero, size), isNull);
    });

    test('draws the nearer surface over the farther one', () {
      final surfaces = [_f('z=0x+0y+1'), _f('z=0x+0y-1')];
      const size = Size(600, 400);
      Graph3DTrace? traceFrom(double elevation) {
        final viewport = Graph3DViewport.fit(surfaces, elevation: elevation);
        final painter = Graph3DPainter(
          mesh: SurfaceMesh.sample(surfaces, viewport),
          viewport: viewport,
          surfaces: surfaces,
        );
        return painter.traceAt(size.center(Offset.zero), size);
      }

      expect(traceFrom(60)!.index, 0, reason: 'z = 1 from above');
      expect(traceFrom(-60)!.index, 1, reason: 'z = −1 from below');
    });

    test('paints any rotation without throwing', () {
      final surfaces = [_f(r'z=\frac{y}{x}'), _f(r'z=\sqrt{4-x^{2}-y^{2}}')];
      var viewport = Graph3DViewport.fit(surfaces);
      final mesh = SurfaceMesh.sample(surfaces, viewport);
      for (var i = 0; i < 24; i++) {
        viewport = viewport.rotated(37, 23);
        final recorder = ui.PictureRecorder();
        Graph3DPainter(
          mesh: mesh,
          viewport: viewport,
          surfaces: surfaces,
          trace: (index: 1, x: 0.5, y: 0.5),
        ).paint(Canvas(recorder), const Size(360, 240));
        recorder.endRecording().dispose();
      }
    });
  });

  group('Graph3DEditorImage serialization', () {
    test('toJson adds the graph to a normal PNG entry, under its own key', () {
      final graph = _graphImage(
        assetCache: AssetCache(),
        png: _plainPng(),
        functions: ['z=x^{2}-y^{2}', 'z=x+y'],
      );
      final assets = OrderedAssetCache();
      final json = graph.toJson(assets);
      expect(json['e'], '.png');
      expect(json['a'], 0);
      expect(json['x'], 100);
      expect(json.containsKey(GraphEditorImage.graphKey), isFalse);
      expect(json[Graph3DEditorImage.graph3dKey], {
        'f': ['z=x^{2}-y^{2}', 'z=x+y'],
        'v': [-2.0, 4.0, -3.0, 3.0],
        'z': [-5.0, 7.0],
        'r': [20.0, 45.0],
      });
      expect(assets.length, 1);
    });

    test('round-trips through a saved note', () async {
      final coreInfo = EditorCoreInfo(filePath: '/test');
      final graph = _graphImage(
        assetCache: coreInfo.assetCache,
        png: _plainPng(),
        functions: ['z=ax^{2}-y^{2}'],
      );
      final png = (graph.imageProvider as MemoryImage).bytes;
      coreInfo.pages = [
        EditorPage(images: [graph]),
      ];

      final (loaded, json, assetBytes) = await _saveAndLoad(coreInfo);
      expect(json['v'], EditorCoreInfo.pagedSbnVersion);
      final image = loaded.pages.first.images.single;
      expect(image, isA<Graph3DEditorImage>());
      image as Graph3DEditorImage;
      expect(image.functions, ['z=ax^{2}-y^{2}']);
      expect(image.view, _view);
      expect(image.viewport, _view.domain);
      expect(image.id, graph.id);
      expect(image.dstRect, graph.dstRect);
      expect(image.srcRect, graph.srcRect);
      expect(image.invertible, isTrue);
      expect(image.parameters, {'a'});
      expect(image.surfaces.single!.axes, ('x', 'y'));
      expect(assetBytes.single, png);
    });

    test('is a still picture in versions without 3D graphs', () async {
      final coreInfo = EditorCoreInfo(filePath: '/test');
      final graph = _graphImage(
        assetCache: coreInfo.assetCache,
        png: _plainPng(),
      );
      final png = (graph.imageProvider as MemoryImage).bytes;
      coreInfo.pages = [
        EditorPage(images: [graph]),
      ];
      final (_, json, assetBytes) = await _saveAndLoad(coreInfo);
      final imageJson =
          ((json['z'] as List).single as Map<String, dynamic>)['i'].single
              as Map<String, dynamic>;

      // Versions with only equations and 2D graphs check for `latex` and
      // `graph`, then load the entry as a plain PNG, as do older ones.
      expect(imageJson['latex'], isNull);
      expect(imageJson[GraphEditorImage.graphKey], isNull);
      final oldVersionImage = PngEditorImage.fromJson(
        imageJson,
        inlineAssets: assetBytes,
        sbnPath: '/test',
        assetCache: AssetCache(),
      );
      expect(oldVersionImage.dstRect, graph.dstRect);

      // Saving it again keeps the picture and drops the graph.
      final oldVersionAssets = OrderedAssetCache();
      final resaved = oldVersionImage.toJson(oldVersionAssets);
      expect(resaved.containsKey(Graph3DEditorImage.graph3dKey), isFalse);
      final resavedPng = Uint8List.fromList(
        await oldVersionAssets.getBytes(resaved['a'] as int),
      );
      expect(resavedPng, png, reason: 'the picture is kept byte-for-byte');
      final reloaded = EditorImage.fromJson(
        resaved,
        inlineAssets: [resavedPng],
        sbnPath: '/test',
        assetCache: AssetCache(),
      );
      expect(reloaded, isA<PngEditorImage>());
      expect(reloaded, isNot(isA<GraphEditorImage>()));
    });

    test('tolerates a damaged graph entry', () {
      final json =
          _graphImage(
              assetCache: AssetCache(),
              png: _plainPng(),
            ).toJson(OrderedAssetCache())
            ..[Graph3DEditorImage.graph3dKey] = {
              'f': ['z=x+y', 3],
              'v': 'oops',
              'z': [1],
            };
      final image = EditorImage.fromJson(
        json,
        inlineAssets: [_plainPng()],
        sbnPath: '/test',
        assetCache: AssetCache(),
      );
      expect(image, isA<Graph3DEditorImage>());
      image as Graph3DEditorImage;
      expect(image.functions, ['z=x+y']);
      expect(image.view, Graph3DViewport.standard);
    });

    test('copy keeps the graph, and viewport is the domain', () {
      final graph = _graphImage(
        assetCache: AssetCache(),
        png: _plainPng(),
        functions: ['z=ab+c'],
        variables: const {'a': 1},
      );
      expect(graph.parameters, {'a'});
      final copy = graph.copy();
      expect(copy.functions, graph.functions);
      expect(copy.view, graph.view);
      expect(copy.variables, graph.variables);
      expect(copy.parameters, {'a'});
      expect(copy.newImage, isTrue);

      copy.viewport = const GraphViewport(0, 1, 0, 1);
      expect(copy.view.domain, const GraphViewport(0, 1, 0, 1));
      expect(copy.view.zMin, _view.zMin);
      expect(copy.view.azimuth, _view.azimuth);
      expect(graph.view, _view);
    });
  });

  group('Graph3DEditorImage live updates', () {
    testWidgets('parameters and refresh', (tester) async {
      final graph = await _renderedGraph(
        tester,
        assetCache: AssetCache(),
        functions: ['z=ax^{2}+y'],
        variables: const {'a': 1},
      );
      expect(graph.parameters, {'a'});

      final before = (graph.imageProvider as MemoryImage).bytes;
      final dstRect = graph.dstRect;
      final view = graph.view;
      var saves = 0;
      graph.onMiscChange = () => saves++;

      await tester.runAsync(() => graph.refresh(const {'a': -1}));
      final after = (graph.imageProvider as MemoryImage).bytes;
      expect(after, isNot(before), reason: 'redrawn');
      expect(img.decodePng(after)!.width, 1080);
      expect(graph.dstRect, dstRect);
      expect(graph.view, view, reason: 'keeps the box, like 2D graphs');
      expect(graph.variables, const {'a': -1});
      expect(saves, 1);
    });

    testWidgets('keeps the axes when they become ambiguous', (tester) async {
      final graph = await _renderedGraph(
        tester,
        assetCache: AssetCache(),
        functions: ['z=ab+c'],
        variables: const {'a': 1},
      );
      expect(graph.surfaces.single!.axes, ('b', 'c'));
      await tester.runAsync(() => graph.refresh(const {}));
      expect(graph.surfaces.single!.axes, ('b', 'c'));
      expect(graph.parameters, {'a'});
    });
  });

  group('3D graphing in the editor', () {
    testGoldens('inserts a 3D graph below the handwriting, in one undo step', (
      tester,
    ) async {
      final editor = await _pumpEditor(tester);
      final strokes = _writeAndSelect(editor);
      final page = editor.coreInfo.pages.first;

      await _graphSelection(
        tester,
        editor,
        MockMathRecognizer.latex('z=x^{2}-y^{2}'),
      );

      expect(page.strokes, unorderedEquals(strokes), reason: 'keeps the ink');
      final graph = page.images.single as Graph3DEditorImage;
      expect(graph.functions, ['z=x^{2}-y^{2}']);
      expect(graph.view, Graph3DViewport.fit([_f('z=x^{2}-y^{2}')]));
      expect(graph.dstRect.top, greaterThan(160), reason: 'below the ink');
      expect(graph.dstRect.left, closeTo(100, 5));
      expect(graph.dstRect.size, RenderedGraph.logicalSize);
      expect(
        img.decodePng((graph.imageProvider as MemoryImage).bytes)!.width,
        1080,
      );

      editor.undo();
      await tester.pump();
      expect(page.images, isEmpty);
      expect(page.strokes, unorderedEquals(strokes));
      expect(editor.history.canUndo, isFalse);

      editor.redo();
      await tester.pump();
      expect(page.images, [graph]);
    });

    testGoldens('adds the surface to a selected 3D graph', (tester) async {
      final editor = await _pumpEditor(tester);
      final page = editor.coreInfo.pages.first;
      final existing = await _renderedGraph(
        tester,
        assetCache: editor.coreInfo.assetCache,
        functions: ['z=x^{2}-y^{2}'],
        id: editor.coreInfo.nextImageId++,
      );
      page.images.add(existing);
      _writeAndSelect(editor, images: [existing]);

      await _graphSelection(tester, editor, MockMathRecognizer.latex('z=x+y'));

      final graph = page.images.single as Graph3DEditorImage;
      expect(graph, isNot(same(existing)));
      expect(graph.functions, ['z=x^{2}-y^{2}', 'z=x+y']);
      expect(graph.surfaces, hasLength(2));
      expect(graph.dstRect, existing.dstRect);
      expect(graph.view, existing.view);
      expect(
        (graph.imageProvider as MemoryImage).bytes,
        isNot((existing.imageProvider as MemoryImage).bytes),
      );

      editor.undo();
      await tester.pump();
      expect(page.images, [existing]);
      expect(editor.history.canUndo, isFalse);
    });

    testGoldens('refuses to mix 2D and 3D functions in a graph', (
      tester,
    ) async {
      final editor = await _pumpEditor(tester);
      final page = editor.coreInfo.pages.first;
      final bound = [GraphFunction.tryParse('y=2x+1')!.bind(const {})];
      final rendered = (await tester.runAsync(
        () => renderGraph(functions: bound, viewport: GraphViewport.fit(bound)),
      ))!;
      final graph2d = GraphEditorImage(
        id: editor.coreInfo.nextImageId++,
        assetCache: editor.coreInfo.assetCache,
        imageProvider: MemoryImage(rendered.png),
        functions: ['y=2x+1'],
        viewport: GraphViewport.fit(bound),
        pageIndex: 0,
        pageSize: page.size,
        onMoveImage: null,
        onDeleteImage: null,
        onMiscChange: null,
        newImage: false,
        dstRect: const Rect.fromLTWH(100, 300, 360, 240),
        srcRect: Offset.zero & rendered.pixelSize,
        naturalSize: rendered.pixelSize,
      );
      page.images.add(graph2d);
      _writeAndSelect(editor, images: [graph2d]);

      await _graphSelection(
        tester,
        editor,
        MockMathRecognizer.latex('z=x^{2}-y^{2}'),
      );
      expect(find.text(t.math.graph.mixed), findsOneWidget);
      expect(page.images, [graph2d]);
      expect(editor.history.canUndo, isFalse);

      // And the other way round.
      ScaffoldMessenger.of(editor.context).removeCurrentSnackBar();
      await tester.pump(const Duration(seconds: 1));
      page.images.clear();
      final graph3d = await _renderedGraph(
        tester,
        assetCache: editor.coreInfo.assetCache,
        functions: ['z=x^{2}-y^{2}'],
        id: editor.coreInfo.nextImageId++,
      );
      page.images.add(graph3d);
      _writeAndSelect(editor, images: [graph3d]);
      await _graphSelection(tester, editor, MockMathRecognizer.latex('y=x'));
      expect(find.text(t.math.graph.mixed), findsOneWidget);
      expect(page.images, [graph3d]);
      expect(editor.history.canUndo, isFalse);
    });
  });

  group('Graph3DView', () {
    testGoldens('opens when a selected 3D graph is tapped', (tester) async {
      final editor = await _pumpEditor(tester);
      final graph = await _renderedGraph(
        tester,
        assetCache: editor.coreInfo.assetCache,
        functions: ['z=x^{2}-y^{2}'],
        id: editor.coreInfo.nextImageId++,
      );
      final view = graph.view;
      // Images can only be tapped with the select tool.
      final previousTool = editor.currentTool;
      editor.currentTool = Select.currentSelect;
      addTearDown(() => editor.currentTool = previousTool);
      // Add it the way the editor does, so the page rebuilds.
      editor.undo(
        HistoricReplace(
          removedStrokes: const [],
          removedImages: const [],
          addedStrokes: const [],
          addedImages: [graph],
        ).reverse(),
      );
      graph.newImage = false; // not selected yet
      await tester.pump();

      final image = find.byType(CanvasImage);
      await tester.tap(image);
      await tester.pump();
      expect(find.byType(Graph3DView), findsNothing, reason: 'selects it');
      await tester.tap(image);
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      expect(find.byType(Graph3DView), findsOneWidget);
      expect(find.byType(Slider), findsNothing, reason: 'no parameters');

      await tester.tap(find.byType(CloseButton));
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      expect(find.byType(Graph3DView), findsNothing);
      expect(graph.view, view, reason: 'closing changes nothing');
    });

    testGoldens('turns, zooms, traces, and Done saves the view', (
      tester,
    ) async {
      final editor = await _pumpEditor(tester);
      final graph = await _renderedGraph(
        tester,
        assetCache: editor.coreInfo.assetCache,
        functions: ['z=ax^{2}-y^{2}'],
        variables: const {'a': 1},
        id: editor.coreInfo.nextImageId++,
      );
      editor.coreInfo.pages.first.images.add(graph);
      final before = graph.view;
      final png = (graph.imageProvider as MemoryImage).bytes;

      final opening = MathGraphs.openGraph(editor, graph);
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      expect(find.byType(Graph3DView), findsOneWidget);
      expect(find.byKey(const ValueKey('graph-parameter-a')), findsOneWidget);
      expect(find.text(' = 1'), findsOneWidget);

      final area = find.byWidgetPredicate(
        (widget) => widget is CustomPaint && widget.painter is Graph3DPainter,
      );
      Graph3DPainter painter() =>
          tester.widget<CustomPaint>(area).painter! as Graph3DPainter;

      // Tapping the surface shows its point.
      await tester.tapAt(tester.getCenter(area));
      await tester.pump();
      expect(painter().trace, isNotNull);

      // Dragging turns the graph, without sampling it again.
      final mesh = painter().mesh;
      await tester.dragFrom(tester.getCenter(area), const Offset(100, 50));
      await tester.pump();
      expect(painter().viewport.azimuth, lessThan(before.azimuth - 20));
      expect(painter().viewport.elevation, greaterThan(before.elevation + 5));
      expect(painter().viewport.domain, before.domain);
      expect(painter().mesh, same(mesh));
      expect(painter().trace, isNull);

      // Pinching zooms in.
      final center = tester.getCenter(area);
      final first = await tester.startGesture(center - const Offset(30, 0));
      final second = await tester.startGesture(
        center + const Offset(30, 0),
        pointer: 7,
      );
      await tester.pump();
      for (var i = 0; i < 5; i++) {
        await first.moveBy(const Offset(-12, 0));
        await second.moveBy(const Offset(12, 0));
        await tester.pump();
      }
      await first.up();
      await second.up();
      await tester.pump();
      final zoomed = painter().viewport;
      expect(zoomed.domain.width, lessThan(before.domain.width * 0.8));
      expect(painter().mesh, isNot(same(mesh)));

      // Sliders change the view, not the note.
      await tester.drag(
        find.byKey(const ValueKey('graph-parameter-a')),
        const Offset(60, 0),
      );
      await tester.pump();
      expect(find.text(' = 1'), findsNothing);
      expect(graph.variables, const {'a': 1});

      await tester.tap(find.text(t.common.done));
      await tester.pump();
      await tester.runAsync(() => opening);
      await tester.pump(const Duration(seconds: 1));

      expect(find.byType(Graph3DView), findsNothing);
      expect(graph.view, zoomed);
      expect((graph.imageProvider as MemoryImage).bytes, isNot(png));
      expect(graph.variables, const {'a': 1});
      expect(editor.history.isCurrentStateSaved, isFalse, reason: 'saved');
    });

    testGoldens('reset view fits the graph again', (tester) async {
      final editor = await _pumpEditor(tester);
      final graph = await _renderedGraph(
        tester,
        assetCache: editor.coreInfo.assetCache,
        functions: ['z=x^{2}-y^{2}'],
        id: editor.coreInfo.nextImageId++,
      );
      graph.view = _view;
      editor.coreInfo.pages.first.images.add(graph);
      unawaited(MathGraphs.openGraph(editor, graph));
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));

      await tester.tap(find.byTooltip(t.math.graph.resetView));
      await tester.pump();
      final painter =
          tester
                  .widget<CustomPaint>(
                    find.byWidgetPredicate(
                      (widget) =>
                          widget is CustomPaint &&
                          widget.painter is Graph3DPainter,
                    ),
                  )
                  .painter!
              as Graph3DPainter;
      expect(painter.viewport, Graph3DViewport.fit([_f('z=x^{2}-y^{2}')]));
    });

    testGoldens('redraws when a note variable it uses changes', (tester) async {
      final editor = await _pumpEditor(tester);
      MathAutoConverter.debugRecognizer = MockMathRecognizer(const [
        MathRecognition(latex: 'a=3', confidence: 0.99, engine: 'mock'),
      ]);
      MathAnswers.debugGlyphs = HandwritingGlyphs.builtIn();
      addTearDown(() {
        MathAutoConverter.debugRecognizer = null;
        MathAnswers.debugGlyphs = null;
      });
      final page = editor.coreInfo.pages.first;
      final graph = await _renderedGraph(
        tester,
        assetCache: editor.coreInfo.assetCache,
        functions: ['z=ax+y'],
        variables: const {'a': 1},
        id: editor.coreInfo.nextImageId++,
      );
      page.images.add(graph);
      final png = (graph.imageProvider as MemoryImage).bytes;

      // Write a = 3 above the graph.
      for (final stroke in [
        _stroke([const Offset(100, 100), const Offset(160, 160)]),
        _stroke([const Offset(100, 160), const Offset(160, 100)]),
      ]) {
        editor.mathAutoConverter.onDrawStart();
        page.insertStroke(stroke);
        editor.mathAutoConverter.onStrokeAdded(stroke);
      }
      await tester.pump(MathAutoConverter.pause);
      for (var i = 0; i < 6; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 300)),
        );
        await tester.pump();
      }

      expect(editor.mathAutoConverter.variables, const {'a': 3});
      expect(graph.variables, const {'a': 3});
      expect((graph.imageProvider as MemoryImage).bytes, isNot(png));
      expect(editor.history.isCurrentStateSaved, isFalse, reason: 'saved');
    });
  });
}
