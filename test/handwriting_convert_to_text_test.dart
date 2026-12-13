import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:golden_screenshot/golden_screenshot.dart';
import 'package:material_ui/material_ui.dart';
import 'package:perfect_freehand/perfect_freehand.dart';
import 'package:saber/components/canvas/_stroke.dart';
import 'package:saber/data/editor/page.dart';
import 'package:saber/data/file_manager/file_manager.dart';
import 'package:saber/data/flavor_config.dart';
import 'package:saber/data/handwriting/handwriting_backend.dart';
import 'package:saber/data/prefs.dart';
import 'package:saber/data/tools/select.dart';
import 'package:saber/i18n/strings.g.dart';
import 'package:saber/pages/editor/editor.dart';
import 'package:sbn/tool_id.dart';

import 'utils/mock_handwriting_recognizer.dart';
import 'utils/test_mock_channel_handlers.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setupMockPathProvider();
  setupMockPrinting();
  FlavorConfig.setup();

  late MockHandwritingRecognizer recognizer;
  setUp(() {
    recognizer = MockHandwritingRecognizer();
    HandwritingBackend.current = recognizer;
    stows.handwritingReplaceStrokes.value = false;
    stows.handwritingLanguage.value = '';
  });
  tearDown(() => HandwritingBackend.current = null);

  Future<EditorState> pumpEditor(WidgetTester tester) async {
    await tester.runAsync(FileManager.init);
    await tester.pumpWidget(
      TranslationProvider(
        child: ScreenshotApp(
          device: GoldenScreenshotDevices.androidTablet.device,
          home: Editor(),
        ),
      ),
    );
    await tester.pump();
    final editor = tester.state<EditorState>(find.byType(Editor));
    addTearDown(editor.cancelAutosaveAndMarkSaved);
    return editor;
  }

  /// Adds a few letter-like strokes to the first page on each of the ruled
  /// lines in [ruledLines], and selects them.
  Future<List<Stroke>> writeAndSelect(
    WidgetTester tester,
    EditorState editor, {
    ToolId toolId = .fountainPen,
    List<int> ruledLines = const [0],
  }) async {
    final page = editor.coreInfo.pages.first;
    final lineHeight = editor.coreInfo.lineHeight.toDouble();
    final strokes = [
      for (final line in ruledLines)
        for (var i = 0; i < 4; i++)
          _letter(page, 100 + i * 25.0, lineHeight * (1.2 + line), toolId),
    ];
    page.strokes.addAll(strokes);

    final bottom = lineHeight * (3 + ruledLines.last);
    final select = Select.currentSelect;
    editor.currentTool = select;
    select.onDragStart(const Offset(50, 10), 0);
    select.onDragUpdate(Offset(50, bottom));
    select.onDragUpdate(Offset(400, bottom));
    select.onDragUpdate(const Offset(400, 10));
    select.onDragEnd(page.strokes, page.images);
    expect(select.selectResult.strokes, strokes);

    // onDrawEnd redraws the editor, which shows the selection bar.
    editor.dragPageIndex = 0;
    editor.onDrawEnd(ScaleEndDetails());
    await tester.pumpAndSettle();
    return strokes;
  }

  Finder convertButton() => find.byTooltip(t.handwriting.convertToText);

  String pageText(EditorState editor) =>
      editor.coreInfo.pages.first.quill.controller.document.toPlainText();

  testWidgets('converts handwriting and keeps the strokes', (tester) async {
    final editor = await pumpEditor(tester);
    final strokes = await writeAndSelect(tester, editor);

    await tester.tap(convertButton());
    await tester.pumpAndSettle();

    expect(find.text(t.handwriting.result.title), findsOneWidget);
    expect(find.widgetWithText(TextField, 'hello world'), findsOneWidget);
    expect(
      find.widgetWithText(ActionChip, 'hello wand'),
      findsOneWidget,
      reason: 'Alternatives should be offered for a single line',
    );

    await tester.tap(find.text(t.handwriting.result.insert));
    await tester.pumpAndSettle();

    expect(pageText(editor), 'hello world\n');
    expect(editor.coreInfo.pages.first.strokes, containsAll(strokes));
    expect(Select.currentSelect.doneSelecting, isFalse);

    expect(recognizer.recognizedLines, hasLength(1));
    expect(recognizer.recognizedLines.single.strokes, hasLength(4));
    expect(recognizer.languageTags.single, 'en-US');

    // One undo removes the text.
    editor.undo();
    await tester.pumpAndSettle();
    expect(pageText(editor), '\n');
    expect(editor.coreInfo.pages.first.strokes, containsAll(strokes));
  });

  testWidgets('replaces the strokes, and undo brings them back', (
    tester,
  ) async {
    stows.handwritingReplaceStrokes.value = true;
    final editor = await pumpEditor(tester);
    final strokes = await writeAndSelect(tester, editor);

    await tester.tap(convertButton());
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(ActionChip, 'hello wand'));
    await tester.pump();
    await tester.tap(find.text(t.handwriting.result.insert));
    await tester.pumpAndSettle();

    final page = editor.coreInfo.pages.first;
    expect(pageText(editor), 'hello wand\n');
    for (final stroke in strokes) {
      expect(page.strokes, isNot(contains(stroke)));
    }

    // The first undo removes the text, the second restores the strokes.
    editor.undo();
    await tester.pumpAndSettle();
    expect(pageText(editor), '\n');
    expect(page.strokes, isNot(contains(strokes.first)));

    editor.undo();
    await tester.pumpAndSettle();
    expect(page.strokes, containsAll(strokes));
  });

  testWidgets('converts several lines, passing context between them', (
    tester,
  ) async {
    recognizer.readings = [
      ['first line'],
      ['second line'],
    ];
    final editor = await pumpEditor(tester);
    await writeAndSelect(tester, editor, ruledLines: [0, 1]);

    await tester.tap(convertButton());
    await tester.pumpAndSettle();
    expect(
      find.byType(ActionChip),
      findsNothing,
      reason: 'Alternatives are only offered for a single line',
    );
    await tester.tap(find.text(t.handwriting.result.insert));
    await tester.pumpAndSettle();

    expect(recognizer.recognizedLines, hasLength(2));
    expect(recognizer.preContexts, ['', 'first line']);
    expect(pageText(editor), 'first line\nsecond line\n');
  });

  testWidgets('puts the text on the line where it was written', (tester) async {
    final editor = await pumpEditor(tester);
    await writeAndSelect(tester, editor, ruledLines: [3]);

    await tester.tap(convertButton());
    await tester.pumpAndSettle();
    await tester.tap(find.text(t.handwriting.result.insert));
    await tester.pumpAndSettle();

    expect(pageText(editor), '\n\n\nhello world\n');
  });

  testWidgets('cancelling the result changes nothing', (tester) async {
    final editor = await pumpEditor(tester);
    final strokes = await writeAndSelect(tester, editor);

    await tester.tap(convertButton());
    await tester.pumpAndSettle();
    await tester.tap(find.text(t.common.cancel));
    await tester.pumpAndSettle();

    expect(pageText(editor), '\n');
    expect(editor.coreInfo.pages.first.strokes, containsAll(strokes));
  });

  testWidgets('asks to download the model first', (tester) async {
    recognizer.modelDownloaded = false;
    recognizer.downloadGate = Completer();
    final editor = await pumpEditor(tester);
    await writeAndSelect(tester, editor);

    await tester.tap(convertButton());
    await tester.pumpAndSettle();
    expect(find.text(t.handwriting.download.title), findsOneWidget);

    await tester.tap(find.text(t.handwriting.download.confirm));
    await tester.pump();
    await tester.pump();
    expect(
      find.text(t.handwriting.download.inProgress(language: 'English (US)')),
      findsOneWidget,
      reason: 'A progress dialog should show while downloading',
    );
    expect(find.byType(LinearProgressIndicator), findsOneWidget);

    recognizer.downloadGate!.complete();
    await tester.pumpAndSettle();
    expect(recognizer.downloadCount, 1);
    expect(find.text(t.handwriting.result.title), findsOneWidget);

    await tester.tap(find.text(t.handwriting.result.insert));
    await tester.pumpAndSettle();
    expect(pageText(editor), 'hello world\n');
  });

  testWidgets('declining the download changes nothing', (tester) async {
    recognizer.modelDownloaded = false;
    final editor = await pumpEditor(tester);
    await writeAndSelect(tester, editor);

    await tester.tap(convertButton());
    await tester.pumpAndSettle();
    await tester.tap(find.text(t.common.cancel));
    await tester.pumpAndSettle();

    expect(recognizer.downloadCount, 0);
    expect(recognizer.recognizedLines, isEmpty);
    expect(pageText(editor), '\n');
  });

  testWidgets('offers a retry when the download fails', (tester) async {
    recognizer
      ..modelDownloaded = false
      ..failDownload = true;
    final editor = await pumpEditor(tester);
    await writeAndSelect(tester, editor);

    await tester.tap(convertButton());
    await tester.pumpAndSettle();
    await tester.tap(find.text(t.handwriting.download.confirm));
    await tester.pumpAndSettle();
    expect(find.text(t.handwriting.download.failed), findsOneWidget);

    // Retry, and succeed this time.
    recognizer.failDownload = false;
    await tester.tap(find.text(t.handwriting.retry));
    await tester.pumpAndSettle();
    expect(recognizer.downloadCount, 2);
    expect(find.text(t.handwriting.result.title), findsOneWidget);
  });

  testWidgets('shows an error when recognition fails', (tester) async {
    recognizer.failRecognition = true;
    final editor = await pumpEditor(tester);
    final strokes = await writeAndSelect(tester, editor);

    await tester.tap(convertButton());
    await tester.pumpAndSettle();

    expect(find.text(t.handwriting.recognitionFailed), findsOneWidget);
    expect(find.text(t.handwriting.result.title), findsNothing);
    expect(pageText(editor), '\n');
    expect(editor.coreInfo.pages.first.strokes, containsAll(strokes));
  });

  testWidgets('says so when nothing is recognized', (tester) async {
    recognizer.readings = [[]];
    final editor = await pumpEditor(tester);
    await writeAndSelect(tester, editor);

    await tester.tap(convertButton());
    await tester.pumpAndSettle();

    expect(find.text(t.handwriting.nothingRecognized), findsOneWidget);
    expect(find.text(t.handwriting.result.title), findsNothing);
  });

  testWidgets('says so when the selection has no handwriting', (tester) async {
    final editor = await pumpEditor(tester);
    await writeAndSelect(tester, editor, toolId: .highlighter);

    await tester.tap(convertButton());
    await tester.pumpAndSettle();

    expect(find.text(t.handwriting.noHandwriting), findsOneWidget);
    expect(recognizer.recognizedLines, isEmpty);
  });

  testWidgets('hides the button where recognition is unsupported', (
    tester,
  ) async {
    HandwritingBackend.current = MockHandwritingRecognizer(isAvailable: false);
    final editor = await pumpEditor(tester);
    await writeAndSelect(tester, editor);

    expect(find.byTooltip(t.editor.selectionBar.delete), findsOneWidget);
    expect(convertButton(), findsNothing);
  });
}

/// A letter-sized zigzag on [page], 20 wide and 30 tall.
Stroke _letter(EditorPage page, double x, double top, ToolId toolId) {
  final stroke = Stroke(
    color: Stroke.defaultColor,
    pressureEnabled: false,
    options: StrokeOptions(size: 3),
    pageIndex: 0,
    page: page,
    toolId: toolId,
  );
  const corners = [Offset.zero, Offset(10, 30), Offset(20, 0)];
  for (var i = 1; i < corners.length; i++) {
    for (var j = 0; j <= 5; j++) {
      final point = Offset.lerp(corners[i - 1], corners[i], j / 5)!;
      stroke.addPoint(point + Offset(x, top));
    }
  }
  return stroke..options.isComplete = true;
}
