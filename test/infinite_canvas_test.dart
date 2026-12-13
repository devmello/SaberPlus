import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:perfect_freehand/perfect_freehand.dart';
import 'package:saber/components/canvas/_stroke.dart';
import 'package:saber/components/canvas/infinite_canvas.dart';
import 'package:saber/data/editor/editor_core_info.dart';
import 'package:saber/data/editor/infinite_canvas_geometry.dart';
import 'package:saber/data/editor/page.dart';
import 'package:saber/data/file_manager/file_manager.dart';
import 'package:saber/data/flavor_config.dart';
import 'package:saber/data/routes.dart';
import 'package:sbn/canvas_background_pattern.dart';

import 'utils/test_mock_channel_handlers.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('InfiniteViewport', () {
    test('json round trip', () {
      const viewport = InfiniteViewport(center: Offset(-120, 3400), scale: 0.4);
      expect(InfiniteViewport.fromJson(viewport.toJson()), viewport);
    });

    test('rejects invalid json', () {
      expect(InfiniteViewport.fromJson(null), isNull);
      expect(InfiniteViewport.fromJson([1, 2]), isNull);
      expect(InfiniteViewport.fromJson([1, 2, 0]), isNull);
      expect(InfiniteViewport.fromJson([1, 2, -1]), isNull);
      expect(InfiniteViewport.fromJson(['a', 2, 1]), isNull);
    });

    test('lerp zooms geometrically', () {
      const a = InfiniteViewport(center: Offset.zero, scale: 0.25);
      const b = InfiniteViewport(center: Offset(100, 200), scale: 4);
      expect(InfiniteViewport.lerp(a, b, 0), a);
      expect(InfiniteViewport.lerp(a, b, 1).scale, moreOrLessEquals(4));

      final middle = InfiniteViewport.lerp(a, b, 0.5);
      expect(middle.center, const Offset(50, 100));
      expect(middle.scale, moreOrLessEquals(1));
    });
  });

  group('InfiniteCanvasGeometry', () {
    const viewportSize = Size(400, 800);
    final baseScale = InfiniteCanvasGeometry.baseScale(viewportSize.width);

    test('baseScale fits the text column on narrow screens', () {
      expect(baseScale, 400 / InfiniteCanvasGeometry.textColumnWidth);
      expect(InfiniteCanvasGeometry.baseScale(3000), 1);
    });

    test('matrixFor and viewportFrom are inverses', () {
      const viewport = InfiniteViewport(
        center: Offset(-2500, 780),
        scale: 0.15,
      );
      final matrix = InfiniteCanvasGeometry.matrixFor(
        viewport: viewport,
        viewportSize: viewportSize,
        baseScale: baseScale,
      );
      final roundTrip = InfiniteCanvasGeometry.viewportFrom(
        matrix: matrix,
        viewportSize: viewportSize,
        baseScale: baseScale,
      );
      expect(roundTrip.center.dx, moreOrLessEquals(viewport.center.dx));
      expect(roundTrip.center.dy, moreOrLessEquals(viewport.center.dy));
      expect(roundTrip.scale, moreOrLessEquals(viewport.scale));

      final visibleRect = InfiniteCanvasGeometry.visibleRect(
        matrix: matrix,
        viewportSize: viewportSize,
        baseScale: baseScale,
      );
      expect(visibleRect.center.dx, moreOrLessEquals(viewport.center.dx));
      expect(visibleRect.center.dy, moreOrLessEquals(viewport.center.dy));
      expect(
        visibleRect.width,
        moreOrLessEquals(viewportSize.width / viewport.scale),
      );
    });

    test('homeViewport shows the text column like a page', () {
      final home = InfiniteCanvasGeometry.homeViewport(viewportSize);
      expect(home.scale, baseScale);
      expect(home.center.dx, InfiniteCanvasGeometry.textColumnWidth / 2);

      final visibleRect = InfiniteCanvasGeometry.visibleRect(
        matrix: InfiniteCanvasGeometry.matrixFor(
          viewport: home,
          viewportSize: viewportSize,
          baseScale: baseScale,
        ),
        viewportSize: viewportSize,
        baseScale: baseScale,
      );
      expect(visibleRect.left, moreOrLessEquals(0));
      expect(
        visibleRect.right,
        moreOrLessEquals(InfiniteCanvasGeometry.textColumnWidth),
      );
      expect(visibleRect.top, lessThan(0), reason: 'gap above the text');
    });

    test('fitViewport centers content and respects the zoom limits', () {
      const content = Rect.fromLTWH(-1000, -1000, 4000, 2000);
      final fit = InfiniteCanvasGeometry.fitViewport(
        content: content,
        viewportSize: viewportSize,
        minScale: 0.01,
        maxScale: 1,
      );
      expect(fit.center, content.center);
      expect(fit.scale * content.width, lessThanOrEqualTo(viewportSize.width));

      final clampedOut = InfiniteCanvasGeometry.fitViewport(
        content: content,
        viewportSize: viewportSize,
        minScale: 0.5,
        maxScale: 1,
      );
      expect(clampedOut.scale, 0.5);

      final clampedIn = InfiniteCanvasGeometry.fitViewport(
        content: const Rect.fromLTWH(0, 0, 10, 10),
        viewportSize: viewportSize,
        minScale: 0.01,
        maxScale: 1,
      );
      expect(clampedIn.scale, 1);
    });

    test('contentBounds includes strokes, images and text', () {
      final page = EditorPage();
      addTearDown(page.dispose);
      const lineHeight = 40;

      expect(
        InfiniteCanvasGeometry.contentBounds(page, lineHeight: lineHeight),
        isNull,
      );
      expect(
        InfiniteCanvasGeometry.exportRegion(page, lineHeight: lineHeight),
        const Rect.fromLTWH(
          0,
          0,
          InfiniteCanvasGeometry.textColumnWidth,
          InfiniteCanvasGeometry.textColumnWidth *
              InfiniteCanvasGeometry.minThumbnailAspectRatio,
        ),
      );

      page.strokes.add(
        Stroke(
          color: Stroke.defaultColor,
          pressureEnabled: false,
          options: StrokeOptions(size: 4),
          pageIndex: 0,
          page: page,
          toolId: .ballpointPen,
        )..addPoints(const [Offset(-500, -300), Offset(-400, -200)]),
      );
      final strokeBounds = InfiniteCanvasGeometry.contentBounds(
        page,
        lineHeight: lineHeight,
      )!;
      expect(strokeBounds.left, closeTo(-500, 5));
      expect(strokeBounds.top, closeTo(-300, 5));
      expect(strokeBounds.right, closeTo(-400, 5));
      expect(strokeBounds.bottom, closeTo(-200, 5));

      page.quill.controller.document.insert(0, 'Hello');
      final textBounds = InfiniteCanvasGeometry.textBounds(
        page,
        lineHeight: lineHeight,
      )!;
      expect(textBounds.topLeft, Offset.zero);
      expect(textBounds.width, InfiniteCanvasGeometry.textColumnWidth);

      final allBounds = InfiniteCanvasGeometry.contentBounds(
        page,
        lineHeight: lineHeight,
      )!;
      expect(allBounds.left, strokeBounds.left);
      expect(allBounds.top, strokeBounds.top);
      expect(allBounds.right, InfiniteCanvasGeometry.textColumnWidth);
      expect(allBounds.bottom, textBounds.bottom);

      expect(
        InfiniteCanvasGeometry.exportRegion(page, lineHeight: lineHeight),
        allBounds.inflate(InfiniteCanvasGeometry.contentPadding),
      );
    });

    test('thumbnailRegion shows the top left of big canvases', () {
      final page = EditorPage();
      addTearDown(page.dispose);
      Stroke line(Offset from, Offset to) => Stroke(
        color: Stroke.defaultColor,
        pressureEnabled: false,
        options: StrokeOptions(size: 4),
        pageIndex: 0,
        page: page,
        toolId: .ballpointPen,
      )..addPoints([from, to]);

      // small content is shown whole
      page.strokes.add(line(Offset.zero, const Offset(600, 500)));
      var export = InfiniteCanvasGeometry.exportRegion(page, lineHeight: 40);
      var region = InfiniteCanvasGeometry.thumbnailRegion(page, lineHeight: 40);
      expect(region, export);

      // very wide content: the left part, with a card-friendly aspect ratio
      page.strokes
        ..clear()
        ..add(line(const Offset(-5000, 0), const Offset(5000, 0)));
      export = InfiniteCanvasGeometry.exportRegion(page, lineHeight: 40);
      region = InfiniteCanvasGeometry.thumbnailRegion(page, lineHeight: 40);
      expect(region.left, export.left);
      expect(region.width, InfiniteCanvasGeometry.maxThumbnailWidth);
      expect(
        region.height / region.width,
        moreOrLessEquals(InfiniteCanvasGeometry.minThumbnailAspectRatio),
      );

      // very tall content: the top part
      page.strokes
        ..clear()
        ..add(line(const Offset(0, -9000), const Offset(0, 9000)));
      export = InfiniteCanvasGeometry.exportRegion(page, lineHeight: 40);
      region = InfiniteCanvasGeometry.thumbnailRegion(page, lineHeight: 40);
      expect(region.topLeft, export.topLeft);
      expect(region.width, export.width);
      expect(
        region.height / region.width,
        moreOrLessEquals(InfiniteCanvasGeometry.maxThumbnailAspectRatio),
      );
    });
  });

  group('InfiniteBackgroundPainter', () {
    test('thinnedSpacing doubles the spacing as you zoom out', () {
      (double, double) thin(double screenScale) =>
          InfiniteBackgroundPainter.thinnedSpacing(
            lineHeight: 40,
            screenScale: screenScale,
            minSpacing: 10,
          );

      // zoomed in: every line, fully visible
      expect(thin(1), (40.0, 1.0));
      // 40 * 0.2 = 8px is too dense, so every other line is shown,
      // and the lines in between are fading out
      final (spacing, fineOpacity) = thin(0.2);
      expect(spacing, 80);
      expect(fineOpacity, moreOrLessEquals(0.6));
      // the in-between lines have faded out completely
      expect(thin(0.125), (80.0, 0.0));
      // spacing is always lineHeight times a power of two
      expect(thin(0.001).$1, 40.0 * 256);
      // invalid scales don't loop forever
      expect(thin(0), (40.0, 1.0));
      expect(thin(double.nan), (40.0, 1.0));
    });

    test('only supports patterns that make sense without page edges', () {
      expect(InfiniteBackgroundPainter.supportsPattern(.dots), isTrue);
      expect(InfiniteBackgroundPainter.supportsPattern(.grid), isTrue);
      expect(InfiniteBackgroundPainter.supportsPattern(.lined), isTrue);
      expect(InfiniteBackgroundPainter.supportsPattern(.none), isTrue);
      expect(InfiniteBackgroundPainter.supportsPattern(.cornell), isFalse);
      expect(InfiniteBackgroundPainter.supportsPattern(.collegeLtr), isFalse);
    });
  });

  group('Infinite canvas file format', () {
    setUpAll(() async {
      setupMockPathProvider();
      FlavorConfig.setup();
      await FileManager.init();
    });

    Future<EditorCoreInfo> roundTrip(EditorCoreInfo coreInfo) async {
      final (bson, _) = coreInfo.saveToBinary(
        currentPageIndex: 0,
        currentViewport: const InfiniteViewport(
          center: Offset(-300, 1200),
          scale: 0.3,
        ),
      );
      return EditorCoreInfo.loadFromFileContents(
        bsonBytes: bson,
        path: '/infinite_canvas_test',
        onlyFirstPage: false,
      );
    }

    EditorCoreInfo withStroke({required bool isInfinite}) {
      final coreInfo = EditorCoreInfo(
        filePath: '/infinite_canvas_test',
        isInfinite: isInfinite,
      );
      final page = EditorPage();
      coreInfo.pages.add(page);
      page.strokes.add(
        Stroke(
          color: Stroke.defaultColor,
          pressureEnabled: false,
          options: StrokeOptions(size: 4),
          pageIndex: 0,
          page: page,
          toolId: .ballpointPen,
        )..addPoints(const [Offset(-800, -600), Offset(-700, -500)]),
      );
      return coreInfo;
    }

    test('infinite notes keep their viewport and single page', () async {
      final original = withStroke(isInfinite: true)..backgroundPattern = .dots;
      addTearDown(original.dispose);
      final (json, _) = original.toJson();
      expect(json['v'], EditorCoreInfo.sbnVersion);
      expect(json['inf'], isTrue);

      final loaded = await roundTrip(original);
      addTearDown(loaded.dispose);
      expect(loaded.isInfinite, isTrue);
      expect(loaded.readOnly, isFalse);
      expect(loaded.backgroundPattern, CanvasBackgroundPattern.dots);
      expect(
        loaded.initialViewport,
        const InfiniteViewport(center: Offset(-300, 1200), scale: 0.3),
      );
      expect(
        loaded.pages,
        hasLength(1),
        reason: 'no blank page should be added after the canvas',
      );
      expect(loaded.pages.single.strokes.single.points.first.dx, -800);
    });

    test('page-based notes are unchanged', () async {
      final original = withStroke(isInfinite: false);
      addTearDown(original.dispose);
      final (json, _) = original.toJson();
      expect(
        json['v'],
        EditorCoreInfo.pagedSbnVersion,
        reason: 'older versions of Saber can still edit page-based notes',
      );
      expect(json.containsKey('inf'), isFalse);
      expect(json.containsKey('vp'), isFalse);

      final loaded = await roundTrip(original);
      addTearDown(loaded.dispose);
      expect(loaded.isInfinite, isFalse);
      expect(loaded.initialViewport, isNull);
      expect(loaded.pages, hasLength(2), reason: 'blank page at the end');
    });
  });

  group('RoutePaths.editNewInfiniteCanvas', () {
    test('without a path', () {
      final uri = Uri.parse(RoutePaths.editNewInfiniteCanvas());
      expect(uri.path, RoutePaths.edit);
      expect(uri.queryParameters, {RoutePaths.infiniteQueryParameter: 'true'});
    });

    test('with a path', () {
      const path = '/My folder/Canvas & co';
      final uri = Uri.parse(RoutePaths.editNewInfiniteCanvas(path));
      expect(uri.path, RoutePaths.edit);
      expect(uri.queryParameters, {
        'path': path,
        RoutePaths.infiniteQueryParameter: 'true',
      });
    });
  });
}
