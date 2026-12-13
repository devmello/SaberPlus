import 'dart:math' as math;
import 'dart:typed_data';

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
import 'package:saber/components/canvas/image/graph_editor_image.dart';
import 'package:saber/components/math/graph_view.dart';
import 'package:saber/components/math/math_answers.dart';
import 'package:saber/components/math/math_auto_converter.dart';
import 'package:saber/components/math/math_graph.dart';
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

double Function(double) _f(
  String latex, [
  Map<String, double> variables = const {},
]) => GraphFunction.tryParse(latex, variables: variables)!.bind(variables)!;

/// The x of every asymptote of tan x between [min] and [max].
Iterable<double> _tanAsymptotes(double min, double max) sync* {
  for (var k = -10; k <= 10; k++) {
    final x = math.pi / 2 + k * math.pi;
    if (x > min && x < max) yield x;
  }
}

/// Whether any run of [runs] spans one of [gaps], i.e. a line would be
/// drawn across it.
bool _crossesAny(List<List<Offset>> runs, Iterable<double> gaps) {
  for (final run in runs) {
    final xs = run.map((p) => p.dx);
    final min = xs.reduce(math.min), max = xs.reduce(math.max);
    if (gaps.any((gap) => gap > min + 1e-9 && gap < max - 1e-9)) return true;
  }
  return false;
}

Uint8List _plainPng() => img.encodePng(img.Image(width: 30, height: 20));

GraphEditorImage _graphImage({
  required AssetCache assetCache,
  required Uint8List png,
  List<String> functions = const ['y=2x+1'],
  GraphViewport viewport = const GraphViewport(-10, 10, -22, 24),
  Map<String, double> variables = const {},
  Size pixelSize = const Size(30, 20),
  int id = 5,
}) => GraphEditorImage(
  id: id,
  assetCache: assetCache,
  imageProvider: MemoryImage(png),
  functions: functions,
  viewport: viewport,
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

/// A graph with a real PNG, like one inserted by [MathGraphs].
Future<GraphEditorImage> _renderedGraph(
  WidgetTester tester, {
  required AssetCache assetCache,
  required List<String> functions,
  Map<String, double> variables = const {},
  int id = 5,
}) async {
  final bound = [
    for (final f in functions)
      GraphFunction.load(f, variables: variables)?.bind(variables),
  ];
  final viewport = GraphViewport.fit(bound);
  final rendered = (await tester.runAsync(
    () => renderGraph(functions: bound, viewport: viewport),
  ))!;
  return _graphImage(
    assetCache: assetCache,
    png: rendered.png,
    functions: functions,
    viewport: viewport,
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

void main() {
  FlavorConfig.setup();

  group('MathGraphs.placeGraph', () {
    const size = RenderedGraph.logicalSize;

    test('goes below the ink, within the page', () {
      final rect = MathGraphs.placeGraph(
        inkBounds: const Rect.fromLTWH(-50, 1300, 100, 50),
        size: size,
        pageSize: EditorPage.defaultSize,
      );
      expect(rect.left, 0);
      expect(rect.bottom, EditorPage.defaultSize.height);
    });

    test('stays next to the ink on an infinite canvas', () {
      final rect = MathGraphs.placeGraph(
        inkBounds: const Rect.fromLTWH(-3000, 5000, 100, 50),
        size: size,
        pageSize: .infinite,
      );
      expect(rect.left, -3000);
      expect(rect.top, greaterThan(5050));
      expect(rect.size, size);
    });
  });

  group('GraphFunction', () {
    test('graphs an assignment with one undefined variable', () {
      final line = GraphFunction.tryParse('y=2x+1')!;
      expect(line.name, 'y');
      expect(line.variable, 'x');
      expect(line.parameters, isEmpty);
      expect(line.bind(const {})!(3), 7);

      expect(GraphFunction.tryParse(r'y=\sin x')!.variable, 'x');
      expect(GraphFunction.tryParse(r'y=\sin t')!.variable, 't');
      expect(GraphFunction.tryParse(r'y=\frac{1}{x}')!.variable, 'x');
    });

    test("parameters take their values from the note's variables", () {
      expect(GraphFunction.tryParse('y=ax^{2}'), isNull, reason: 'a and x');
      final line = GraphFunction.tryParse(
        'y=ax^{2}',
        variables: const {'a': 2},
      )!;
      expect(line.variable, 'x');
      expect(line.parameters, {'a'});
      expect(line.bind(const {}), isNull, reason: 'a is missing');
      expect(line.bind(const {'a': 3})!(2), 12);

      final inT = GraphFunction.tryParse('y=2t+x', variables: const {'x': 1})!;
      expect(inT.variable, 't', reason: 'x is defined');
      expect(inT.parameters, {'x'});
    });

    test('rejects lines that are not graphable', () {
      for (final latex in [
        '2+3=',
        '1+2=3',
        'x=5',
        'y=ab',
        r'x \leq 2',
        'y=2x+1=',
        r'\frac{',
      ]) {
        expect(GraphFunction.tryParse(latex), isNull, reason: latex);
      }
      expect(
        GraphFunction.tryParse('y=2x', variables: const {'x': 1}),
        isNull,
        reason: 'nothing left to plot',
      );
    });

    test('load picks the plotted variable without the note', () {
      expect(GraphFunction.load('y=ax+b')!.variable, 'x');
      expect(GraphFunction.load('y=at')!.variable, 't');
      expect(GraphFunction.load('y=ab')!.variable, 'a');
      expect(GraphFunction.load('y=ab', previous: 'b')!.variable, 'b');
      expect(
        GraphFunction.load('y=ab', variables: const {'a': 1})!.variable,
        'b',
      );
      expect(GraphFunction.load('1+2=3'), isNull);
    });
  });

  group('sampleGraph', () {
    const viewport = GraphViewport(-10, 10, -10, 10);

    test('draws a line in one run', () {
      final runs = sampleGraph(_f('y=2x+1'), viewport);
      expect(runs, hasLength(1));
      expect(runs.single.first, const Offset(-10, -19));
      expect(runs.single.last, const Offset(10, 21));
    });

    test('breaks 1/x at its asymptote, reaching off screen', () {
      final runs = sampleGraph(_f(r'y=\frac{1}{x}'), viewport);
      expect(runs, hasLength(2));
      expect(runs.first.every((p) => p.dx < 0), isTrue);
      expect(runs.last.every((p) => p.dx > 0), isTrue);
      expect(runs.first.last.dy, lessThan(-1000));
      expect(runs.last.first.dy, greaterThan(1000));
    });

    test('breaks 1/x even when no sample lands on 0', () {
      const shifted = GraphViewport(-9.97, 10.03, -10, 10);
      final runs = sampleGraph(_f(r'y=\frac{1}{x}'), shifted, samples: 700);
      expect(runs, hasLength(2));
      expect(_crossesAny(runs, [0]), isFalse);
    });

    test('breaks tan x at every asymptote', () {
      for (final samples in [200, 720, 1001]) {
        final runs = sampleGraph(_f(r'y=\tan x'), viewport, samples: samples);
        final asymptotes = _tanAsymptotes(-10, 10).toList();
        expect(asymptotes, hasLength(6));
        expect(runs, hasLength(7), reason: '$samples samples');
        expect(_crossesAny(runs, asymptotes), isFalse);
      }
    });

    test('does not break steep continuous curves', () {
      final runs = sampleGraph(_f('y=1000x'), viewport);
      expect(runs, hasLength(1));
      final cubic = sampleGraph(
        _f('y=x^{3}'),
        const GraphViewport(-10, 10, -1, 1),
      );
      expect(cubic, hasLength(1));
    });

    test('stops at the edge of the domain', () {
      final runs = sampleGraph(_f(r'y=\sqrt{x}'), viewport);
      expect(runs, hasLength(1));
      expect(runs.single.first.dx, closeTo(0, 1e-6));
      final shifted = sampleGraph(
        _f(r'y=\sqrt{x}'),
        const GraphViewport(-9.99, 10.01, -10, 10),
      );
      expect(shifted.single.first.dx, closeTo(0, 1e-6));
      expect(sampleGraph(_f(r'y=\sqrt{-1-x^{2}}'), viewport), isEmpty);
    });
  });

  group('GraphViewport', () {
    test('fits y to a line', () {
      final viewport = GraphViewport.fit([_f('y=2x+1')]);
      expect(viewport.xMin, -10);
      expect(viewport.xMax, 10);
      expect(viewport.yMin, inInclusiveRange(-30, -19));
      expect(viewport.yMax, inInclusiveRange(21, 30));
    });

    test('ignores the outliers of 1/x and tan x', () {
      final hyperbola = GraphViewport.fit([_f(r'y=\frac{1}{x}')]);
      expect(hyperbola.yMin, inInclusiveRange(-10, -1));
      expect(hyperbola.yMax, inInclusiveRange(1, 10));
      final tangent = GraphViewport.fit([_f(r'y=\tan x')]);
      expect(tangent.yMax, inInclusiveRange(2, 30));
      expect(tangent.yMin, inInclusiveRange(-30, -2));
    });

    test('shows the x-axis when it is near', () {
      final parabola = GraphViewport.fit([_f('y=x^{2}+1')]);
      expect(parabola.yMin, lessThanOrEqualTo(0));
      expect(parabola.yMax, greaterThanOrEqualTo(95));
      final far = GraphViewport.fit([_f('y=x+100')]);
      expect(far.yMin, greaterThan(50));
    });

    test('is symmetric if flat, and standard if nothing can be drawn', () {
      final flat = GraphViewport.fit([_f('y=0x+3')]);
      expect(flat.yMin, -flat.yMax);
      expect(flat.yMax, greaterThan(3));
      expect(
        GraphViewport.fit([_f(r'y=\sqrt{-1-x^{2}}')]),
        GraphViewport.standard,
      );
      expect(GraphViewport.fit(const [null]), GraphViewport.standard);
    });

    test('transformed pans and zooms around a point', () {
      const viewport = GraphViewport(-10, 10, -5, 5);
      const size = Size(200, 100);
      final panned = viewport.transformed(
        anchor: viewport.toGraph(const Offset(100, 50), size),
        pixel: const Offset(50, 50),
        scale: 1,
        size: size,
      )!;
      expect(panned, const GraphViewport(-5, 15, -5, 5));
      final zoomed = viewport.transformed(
        anchor: Offset.zero,
        pixel: const Offset(100, 50),
        scale: 2,
        size: size,
      )!;
      expect(zoomed, const GraphViewport(-5, 5, -2.5, 2.5));
      expect(
        viewport.transformed(
          anchor: Offset.zero,
          pixel: Offset.zero,
          scale: 1e30,
          size: size,
        ),
        isNull,
      );
    });

    test('reads its JSON, ints included, and rejects invalid values', () {
      const viewport = GraphViewport(-10, 10, -22, 24);
      expect(GraphViewport.fromJson(viewport.toJson()), viewport);
      expect(GraphViewport.fromJson([-10, 10, -22, 24]), viewport);
      expect(GraphViewport.fromJson([1, 0, 0, 1]), isNull);
      expect(GraphViewport.fromJson([0, 1, 0]), isNull);
      expect(GraphViewport.fromJson('nope'), isNull);
    });
  });

  group('GraphPainter', () {
    test('ticks are round and labelled without float noise', () {
      expect(GraphPainter.niceStep(3.3), 2);
      expect(GraphPainter.niceStep(0.07), closeTo(0.05, 1e-12));
      expect(GraphPainter.niceStep(800), 1000);
      expect(GraphPainter.formatTick(3 * 0.1, 0.1), '0.3');
      expect(GraphPainter.formatTick(-20, 5), '−20');
      expect(GraphPainter.formatTick(-0.0001, 0.1), '0');
      expect(GraphPainter.formatCoordinate(1.23456, 0.05), '1.23');
      expect(GraphPainter.formatCoordinate(2.5, 0.05), '2.5');
      expect(GraphPainter.formatCoordinate(7.0001, 0.05), '7');
    });

    testWidgets('renderGraph makes a 3:2 PNG with a transparent background', (
      tester,
    ) async {
      final rendered = (await tester.runAsync(
        () => renderGraph(
          functions: [_f('y=2x+1'), _f(r'y=\tan x')],
          viewport: const GraphViewport(-10, 10, -10, 10),
        ),
      ))!;
      expect(rendered.pixelSize, const Size(1080, 720));
      final decoded = img.decodePng(rendered.png)!;
      expect(decoded.width, 1080);
      expect(decoded.height, 720);
      var transparent = 0, blue = 0;
      for (final pixel in decoded) {
        if (pixel.a == 0) transparent++;
        if (pixel.a > 200 && pixel.b > 150 && pixel.r < 100) blue++;
      }
      expect(transparent, greaterThan(decoded.width * decoded.height / 2));
      expect(blue, greaterThan(100), reason: 'the first curve is blue');
    });
  });

  group('GraphEditorImage serialization', () {
    test('toJson adds the graph to a normal PNG entry', () {
      final graph = _graphImage(
        assetCache: AssetCache(),
        png: _plainPng(),
        functions: ['y=2x+1', r'y=\sin x'],
      );
      final assets = OrderedAssetCache();
      final json = graph.toJson(assets);
      expect(json['e'], '.png');
      expect(json['a'], 0);
      expect(json['x'], 100);
      expect(json[GraphEditorImage.graphKey], {
        'f': ['y=2x+1', r'y=\sin x'],
        'v': [-10.0, 10.0, -22.0, 24.0],
      });
      expect(assets.length, 1);
    });

    test('round-trips through a saved note', () async {
      final coreInfo = EditorCoreInfo(filePath: '/test');
      final graph = _graphImage(
        assetCache: coreInfo.assetCache,
        png: _plainPng(),
        functions: ['y=2x+1', 'y=ax^{2}'],
      );
      final png = (graph.imageProvider as MemoryImage).bytes;
      coreInfo.pages = [
        EditorPage(images: [graph]),
      ];

      final (loaded, json, assetBytes) = await _saveAndLoad(coreInfo);
      expect(json['v'], EditorCoreInfo.pagedSbnVersion);
      final image = loaded.pages.first.images.single;
      expect(image, isA<GraphEditorImage>());
      image as GraphEditorImage;
      expect(image.functions, ['y=2x+1', 'y=ax^{2}']);
      expect(image.viewport, graph.viewport);
      expect(image.id, graph.id);
      expect(image.dstRect, graph.dstRect);
      expect(image.srcRect, graph.srcRect);
      expect(image.invertible, isTrue);
      expect(image.parameters, {'a'});
      expect(assetBytes.single, png);
    });

    test('survives being re-saved by an older Saber version', () async {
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

      // An older version loads the entry as a plain PNG and saves it again.
      final imageJson =
          ((json['z'] as List).single as Map<String, dynamic>)['i'].single
              as Map<String, dynamic>;
      final oldVersionImage = PngEditorImage.fromJson(
        imageJson,
        inlineAssets: assetBytes,
        sbnPath: '/test',
        assetCache: AssetCache(),
      );
      expect(oldVersionImage.dstRect, graph.dstRect);
      final oldVersionAssets = OrderedAssetCache();
      final resaved = oldVersionImage.toJson(oldVersionAssets);
      expect(resaved.containsKey(GraphEditorImage.graphKey), isFalse);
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
            ..[GraphEditorImage.graphKey] = {
              'f': ['y=2x+1', 3],
              'v': 'oops',
            };
      final image = EditorImage.fromJson(
        json,
        inlineAssets: [_plainPng()],
        sbnPath: '/test',
        assetCache: AssetCache(),
      );
      expect(image, isA<GraphEditorImage>());
      image as GraphEditorImage;
      expect(image.functions, ['y=2x+1']);
      expect(image.viewport, GraphViewport.standard);
    });

    test('copy keeps the graph', () {
      final graph = _graphImage(
        assetCache: AssetCache(),
        png: _plainPng(),
        functions: ['y=at'],
        variables: const {'t': 1},
      );
      expect(graph.parameters, {'t'}, reason: 'a is plotted');
      final copy = graph.copy();
      expect(copy.functions, graph.functions);
      expect(copy.viewport, graph.viewport);
      expect(copy.variables, graph.variables);
      expect(copy.parameters, {'t'});
      expect(copy.newImage, isTrue);
    });
  });

  group('GraphEditorImage live updates', () {
    testWidgets('parameters and refresh', (tester) async {
      final graph = await _renderedGraph(
        tester,
        assetCache: AssetCache(),
        functions: ['y=ax^{2}+b', 'y=2x+c'],
        variables: const {'a': 1, 'b': 0, 'c': 3},
      );
      expect(graph.parameters, {'a', 'b', 'c'});

      final before = (graph.imageProvider as MemoryImage).bytes;
      final dstRect = graph.dstRect;
      var saves = 0, notifications = 0;
      graph.onMiscChange = () => saves++;
      graph.addListener(() => notifications++);

      await tester.runAsync(() => graph.refresh(const {'a': -1, 'b': 2}));
      final after = (graph.imageProvider as MemoryImage).bytes;
      expect(after, isNot(before), reason: 'redrawn');
      expect(img.decodePng(after)!.width, 1080);
      expect(graph.dstRect, dstRect);
      expect(graph.variables, const {'a': -1, 'b': 2});
      expect(saves, 1);
      expect(notifications, greaterThan(0));
      expect(graph.parameters, {'a', 'b', 'c'}, reason: 'c is still used');
    });

    testWidgets('keeps the plotted variable when it becomes ambiguous', (
      tester,
    ) async {
      final graph = await _renderedGraph(
        tester,
        assetCache: AssetCache(),
        functions: ['y=2t+x'],
        variables: const {'x': 1},
      );
      expect(graph.parameters, {'x'});
      await tester.runAsync(() => graph.refresh(const {}));
      expect(graph.parsed.single!.variable, 't');
      expect(graph.parameters, {'x'});
    });
  });

  group('Graphing in the editor', () {
    testGoldens('inserts a graph below the handwriting, in one undo step', (
      tester,
    ) async {
      final editor = await _pumpEditor(tester);
      final strokes = _writeAndSelect(editor);
      final page = editor.coreInfo.pages.first;
      final recognizer = MockMathRecognizer.latex('y=2x+1');

      await _graphSelection(tester, editor, recognizer);

      expect(recognizer.inputs.single.strokes, strokes);
      expect(page.strokes, unorderedEquals(strokes), reason: 'keeps the ink');
      final graph = page.images.single as GraphEditorImage;
      expect(graph.functions, ['y=2x+1']);
      expect(graph.viewport.xMin, -10);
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

    testGoldens('uses the note variables as parameters', (tester) async {
      final editor = await _pumpEditor(tester);
      _writeAndSelect(editor);
      await _graphSelection(
        tester,
        editor,
        MockMathRecognizer.latex('y=ax'),
        variables: const {'a': 2},
      );
      final graph = editor.coreInfo.pages.first.images.single;
      graph as GraphEditorImage;
      expect(graph.parameters, {'a'});
      expect(graph.variables, const {'a': 2});
    });

    testGoldens('adds the function to a selected graph', (tester) async {
      final editor = await _pumpEditor(tester);
      final page = editor.coreInfo.pages.first;
      final existing = await _renderedGraph(
        tester,
        assetCache: editor.coreInfo.assetCache,
        functions: ['y=2x+1'],
        id: editor.coreInfo.nextImageId++,
      );
      page.images.add(existing);
      final strokes = _writeAndSelect(editor, images: [existing]);

      await _graphSelection(
        tester,
        editor,
        MockMathRecognizer.latex('y=x^{2}'),
      );

      final graph = page.images.single as GraphEditorImage;
      expect(graph, isNot(same(existing)));
      expect(graph.functions, ['y=2x+1', 'y=x^{2}']);
      expect(graph.dstRect, existing.dstRect);
      expect(graph.viewport, existing.viewport);
      expect(
        (graph.imageProvider as MemoryImage).bytes,
        isNot((existing.imageProvider as MemoryImage).bytes),
      );
      expect(page.strokes, unorderedEquals(strokes));

      editor.undo();
      await tester.pump();
      expect(page.images, [existing]);
      expect(editor.history.canUndo, isFalse);
    });

    testGoldens('rejects lines it cannot graph', (tester) async {
      final editor = await _pumpEditor(tester);
      final strokes = _writeAndSelect(editor);
      final page = editor.coreInfo.pages.first;

      await _graphSelection(tester, editor, MockMathRecognizer.latex('2+3='));

      expect(find.text(t.math.graph.notGraphable), findsOneWidget);
      expect(page.images, isEmpty);
      expect(page.strokes, unorderedEquals(strokes));
      expect(editor.history.canUndo, isFalse);
    });
  });

  group('GraphView', () {
    testGoldens('opens when a selected graph is tapped', (tester) async {
      final editor = await _pumpEditor(tester);
      final graph = await _renderedGraph(
        tester,
        assetCache: editor.coreInfo.assetCache,
        functions: ['y=2x+1'],
        id: editor.coreInfo.nextImageId++,
      );
      final viewport = graph.viewport;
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
      expect(find.byType(GraphView), findsNothing, reason: 'selects it');
      await tester.tap(image);
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      expect(find.byType(GraphView), findsOneWidget);
      expect(find.byType(Slider), findsNothing, reason: 'no parameters');

      await tester.tap(find.byType(CloseButton));
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      expect(find.byType(GraphView), findsNothing);
      expect(graph.viewport, viewport, reason: 'closing changes nothing');
    });

    testGoldens('has sliders for parameters, and Done saves the viewport', (
      tester,
    ) async {
      final editor = await _pumpEditor(tester);
      final graph = await _renderedGraph(
        tester,
        assetCache: editor.coreInfo.assetCache,
        functions: ['y=ax^{2}+b'],
        variables: const {'a': 1, 'b': 0},
        id: editor.coreInfo.nextImageId++,
      );
      editor.coreInfo.pages.first.images.add(graph);
      final before = graph.viewport;
      final png = (graph.imageProvider as MemoryImage).bytes;

      final opening = MathGraphs.openGraph(editor, graph);
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      expect(find.byType(GraphView), findsOneWidget);
      expect(find.byType(Slider), findsNWidgets(2));
      expect(find.byKey(const ValueKey('graph-parameter-a')), findsOneWidget);
      expect(find.text(' = 1'), findsOneWidget);

      final area = find.byWidgetPredicate(
        (widget) => widget is CustomPaint && widget.painter is GraphPainter,
      );
      GraphPainter painter() =>
          tester.widget<CustomPaint>(area).painter! as GraphPainter;

      // Tapping shows the nearest point.
      await tester.tapAt(tester.getCenter(area));
      await tester.pump();
      expect(painter().trace, isNotNull);

      // Dragging away from the curve pans.
      await tester.dragFrom(
        tester.getBottomLeft(area) + const Offset(20, -20),
        const Offset(-100, 0),
      );
      await tester.pump();
      expect(painter().viewport.xMin, greaterThan(before.xMin));

      // Sliders change the view, not the note.
      await tester.drag(
        find.byKey(const ValueKey('graph-parameter-a')),
        const Offset(60, 0),
      );
      await tester.pump();
      expect(find.text(' = 1'), findsNothing);
      expect(graph.variables, const {'a': 1, 'b': 0});

      await tester.tap(find.text(t.common.done));
      await tester.pump();
      await tester.runAsync(() => opening);
      await tester.pump(const Duration(seconds: 1));

      expect(find.byType(GraphView), findsNothing);
      expect(graph.viewport.xMin, greaterThan(before.xMin));
      expect(graph.viewport.width, closeTo(before.width, 1e-9));
      expect((graph.imageProvider as MemoryImage).bytes, isNot(png));
      expect(graph.variables, const {'a': 1, 'b': 0});
      expect(editor.history.isCurrentStateSaved, isFalse, reason: 'saved');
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
        functions: ['y=ax'],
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
