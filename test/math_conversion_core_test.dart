import 'package:flutter_test/flutter_test.dart';
import 'package:golden_screenshot/golden_screenshot.dart';
import 'package:image/image.dart' as img;
import 'package:material_ui/material_ui.dart';
import 'package:perfect_freehand/perfect_freehand.dart';
import 'package:saber/components/canvas/_circle_stroke.dart';
import 'package:saber/components/canvas/_stroke.dart';
import 'package:saber/components/canvas/image/editor_image.dart';
import 'package:saber/components/canvas/image/math_editor_image.dart';
import 'package:saber/data/editor/editor_history.dart';
import 'package:saber/data/editor/page.dart';
import 'package:saber/data/file_manager/file_manager.dart';
import 'package:saber/data/flavor_config.dart';
import 'package:saber/data/math/selection_rasterizer.dart';
import 'package:saber/i18n/strings.g.dart';
import 'package:saber/pages/editor/editor.dart';
import 'package:sbn/has_size.dart';
import 'package:sbn/tool_id.dart';

import 'utils/test_mock_channel_handlers.dart';

Stroke _stroke(
  List<Offset> points, {
  ToolId toolId = .fountainPen,
  Color color = Colors.red,
  double size = 4,
}) {
  final stroke = Stroke(
    color: color,
    pressureEnabled: false,
    options: StrokeOptions(size: size),
    pageIndex: 0,
    page: const HasSize(EditorPage.defaultSize),
    toolId: toolId,
  );
  for (final point in points) {
    stroke.addPoint(point);
  }
  stroke.options.isComplete = true;
  return stroke;
}

void main() {
  group('SelectionRasterizer', () {
    test('leaves out highlighter strokes', () {
      final pen = _stroke([Offset.zero, const Offset(10, 10)]);
      final highlighter = _stroke([
        Offset.zero,
        const Offset(10, 10),
      ], toolId: .highlighter);
      expect(SelectionRasterizer.recognizableStrokes([pen, highlighter]), [
        pen,
      ]);
    });

    test('bounds include stroke widths and shapes', () {
      final line = _stroke([const Offset(100, 100), const Offset(200, 100)]);
      final lineBounds = SelectionRasterizer.bounds([line]);
      expect(lineBounds.left, lessThan(100));
      expect(lineBounds.right, greaterThan(200));
      expect(lineBounds.height, greaterThan(0));

      final circle = CircleStroke(
        color: Colors.black,
        pressureEnabled: false,
        options: StrokeOptions(size: 4),
        pageIndex: 0,
        page: const HasSize(EditorPage.defaultSize),
        toolId: .shapePen,
        center: const Offset(300, 300),
        radius: 50,
      );
      expect(
        SelectionRasterizer.bounds([circle]),
        const Rect.fromLTRB(248, 248, 352, 352),
      );
      expect(SelectionRasterizer.bounds([]), Rect.zero);
    });

    test('scales ink to the target height, within limits', () {
      expect(
        SelectionRasterizer.scaleFor(const Size(200, 48)),
        closeTo(4, 1e-9),
        reason: 'small ink is scaled up to at most 4x',
      );
      expect(
        SelectionRasterizer.scaleFor(const Size(300, 96)),
        closeTo(2, 1e-9),
      );
      expect(
        SelectionRasterizer.scaleFor(const Size(100, 1000)),
        closeTo(0.25, 1e-9),
        reason: 'tall ink is scaled down to at least 0.25x',
      );
      final wide = SelectionRasterizer.scaleFor(const Size(2000, 96));
      expect(
        2000 * wide * (1 + 2 * SelectionRasterizer.paddingFraction),
        closeTo(SelectionRasterizer.maxSide, 1e-6),
        reason: 'a long line of ink is shrunk to fit maxSide',
      );
    });

    test('draws a pen that is thick for the writing thinner', () async {
      TestWidgetsFlutterBinding.ensureInitialized();

      /// A + with arms [arm] long in a pen [size] wide: the fraction of
      /// the PNG that's ink.
      Future<double> inked(double arm, double size) async {
        final strokes = [
          _stroke([const Offset(100, 100), Offset(100 + arm, 100)], size: size),
          _stroke([
            Offset(100 + arm / 2, 100 - arm / 2),
            Offset(100 + arm / 2, 100 + arm / 2),
          ], size: size),
        ];
        final decoded = img.decodePng(
          (await SelectionRasterizer.rasterize(strokes)).png,
        )!;
        var dark = 0;
        for (final pixel in decoded) {
          if (pixel.r < 128) dark++;
        }
        return dark / (decoded.width * decoded.height);
      }

      expect(
        SelectionRasterizer.maxPenSize([
          _stroke([Offset.zero, const Offset(60, 0)]),
          _stroke([Offset.zero, const Offset(0, 20)]),
          _stroke([Offset.zero, const Offset(30, 10)]),
        ]),
        closeTo(30 * SelectionRasterizer.maxPenFraction, 1e-9),
        reason: 'from the median stroke',
      );
      // A small + in a thick pen looks like a big one in a normal pen,
      // not like a blob.
      final small = await inked(20, 8);
      final big = await inked(100, 8);
      expect(small, closeTo(big, 0.05));
      expect(await inked(20, 3), closeTo(small, 0.05));
    });

    test('renders black ink on white with padding', () async {
      TestWidgetsFlutterBinding.ensureInitialized();
      final strokes = [
        _stroke([const Offset(100, 100), const Offset(160, 148)], size: 6),
        _stroke([const Offset(100, 148), const Offset(160, 100)], size: 6),
      ];
      final result = await SelectionRasterizer.rasterize(strokes);

      expect(result.bounds, SelectionRasterizer.bounds(strokes));
      final decoded = img.decodePng(result.png)!;
      expect(decoded.width, result.size.width);
      expect(decoded.height, result.size.height);
      expect(
        decoded.height,
        greaterThan(SelectionRasterizer.targetInkHeight),
        reason: 'ink is scaled to about the target height, plus padding',
      );
      expect(
        decoded.width,
        lessThanOrEqualTo(SelectionRasterizer.maxSide.ceil()),
      );

      final corner = decoded.getPixel(0, 0);
      expect([corner.r, corner.g, corner.b, corner.a], [255, 255, 255, 255]);
      final center = decoded.getPixel(decoded.width ~/ 2, decoded.height ~/ 2);
      expect(
        [center.r, center.g, center.b],
        everyElement(lessThan(64)),
        reason: 'the red strokes are drawn black where they cross',
      );
    });
  });

  test('HistoricReplace.reverse swaps the two sides', () {
    final a = _stroke([Offset.zero]);
    final b = _stroke([const Offset(1, 1)]);
    final replace = HistoricReplace(
      removedStrokes: [a],
      removedImages: const [],
      addedStrokes: [b],
      addedImages: const [],
    );
    final reversed = replace.reverse();
    expect(reversed.removedStrokes, [b]);
    expect(reversed.addedStrokes, [a]);
    expect(reversed.reverse().removedStrokes, [a]);
  });

  testGoldens('Editor: undoing a HistoricReplace is one step', (tester) async {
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

    final page = editor.coreInfo.pages.first;
    final strokes = [
      _stroke([const Offset(10, 10), const Offset(50, 30)]),
      _stroke([const Offset(10, 30), const Offset(50, 10)]),
    ];
    for (final stroke in strokes) {
      page.insertStroke(stroke);
    }
    final equation = MathEditorImage(
      id: editor.coreInfo.nextImageId++,
      assetCache: editor.coreInfo.assetCache,
      imageProvider: MemoryImage(img.encodePng(img.Image(width: 4, height: 2))),
      latex: 'x',
      pageIndex: 0,
      pageSize: page.size,
      onMoveImage: null,
      onDeleteImage: null,
      onMiscChange: null,
      newImage: false,
      dstRect: const Rect.fromLTWH(10, 10, 40, 20),
      srcRect: const Rect.fromLTWH(0, 0, 4, 2),
      naturalSize: const Size(4, 2),
    );

    // Convert: remove the strokes and add the equation in one step.
    for (final stroke in strokes) {
      page.strokes.remove(stroke);
    }
    page.images.add(equation);
    editor.history.recordChange(
      HistoricReplace(
        removedStrokes: strokes,
        removedImages: const [],
        addedStrokes: const [],
        addedImages: [equation],
      ),
    );
    await tester.pump();

    editor.undo();
    await tester.pump();
    expect(page.strokes, unorderedEquals(strokes));
    expect(page.images, isEmpty);
    expect(editor.history.canUndo, isFalse, reason: 'one undo step');

    editor.redo();
    await tester.pump();
    expect(page.strokes, isEmpty);
    expect(page.images, [equation]);
  });
}
