import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:saber/components/canvas/infinite_canvas.dart';
import 'package:saber/data/file_manager/file_manager.dart';
import 'package:saber/data/flavor_config.dart';
import 'package:saber/data/tools/pen.dart';
import 'package:saber/i18n/strings.g.dart';
import 'package:saber/pages/editor/editor.dart';
import 'package:sbn/canvas_background_pattern.dart';

import 'utils/test_mock_channel_handlers.dart';

void main() {
  group('Editor: infinite canvas', () {
    late EditorState editorState;
    setUp(() async {
      TestWidgetsFlutterBinding.ensureInitialized();
      setupMockPathProvider();
      setupMockPrinting();
      setupMockWindowManager();

      FlavorConfig.setup();
      await FileManager.init();
    });
    tearDown(() => editorState.cancelAutosaveAndMarkSaved());

    testWidgets('draws anywhere on one endless page', (tester) async {
      await tester.pumpWidget(
        TranslationProvider(child: MaterialApp(home: Editor(infinite: true))),
      );
      await tester.pumpAndSettle();
      editorState = tester.state<EditorState>(find.byType(Editor));
      final coreInfo = editorState.coreInfo;

      expect(coreInfo.isInfinite, isTrue);
      expect(coreInfo.backgroundPattern, CanvasBackgroundPattern.dots);
      expect(coreInfo.pages, hasLength(1));
      expect(find.byType(InfiniteCanvas), findsOneWidget);

      // Page-only controls are hidden, and there's a zoom to fit button
      expect(find.byIcon(Icons.insert_page_break), findsNothing);
      expect(find.byIcon(Icons.grid_view), findsNothing);
      expect(find.byIcon(Icons.fit_screen), findsOneWidget);

      // Any point on screen is on the canvas, even far from the origin
      final canvasCenter = tester.getCenter(find.byType(InfiniteCanvas));
      expect(editorState.onWhichPageIsFocalPoint(canvasCenter), 0);

      // Draw a stroke at negative coordinates
      final pen = Pen.currentPen;
      editorState.currentTool = pen;
      editorState.dragPageIndex = 0;
      pen.onDragStart(const Offset(-5000, -3000), coreInfo.pages[0], 0, null);
      pen.onDragUpdate(const Offset(-4900, -2900), null);
      editorState.onDrawEnd(.new());
      await tester.pumpAndSettle();

      expect(coreInfo.pages, hasLength(1), reason: 'no extra pages added');
      expect(coreInfo.pages[0].strokes, hasLength(1));
      expect(
        coreInfo.pages[0].strokes.single.points.first,
        const Offset(-5000, -3000),
        reason: 'strokes are not clamped to page bounds',
      );

      // Undo removes the stroke without removing the page
      editorState.undo();
      await tester.pumpAndSettle();
      expect(coreInfo.pages, hasLength(1));
      expect(coreInfo.pages[0].strokes, isEmpty);
    });

    testWidgets('page-based notes are unaffected', (tester) async {
      await tester.pumpWidget(
        TranslationProvider(child: MaterialApp(home: Editor())),
      );
      await tester.pumpAndSettle();
      editorState = tester.state<EditorState>(find.byType(Editor));

      expect(editorState.coreInfo.isInfinite, isFalse);
      expect(find.byType(InfiniteCanvas), findsNothing);
      expect(find.byIcon(Icons.insert_page_break), findsOneWidget);
      expect(find.byIcon(Icons.fit_screen), findsNothing);
    });
  });
}
