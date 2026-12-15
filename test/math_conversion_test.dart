import 'dart:async';
import 'dart:typed_data';

import 'package:bson/bson.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:golden_screenshot/golden_screenshot.dart';
import 'package:image/image.dart' as img;
import 'package:material_ui/material_ui.dart';
import 'package:perfect_freehand/perfect_freehand.dart';
import 'package:saber/components/canvas/_asset_cache.dart';
import 'package:saber/components/canvas/_stroke.dart';
import 'package:saber/components/canvas/image/editor_image.dart';
import 'package:saber/components/canvas/image/math_editor_image.dart';
import 'package:saber/components/canvas/stroke_reveal.dart';
import 'package:saber/components/math/math_answers.dart';
import 'package:saber/components/math/math_auto_converter.dart';
import 'package:saber/components/math/math_conversion.dart';
import 'package:saber/components/math/math_edit_dialog.dart';
import 'package:saber/components/math/math_solver_switch.dart';
import 'package:saber/components/math/math_typesetter.dart';
import 'package:saber/data/editor/editor_core_info.dart';
import 'package:saber/data/editor/page.dart';
import 'package:saber/data/file_manager/file_manager.dart';
import 'package:saber/data/flavor_config.dart';
import 'package:saber/data/math/handwriting_glyphs.dart';
import 'package:saber/data/math/math_lines.dart';
import 'package:saber/data/math/math_prefs.dart';
import 'package:saber/data/math/math_recognizer.dart';
import 'package:saber/data/math/png_text_chunk.dart';
import 'package:saber/data/math/selection_rasterizer.dart';
import 'package:saber/data/tools/select.dart';
import 'package:saber/i18n/strings.g.dart';
import 'package:saber/pages/editor/editor.dart';
import 'package:sbn/has_size.dart';
import 'package:sbn/tool_id.dart';

import 'utils/mock_math_recognizer.dart';
import 'utils/test_mock_channel_handlers.dart';

Stroke _stroke(
  List<Offset> points, {
  Color color = Colors.blue,
  ToolId toolId = .fountainPen,
}) {
  final stroke = Stroke(
    color: color,
    pressureEnabled: false,
    options: StrokeOptions(size: 4),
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

/// Pumps an editor. Animations are off, as in screenshots, unless
/// [animations] is true. Most tests here are about answers, so the note's
/// math solver is on unless [mathSolver] is false.
Future<EditorState> _pumpEditor(
  WidgetTester tester, {
  bool animations = false,
  bool mathSolver = true,
}) async {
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
        themeAnimationStyle: animations
            ? const AnimationStyle()
            : AnimationStyle.noAnimation,
        home: Editor(),
      ),
    ),
  );
  final editor = tester.state<EditorState>(find.byType(Editor));
  editor.coreInfo.mathSolver = mathSolver;
  addTearDown(editor.cancelAutosaveAndMarkSaved);
  addTearDown(Select.currentSelect.unselect);
  return editor;
}

/// Writes two strokes on the first page and selects them.
List<Stroke> _writeAndSelect(EditorState editor) {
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
    images: const [],
    path: Path()..addRect(const Rect.fromLTRB(90, 90, 170, 170)),
    pageIndexStart: 0,
  );
  select.doneSelecting = true;
  return strokes;
}

/// Starts a conversion. The parts that render images need real async,
/// so the conversion runs in [WidgetTester.runAsync].
Future<({Future<void> done})> _startConversion(
  WidgetTester tester,
  EditorState editor,
  MathRecognizer recognizer,
) async {
  late Future<void> conversion;
  await tester.runAsync(() async {
    conversion = MathConversion.convertSelection(
      editor,
      recognizer: recognizer,
    );
    await Future<void>.delayed(const Duration(milliseconds: 300));
  });
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 300));
  return (done: conversion);
}

/// Lets the conversion (running in real async) continue, then builds frames.
Future<void> _settle(WidgetTester tester) async {
  await tester.runAsync(
    () => Future<void>.delayed(const Duration(milliseconds: 300)),
  );
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 300));
}

void main() {
  group('MathConversion.placeEquation', () {
    const pad = MathTypesetter.defaultFontSize * MathEditorImage.paddingFactor;
    // 100 x 40 glyphs plus padding
    const equationSize = Size(100 + 2 * pad, 40 + 2 * pad);

    test('scales the glyphs to the ink height, aligned with the ink', () {
      final rect = MathConversion.placeEquation(
        inkBounds: const Rect.fromLTWH(200, 300, 150, 80),
        equationSize: equationSize,
        pageSize: EditorPage.defaultSize,
        below: false,
      );
      // scale = 80 / 40 = 2
      expect(rect.height, closeTo(equationSize.height * 2, 1e-9));
      expect(rect.width, closeTo(equationSize.width * 2, 1e-9));
      expect(rect.left, closeTo(200 - pad * 2, 1e-9));
      expect(rect.top, closeTo(300 - pad * 2, 1e-9));
    });

    test('goes below the ink when keeping the handwriting', () {
      final rect = MathConversion.placeEquation(
        inkBounds: const Rect.fromLTWH(200, 300, 150, 80),
        equationSize: equationSize,
        pageSize: EditorPage.defaultSize,
        below: true,
      );
      expect(rect.top, 380);
    });

    test('stays within the page', () {
      final rect = MathConversion.placeEquation(
        inkBounds: const Rect.fromLTWH(-50, -50, 2000, 400),
        equationSize: equationSize,
        pageSize: const Size(1000, 1400),
        below: false,
      );
      expect(rect.width, closeTo(1000, 1e-9));
      expect(rect.left, 0);
      expect(rect.top, 0);
    });

    test('stays next to the ink on an infinite canvas', () {
      final rect = MathConversion.placeEquation(
        inkBounds: const Rect.fromLTWH(-3000, -500, 2000, 80),
        equationSize: equationSize,
        pageSize: .infinite,
        below: true,
      );
      expect(rect.width, closeTo(equationSize.width * 2, 1e-9));
      expect(rect.left, closeTo(-3000 - pad * 2, 1e-9));
      expect(rect.top, -420);
    });
  });

  testWidgets('renderEquation makes a tight PNG with the LaTeX', (
    tester,
  ) async {
    final rendered = (await tester.runAsync(
      () => MathConversion.renderEquation(r'\frac{a}{b}', Colors.red),
    ))!;
    final decoded = img.decodePng(rendered.png)!;
    expect(decoded.width, rendered.pixelSize.width);
    expect(decoded.height, rendered.pixelSize.height);
    expect(
      rendered.size.width,
      lessThan(400),
      reason: 'the PNG fits the equation, not the render area',
    );
    expect(rendered.pixelSize / MathConversion.pixelRatio, rendered.size);
    expect(
      PngTextChunk.read(rendered.png, PngTextChunk.latexKeyword),
      r'\frac{a}{b}',
    );
    expect(decoded.getPixel(0, 0).a, 0, reason: 'transparent background');
  });

  group('MathEditDialog', () {
    Future<void> pumpDialog(WidgetTester tester, String latex) =>
        tester.pumpWidget(
          TranslationProvider(
            child: MaterialApp(
              home: Scaffold(
                body: MathEditDialog(initialLatex: latex, confirmLabel: 'OK'),
              ),
            ),
          ),
        );

    TextButton okButton(WidgetTester tester) =>
        tester.widget<TextButton>(find.widgetWithText(TextButton, 'OK'));

    testWidgets('previews valid LaTeX and allows confirming', (tester) async {
      await pumpDialog(tester, r'x^2');
      expect(find.byType(MathTypesetter), findsOneWidget);
      expect(okButton(tester).onPressed, isNotNull);
    });

    testWidgets('shows the error for invalid LaTeX', (tester) async {
      await pumpDialog(tester, r'x^2');
      await tester.enterText(find.byType(TextField), r'\frac{a');
      expect(
        find.byType(MathTypesetter),
        findsOneWidget,
        reason: 'the preview waits for the debounce',
      );
      await tester.pump(MathEditDialog.previewDebounce);
      expect(find.byType(MathTypesetter), findsNothing);
      expect(find.textContaining(t.math.editor.invalid), findsOneWidget);
      expect(okButton(tester).onPressed, isNull);
    });

    testWidgets('empty LaTeX cannot be confirmed', (tester) async {
      await pumpDialog(tester, '');
      expect(find.text(t.math.editor.empty), findsOneWidget);
      expect(okButton(tester).onPressed, isNull);
    });

    testWidgets('completes LaTeX commands as you type', (tester) async {
      await pumpDialog(tester, '');
      expect(find.byType(ActionChip), findsNothing);

      await tester.enterText(find.byType(TextField), r'x=\sq');
      await tester.pump();
      expect(find.widgetWithText(ActionChip, r'\sqrt[]{}'), findsOneWidget);
      await tester.tap(find.widgetWithText(ActionChip, r'\sqrt{}'));
      await tester.pump();
      final field = tester.widget<TextField>(find.byType(TextField));
      expect(field.controller!.text, r'x=\sqrt{}');
      expect(field.controller!.selection.baseOffset, 8, reason: 'in {}');
      expect(field.focusNode!.hasFocus, isTrue);
      expect(find.byType(ActionChip), findsNothing);

      await tester.enterText(find.byType(TextField), r'x=\sqrt{2}');
      await tester.pump(MathEditDialog.previewDebounce);
      expect(find.byType(MathTypesetter), findsOneWidget);
      expect(okButton(tester).onPressed, isNotNull);
    });

    testWidgets('offers one-tap fixes for uncertain symbols', (tester) async {
      await tester.pumpWidget(
        TranslationProvider(
          child: const MaterialApp(
            home: Scaffold(
              body: MathEditDialog(
                initialLatex: 'axb=c',
                tokens: [
                  MathToken(start: 0, end: 1, confidence: 0.99),
                  MathToken(
                    start: 1,
                    end: 2,
                    confidence: 0.55,
                    alternatives: [
                      MathAlternative(r'\times', 0.4),
                      MathAlternative('X', 0.03),
                    ],
                  ),
                  MathToken(
                    start: 2,
                    end: 3,
                    confidence: 0.9,
                    alternatives: [MathAlternative('6', 0.1)],
                  ),
                ],
                confirmLabel: 'OK',
              ),
            ),
          ),
        ),
      );
      expect(find.text(t.math.editor.check), findsOneWidget);
      expect(find.text('x →'), findsOneWidget);
      expect(find.text('b →'), findsNothing, reason: 'confident enough');

      await tester.tap(find.widgetWithText(ActionChip, r'\times'));
      await tester.pump();
      expect(
        tester.widget<TextField>(find.byType(TextField)).controller!.text,
        r'a\times b=c',
      );
      expect(find.text(t.math.editor.check), findsNothing);
      expect(okButton(tester).onPressed, isNotNull);
    });
  });

  group('UncertainLatexController', () {
    const x = MathToken(start: 1, end: 2, confidence: 0.5);
    const y = MathToken(start: 4, end: 5, confidence: 0.5);

    test('keeps flags in place while editing elsewhere', () {
      expect(UncertainLatexController.remap([x, y], 'axb=y', 'axb=y'), [x, y]);
      final moved = UncertainLatexController.remap([x, y], 'axb=y', 'axb+1=y');
      expect(moved.first, same(x));
      expect((moved.last.start, moved.last.end), (6, 7));
    });

    test('drops flags whose symbol was edited', () {
      expect(
        UncertainLatexController.remap([x, y], 'axb=y', 'ab=y'),
        hasLength(1),
      );
      expect(
        UncertainLatexController.remap([x, y], 'axb=y', 'aXb=y'),
        hasLength(1),
      );
      expect(UncertainLatexController.remap([x, y], 'axb=y', ''), isEmpty);
    });

    test('fixes add a space only where LaTeX needs one', () {
      String fixed(String text, MathToken flag, String alternative) =>
          (UncertainLatexController(
            text: text,
            flags: [flag],
          )..fix(flag, alternative)).text;
      expect(fixed('2x3', x, r'\times'), r'2\times3');
      expect(fixed('axb', x, r'\times'), r'a\times b');
      expect(
        fixed(r'\pi xb', const MathToken(start: 4, end: 5, confidence: 0), 'y'),
        r'\pi yb',
      );
      expect(
        fixed(r'\pi|b', const MathToken(start: 3, end: 4, confidence: 0), 'l'),
        r'\pi lb',
      );
    });
  });

  group('Automatic conversion', () {
    // It's off by default
    setUp(() {
      FlavorConfig.setup();
      mathStows.autoConvert.value = true;
    });
    tearDown(() => mathStows.autoConvert.value = false);

    // Two unknowns: not solved (see Answers), so it's converted.
    const recognized = MathRecognition(
      latex: 'x^{2}+y^{2}=1',
      confidence: 0.99,
      engine: 'mock',
    );

    MockMathRecognizer useRecognizer(List<Object> results, {Duration? delay}) {
      final recognizer = MockMathRecognizer(
        results,
        delay: delay ?? Duration.zero,
      );
      MathAutoConverter.debugRecognizer = recognizer;
      MathAnswers.debugGlyphs = HandwritingGlyphs.builtIn();
      addTearDown(() {
        MathAutoConverter.debugRecognizer = null;
        MathAnswers.debugGlyphs = null;
      });
      return recognizer;
    }

    /// Writes an X on the first page, as the pen tool would.
    List<Stroke> write(EditorState editor, {double left = 100}) {
      final page = editor.coreInfo.pages.first;
      final strokes = [
        _stroke([Offset(left, 100), Offset(left + 60, 160)]),
        _stroke([Offset(left, 160), Offset(left + 60, 100)]),
      ];
      for (final stroke in strokes) {
        editor.mathAutoConverter.onDrawStart();
        page.insertStroke(stroke);
        editor.mathAutoConverter
          ..onStrokeAdded(stroke)
          ..onNoteChanged(); // as the editor's autosave does
      }
      return strokes;
    }

    /// Waits out the pause, then lets the check finish.
    Future<void> pause(WidgetTester tester) async {
      await tester.pump(MathAutoConverter.pause);
      for (var i = 0; i < 4; i++) {
        await _settle(tester);
      }
    }

    testGoldens('converts math after a pause, in one undo step', (
      tester,
    ) async {
      final editor = await _pumpEditor(tester);
      final recognizer = useRecognizer([recognized]);
      final page = editor.coreInfo.pages.first;
      final strokes = write(editor);

      await tester.pump(MathAutoConverter.pause ~/ 2);
      expect(recognizer.inputs, isEmpty, reason: 'still writing');
      await pause(tester);
      expect(recognizer.inputs.single.strokes, strokes);
      expect(page.strokes, isEmpty);
      final equation = page.images.single as MathEditorImage;
      expect(equation.latex, 'x^{2}+y^{2}=1');
      expect(equation.color, Colors.blue);

      editor.undo();
      await tester.pump();
      expect(page.strokes, unorderedEquals(strokes));
      expect(page.images, isEmpty);

      await pause(tester);
      expect(recognizer.inputs, hasLength(1), reason: 'undone ink stays ink');
    });

    testGoldens('leaves text alone and never looks at it again', (
      tester,
    ) async {
      final editor = await _pumpEditor(tester);
      final recognizer = useRecognizer([
        const MathRecognition(latex: 'hello', confidence: 1, engine: 'mock'),
        recognized,
      ]);
      final page = editor.coreInfo.pages.first;
      final text = write(editor);
      await pause(tester);
      expect(page.strokes, text);
      expect(page.images, isEmpty);

      final math = write(editor, left: 100);
      await pause(tester);
      expect(
        recognizer.inputs.last.strokes,
        math,
        reason: 'the text is no longer a candidate, even nearby',
      );
      expect(page.strokes, text);
    });

    testGoldens('looks again when more is written next to unsure ink', (
      tester,
    ) async {
      final editor = await _pumpEditor(tester);
      final recognizer = useRecognizer([
        const MathRecognition(latex: '3x', confidence: 1, engine: 'mock'),
        recognized,
      ]);
      final page = editor.coreInfo.pages.first;
      final first = write(editor);
      await pause(tester);
      expect(page.strokes, first);

      final second = write(editor, left: 170);
      await pause(tester);
      expect(recognizer.inputs.last.strokes, [...first, ...second]);
      expect(page.strokes, isEmpty);
      expect(page.images, hasLength(1));
    });

    testGoldens('throws the result away if you start writing', (tester) async {
      final editor = await _pumpEditor(tester);
      const recognition = Duration(seconds: 3);
      final recognizer = useRecognizer([recognized], delay: recognition);
      final page = editor.coreInfo.pages.first;
      write(editor);
      await tester.pump(MathAutoConverter.pause);
      for (var i = 0; i < 3 && recognizer.inputs.isEmpty; i++) {
        await _settle(tester);
      }
      expect(recognizer.inputs, hasLength(1));

      editor.mathAutoConverter.onDrawStart(); // the pen touches down
      await tester.pump(recognition);
      await _settle(tester);
      expect(page.images, isEmpty, reason: 'discarded');
      expect(page.strokes, hasLength(2));

      await tester.pump(MathAutoConverter.pause);
      for (var i = 0; i < 3 && recognizer.inputs.length < 2; i++) {
        await _settle(tester);
      }
      expect(recognizer.inputs, hasLength(2), reason: 'tried again');
      await tester.pump(recognition);
      for (var i = 0; i < 4; i++) {
        await _settle(tester);
      }
      expect(page.images, hasLength(1));
    });

    testGoldens('ignores highlighter strokes', (tester) async {
      final editor = await _pumpEditor(tester);
      final recognizer = useRecognizer([recognized]);
      final highlight = _stroke([
        const Offset(100, 100),
        const Offset(200, 100),
      ], toolId: .highlighter);
      editor.coreInfo.pages.first.insertStroke(highlight);
      editor.mathAutoConverter.onStrokeAdded(highlight);
      await pause(tester);
      expect(recognizer.inputs, isEmpty);
    });

    test('dominantColor goes by the number of points', () {
      final blue = _stroke([Offset.zero, const Offset(1, 1)]);
      final red = _stroke([
        Offset.zero,
        const Offset(1, 1),
        const Offset(2, 2),
      ], color: Colors.red);
      expect(MathAutoConverter.dominantColor([blue, red]), Colors.red);
    });
  });

  group('Answers', () {
    MathRecognition read(String latex) =>
        MathRecognition(latex: latex, confidence: 0.99, engine: 'mock');

    MockMathRecognizer useRecognizer(List<Object> results) {
      final recognizer = MockMathRecognizer(results);
      MathAutoConverter.debugRecognizer = recognizer;
      MathAnswers.debugGlyphs = HandwritingGlyphs.builtIn();
      addTearDown(() {
        MathAutoConverter.debugRecognizer = null;
        MathAnswers.debugGlyphs = null;
      });
      return recognizer;
    }

    /// Writes an X on the first page, as the pen tool would.
    List<Stroke> write(
      EditorState editor, {
      double left = 100,
      double top = 100,
    }) {
      final page = editor.coreInfo.pages.first;
      final strokes = [
        _stroke([Offset(left, top), Offset(left + 60, top + 60)]),
        _stroke([Offset(left, top + 60), Offset(left + 60, top)]),
      ];
      for (final stroke in strokes) {
        editor.mathAutoConverter.onDrawStart();
        page.insertStroke(stroke);
        editor.mathAutoConverter
          ..onStrokeAdded(stroke)
          ..onNoteChanged(); // as the editor's autosave does
      }
      return strokes;
    }

    Future<void> pause(WidgetTester tester) async {
      await tester.pump(MathAutoConverter.pause);
      for (var i = 0; i < 4; i++) {
        await _settle(tester);
      }
    }

    /// Writes an = on the first page, as the pen tool would.
    List<Stroke> writeEquals(EditorState editor, {double left = 170}) {
      final page = editor.coreInfo.pages.first;
      final strokes = [
        _stroke([Offset(left, 120), Offset(left + 50, 120)]),
        _stroke([Offset(left, 140), Offset(left + 50, 140)]),
      ];
      for (final stroke in strokes) {
        editor.mathAutoConverter.onDrawStart();
        page.insertStroke(stroke);
        editor.mathAutoConverter
          ..onStrokeAdded(stroke)
          ..onNoteChanged(); // as the editor's autosave does
      }
      return strokes;
    }

    MathNoteLine lineOf(EditorPage page, List<Stroke> ink) =>
        MathNoteLines.of(page)
            .singleWhere((line) => line.strokes.contains(ink.first));

    testGoldens('writes the answer after =, keeping the ink', (tester) async {
      final editor = await _pumpEditor(tester);
      useRecognizer([read(r'12\times4=')]);
      final page = editor.coreInfo.pages.first;
      final ink = write(editor);
      await pause(tester);

      final line = MathNoteLines.of(page).single;
      expect(line.shown, '48');
      expect(line.answer, isNotEmpty);
      expect(page.images, isEmpty);
      expect(page.strokes, hasLength(ink.length + line.answer.length));
      expect(page.strokes, containsAll([...ink, ...line.answer]));
      final inkBounds = SelectionRasterizer.bounds(ink);
      final answerBounds = SelectionRasterizer.bounds(line.answer);
      expect(answerBounds.left, greaterThan(inkBounds.right));
      expect(answerBounds.height, lessThan(inkBounds.height * 1.5));
      expect(line.answer.every((s) => s.color == Colors.blue), isTrue);
      expect(editor.history.canUndo, isFalse, reason: 'not an undo step');
      expect(editor.history.isCurrentStateSaved, isFalse, reason: 'saved');
    });

    testGoldens('sizes the answer by the median digit, not the biggest', (
      tester,
    ) async {
      final editor = await _pumpEditor(tester);
      useRecognizer([read('711=')]);
      final page = editor.coreInfo.pages.first;
      // A 7 twice as tall as the 1s.
      final ink = [
        _stroke(const [Offset(100, 40), Offset(130, 40), Offset(110, 160)]),
        _stroke(const [Offset(150, 100), Offset(150, 160)]),
        _stroke(const [Offset(170, 100), Offset(170, 160)]),
        _stroke(const [Offset(190, 125), Offset(230, 125)]),
        _stroke(const [Offset(190, 140), Offset(230, 140)]),
      ];
      for (final stroke in ink) {
        editor.mathAutoConverter.onDrawStart();
        page.insertStroke(stroke);
        editor.mathAutoConverter.onStrokeAdded(stroke);
      }
      await pause(tester);

      final line = MathNoteLines.of(page).single;
      expect(line.shown, '711');
      final answer = SelectionRasterizer.bounds(line.answer);
      expect(answer.height, closeTo(60, 10), reason: 'as tall as the 1s');
    });

    testGoldens('removes the answer with its line, and brings it back', (
      tester,
    ) async {
      final editor = await _pumpEditor(tester);
      useRecognizer([read('2+3=')]);
      final page = editor.coreInfo.pages.first;
      final ink = write(editor);
      await pause(tester);
      final first = MathNoteLines.of(page).single.answer;
      expect(first, isNotEmpty);

      page.strokes.removeWhere(ink.contains); // e.g. lasso and delete
      editor.autosaveAfterDelay();
      await _settle(tester);
      expect(page.strokes, isNot(containsAll(first)));
      expect(page.strokes.where((s) => !ink.contains(s)), isEmpty);

      ink.forEach(page.insertStroke); // undo
      editor.autosaveAfterDelay();
      await _settle(tester);
      final line = MathNoteLines.of(page).single;
      expect(line.shown, '5');
      expect(page.strokes, hasLength(ink.length + line.answer.length));

      first.forEach(page.insertStroke); // undo again: the old answer
      editor.autosaveAfterDelay();
      await _settle(tester);
      expect(page.strokes, hasLength(ink.length + line.answer.length));
    });

    testGoldens('uses variables, and updates answers when they change', (
      tester,
    ) async {
      final editor = await _pumpEditor(tester);
      final recognizer = useRecognizer([
        read('x=5'),
        read('x^{2}+1='),
        read('x=7'),
      ]);
      final page = editor.coreInfo.pages.first;
      final definition = write(editor);
      await pause(tester);
      final calculation = write(editor, top: 300);
      await pause(tester);
      expect(lineOf(page, definition).answer, isEmpty);
      expect(lineOf(page, calculation).shown, '26');
      expect(editor.mathAutoConverter.variables, {'x': 5});

      final edit = write(editor, left: 170);
      await pause(tester);
      expect(recognizer.inputs.last.strokes, [...definition, ...edit]);
      expect(MathNoteLines.of(page), hasLength(2));
      expect(lineOf(page, calculation).shown, '50');
      expect(editor.mathAutoConverter.variables, {'x': 7});
    });

    testGoldens('reads a partly erased line again', (tester) async {
      final editor = await _pumpEditor(tester);
      final recognizer = useRecognizer([read('12+1='), read('2+1=')]);
      final page = editor.coreInfo.pages.first;
      final ink = write(editor);
      await pause(tester);
      expect(MathNoteLines.of(page).single.shown, '13');

      page.strokes.remove(ink.first); // erased
      editor.autosaveAfterDelay();
      await pause(tester);
      expect(recognizer.inputs.last.strokes, [ink.last]);
      final line = MathNoteLines.of(page).single;
      expect(line.strokes, [ink.last]);
      expect(line.shown, '3');
      expect(page.strokes, hasLength(1 + line.answer.length));
    });

    testGoldens('reads a line again when undo puts strokes next to it', (
      tester,
    ) async {
      final editor = await _pumpEditor(tester);
      final recognizer = useRecognizer([read('2+3='), read('2+3+1=')]);
      final page = editor.coreInfo.pages.first;
      final ink = write(editor);
      await pause(tester);
      expect(MathNoteLines.of(page).single.shown, '5');

      final back = _stroke([const Offset(170, 100), const Offset(230, 160)]);
      page.insertStroke(back); // e.g. undoing an erase: no onStrokeAdded
      editor.autosaveAfterDelay();
      await pause(tester);
      expect(recognizer.inputs.last.strokes, unorderedEquals([...ink, back]));
      expect(MathNoteLines.of(page).single.shown, '6');
    });

    testGoldens('keeps a calculation ink when you write your own answer', (
      tester,
    ) async {
      final editor = await _pumpEditor(tester);
      useRecognizer([read('2+3='), read('2+3=5')]);
      final page = editor.coreInfo.pages.first;
      final ink = write(editor);
      await pause(tester);
      expect(MathNoteLines.of(page).single.shown, '5');

      final own = write(editor, left: 170);
      await pause(tester);
      expect(MathNoteLines.hasLines(page), isFalse);
      expect(page.strokes, unorderedEquals([...ink, ...own]));
      expect(page.images, isEmpty, reason: 'not converted either');
    });

    /// Lets a read started by a timer reach [recognizer], without moving
    /// the clock (unlike [_settle]).
    Future<void> startRead(
      WidgetTester tester,
      MockMathRecognizer recognizer,
    ) async {
      final before = recognizer.inputs.length;
      for (var i = 0; i < 10 && recognizer.inputs.length == before; i++) {
        await tester.pump(Duration.zero); // fires timers due now
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 100)),
        );
      }
      await tester.pump();
    }

    testGoldens('reads the line at the =, and answers after a short pause', (
      tester,
    ) async {
      final editor = await _pumpEditor(tester);
      final recognizer = useRecognizer([read('1+1=')]);
      final page = editor.coreInfo.pages.first;
      write(editor);
      await tester.pump(MathAutoConverter.answerPause);
      expect(recognizer.inputs, isEmpty, reason: 'no = yet');

      writeEquals(editor);
      await startRead(tester, recognizer);
      expect(recognizer.inputs, hasLength(1), reason: 'read at once');
      await tester.pump(
        MathAutoConverter.answerPause - const Duration(milliseconds: 100),
      );
      expect(
        MathNoteLines.hasLines(page),
        isFalse,
        reason: 'time to write your own answer',
      );

      await tester.pump(const Duration(milliseconds: 100));
      for (var i = 0; i < 4; i++) {
        await _settle(tester);
      }
      expect(recognizer.inputs, hasLength(1));
      expect(MathNoteLines.of(page).single.shown, '2');
    });

    testGoldens('drops the early answer if you write on after the =', (
      tester,
    ) async {
      final editor = await _pumpEditor(tester);
      final recognizer = useRecognizer([read('1+1='), read('1+1=2')]);
      final page = editor.coreInfo.pages.first;
      final ink = [...write(editor), ...writeEquals(editor)];
      await startRead(tester, recognizer);
      expect(recognizer.inputs, hasLength(1));

      final own = write(editor, left: 230); // before the pause is over
      await pause(tester);
      expect(recognizer.inputs, hasLength(2), reason: 'read with yours');
      expect(MathNoteLines.hasLines(page), isFalse);
      expect(page.strokes, unorderedEquals([...ink, ...own]));
    });

    testGoldens('reads at once after an = written during another read', (
      tester,
    ) async {
      final editor = await _pumpEditor(tester);
      const recognition = Duration(seconds: 1);
      final recognizer = MockMathRecognizer([
        read('1+1'),
        read('1+1='),
      ], delay: recognition);
      MathAutoConverter.debugRecognizer = recognizer;
      MathAnswers.debugGlyphs = HandwritingGlyphs.builtIn();
      addTearDown(() {
        MathAutoConverter.debugRecognizer = null;
        MathAnswers.debugGlyphs = null;
      });
      final page = editor.coreInfo.pages.first;
      write(editor);
      await tester.pump(MathAutoConverter.pause);
      await startRead(tester, recognizer);
      expect(recognizer.inputs, hasLength(1), reason: 'you paused before =');

      writeEquals(editor); // while the line is being read
      await tester.pump(recognition); // that read is thrown away
      await startRead(tester, recognizer);
      expect(recognizer.inputs, hasLength(2), reason: 'not after a pause');

      await tester.pump(recognition);
      for (var i = 0; i < 4; i++) {
        await _settle(tester);
      }
      expect(MathNoteLines.of(page).single.shown, '2');
    });

    testGoldens('reads a stroke that ends while the line is being read', (
      tester,
    ) async {
      final editor = await _pumpEditor(tester);
      final reads = [for (var i = 0; i < 3; i++) Completer<MathRecognition>()];
      final recognizer = useRecognizer(reads);
      final page = editor.coreInfo.pages.first;
      final ink = [...write(editor), ...writeEquals(editor)];
      await startRead(tester, recognizer);
      expect(recognizer.inputs, hasLength(1), reason: 'read at the =');

      // A slow 9: the pen is down through the next read.
      editor.mathAutoConverter.onDrawStart();
      reads[0].complete(read('2x=')); // thrown away
      await _settle(tester);
      await tester.pump(MathAutoConverter.pause);
      await startRead(tester, recognizer);
      expect(recognizer.inputs, hasLength(2), reason: 'read with the pen down');

      final nine = _stroke([const Offset(240, 100), const Offset(240, 160)]);
      page.insertStroke(nine);
      editor
          .mathAutoConverter // during that read
        ..onStrokeAdded(nine)
        ..onNoteChanged();
      await tester.pump(MathAutoConverter.pause);
      reads[1].complete(read('2x='));
      for (var i = 0; i < 2; i++) {
        await _settle(tester);
      }
      expect(lineOf(page, ink).latex, '2x=', reason: 'that read ended');
      await startRead(tester, recognizer);
      expect(recognizer.inputs, hasLength(3), reason: 'the 9 is read');
      expect(recognizer.inputs.last.strokes, unorderedEquals([...ink, nine]));

      reads[2].complete(read('2x=9'));
      for (var i = 0; i < 4; i++) {
        await _settle(tester);
      }
      final line = lineOf(page, ink);
      expect(line.latex, '2x=9');
      expect(line.shown, 'x = 4.5');
    });

    testGoldens('waits the whole pause after an = when converting', (
      tester,
    ) async {
      final editor = await _pumpEditor(tester);
      mathStows.autoConvert.value = true;
      addTearDown(() => mathStows.autoConvert.value = false);
      final recognizer = useRecognizer([read('1+1=')]);
      write(editor);
      writeEquals(editor);
      await tester.pump(MathAutoConverter.answerPause);
      expect(recognizer.inputs, isEmpty, reason: 'it may be half an equation');
      await pause(tester);
      expect(recognizer.inputs, hasLength(1));
    });

    testGoldens('writes nothing if you start your own answer first', (
      tester,
    ) async {
      final editor = await _pumpEditor(tester);
      const recognition = Duration(seconds: 3);
      final recognizer = MockMathRecognizer([
        read('2+3='),
        read('2+3=5'),
      ], delay: recognition);
      MathAutoConverter.debugRecognizer = recognizer;
      MathAnswers.debugGlyphs = HandwritingGlyphs.builtIn();
      addTearDown(() {
        MathAutoConverter.debugRecognizer = null;
        MathAnswers.debugGlyphs = null;
      });
      final page = editor.coreInfo.pages.first;
      final ink = write(editor);
      await tester.pump(MathAutoConverter.pause);
      for (var i = 0; i < 3 && recognizer.inputs.isEmpty; i++) {
        await _settle(tester);
      }
      expect(recognizer.inputs, hasLength(1));

      // You write the answer while it's still being worked out
      final own = write(editor, left: 170);
      await tester.pump(recognition);
      await _settle(tester);
      expect(MathNoteLines.hasLines(page), isFalse, reason: 'discarded');

      await tester.pump(MathAutoConverter.pause);
      for (var i = 0; i < 3 && recognizer.inputs.length < 2; i++) {
        await _settle(tester);
      }
      await tester.pump(recognition);
      for (var i = 0; i < 4; i++) {
        await _settle(tester);
      }
      expect(recognizer.inputs, hasLength(2), reason: 'read with yours');
      expect(MathNoteLines.hasLines(page), isFalse);
      expect(
        page.strokes,
        unorderedEquals([...ink, ...own]),
        reason: 'your answer, and none of ours',
      );
    });

    testGoldens('never writes an answer over your ink', (tester) async {
      final editor = await _pumpEditor(tester);
      useRecognizer([read(r'12\times4=')]);
      final page = editor.coreInfo.pages.first;
      // Written earlier, where the answer would go, and on the next line
      final earlier = [
        _stroke([const Offset(180, 110), const Offset(230, 150)]),
        _stroke([const Offset(100, 210), const Offset(160, 250)]),
      ];
      earlier.forEach(page.insertStroke);
      final ink = write(editor);
      await pause(tester);

      final line = MathNoteLines.of(page).single;
      expect(line.shown, isNull);
      expect(line.answer, isEmpty);
      expect(page.strokes, unorderedEquals([...ink, ...earlier]));
    });

    testGoldens('answers a calculation on its line, after the =', (
      tester,
    ) async {
      final editor = await _pumpEditor(tester);
      useRecognizer([read(r'12\times4=')]);
      final page = editor.coreInfo.pages.first;
      final ink = write(editor);
      await pause(tester);

      final line = MathNoteLines.of(page).single;
      expect(line.shown, '48');
      final inkBounds = SelectionRasterizer.bounds(ink);
      final answer = SelectionRasterizer.bounds(line.answer);
      expect(answer.left, greaterThan(inkBounds.right));
      expect(answer.top, lessThan(inkBounds.bottom));
    });

    testGoldens("never moves a calculation's answer to the next line", (
      tester,
    ) async {
      final editor = await _pumpEditor(tester);
      useRecognizer([read(r'12\times4='), read(r'12\times4=')]);
      final page = editor.coreInfo.pages.first;
      // Your ink after the =
      page.insertStroke(
        _stroke([const Offset(180, 110), const Offset(230, 150)]),
      );
      write(editor);
      await pause(tester);
      // No room before the page's edge
      final atEdge = write(editor, left: page.size.width - 100, top: 400);
      await pause(tester);

      for (final line in MathNoteLines.of(page)) {
        expect(line.shown, isNull);
        expect(line.answer, isEmpty);
      }
      expect(lineOf(page, atEdge).latex, r'12\times4=');
    });

    testGoldens('answers a calculation with a variable on its line', (
      tester,
    ) async {
      final editor = await _pumpEditor(tester);
      useRecognizer([read('x=4'), read('x+1=')]);
      final page = editor.coreInfo.pages.first;
      write(editor);
      await pause(tester);
      final ink = write(editor, top: 300);
      await pause(tester);

      final line = lineOf(page, ink);
      expect(line.shown, '5');
      final inkBounds = SelectionRasterizer.bounds(ink);
      final answer = SelectionRasterizer.bounds(line.answer);
      expect(answer.left, greaterThan(inkBounds.right));
      expect(answer.top, lessThan(inkBounds.bottom));
    });

    testGoldens(
      'writes a solution beside the equation at the bottom of the page',
      (tester) async {
        final editor = await _pumpEditor(tester);
        useRecognizer([read('4x=8')]);
        final page = editor.coreInfo.pages.first;
        final ink = write(editor, top: page.size.height - 80);
        await pause(tester);

        final line = MathNoteLines.of(page).single;
        expect(line.shown, 'x = 2');
        final inkBounds = SelectionRasterizer.bounds(ink);
        final answer = SelectionRasterizer.bounds(line.answer);
        expect(answer.left, greaterThan(inkBounds.right));
        expect(answer.bottom, lessThanOrEqualTo(page.size.height));
      },
    );

    testGoldens('writes answers as if by hand', (tester) async {
      final editor = await _pumpEditor(tester, animations: true);
      MathAnswers.debugGlyphs = HandwritingGlyphs.builtIn();
      addTearDown(() => MathAnswers.debugGlyphs = null);
      final page = editor.coreInfo.pages.first;
      final ink = write(editor);
      var redraws = 0;
      page.addListener(() => redraws++);

      await tester.runAsync(
        () => editor.mathAutoConverter.answers.add(ink, r'12\times4='),
      );
      final answer = MathNoteLines.of(page).single.answer;
      expect(answer.length, greaterThan(1));
      expect(page.strokes, containsAll(answer), reason: 'saved whole at once');
      expect(StrokeReveal.isRevealing(answer.first), isTrue);
      expect(
        StrokeReveal.clipOf(answer.last)!.width,
        0,
        reason: 'one stroke after another',
      );

      redraws = 0;
      await tester.pump();
      await tester.pump(StrokeReveal.maxDuration);
      expect(answer.any(StrokeReveal.isRevealing), isFalse);
      expect(redraws, greaterThan(1));
    });

    testGoldens('shows answers at once if animations are off', (tester) async {
      final editor = await _pumpEditor(tester); // animations off
      MathAnswers.debugGlyphs = HandwritingGlyphs.builtIn();
      addTearDown(() => MathAnswers.debugGlyphs = null);
      final page = editor.coreInfo.pages.first;
      final ink = write(editor);

      await tester.runAsync(
        () => editor.mathAutoConverter.answers.add(ink, r'12\times4='),
      );
      final answer = MathNoteLines.of(page).single.answer;
      expect(answer, isNotEmpty);
      expect(answer.any(StrokeReveal.isRevealing), isFalse);
    });

    testGoldens('keeps lines with unknown variables without an answer', (
      tester,
    ) async {
      final editor = await _pumpEditor(tester);
      useRecognizer([read('y+1=')]);
      final page = editor.coreInfo.pages.first;
      final ink = write(editor);
      await pause(tester);
      expect(MathNoteLines.of(page).single.shown, isNull);
      expect(page.strokes, ink);
      expect(page.images, isEmpty);
    });

    testGoldens('solves an equation, writing the solution on the next line', (
      tester,
    ) async {
      final editor = await _pumpEditor(tester);
      useRecognizer([read('2x+3=7')]);
      final page = editor.coreInfo.pages.first;
      final ink = write(editor);
      await pause(tester);

      final line = MathNoteLines.of(page).single;
      expect(line.shown, 'x = 2');
      expect(page.images, isEmpty, reason: 'kept as ink');
      expect(page.strokes, hasLength(ink.length + line.answer.length));
      final inkBounds = SelectionRasterizer.bounds(ink);
      final answerBounds = SelectionRasterizer.bounds(line.answer);
      expect(answerBounds.left, closeTo(inkBounds.left, 10));
      expect(answerBounds.top, greaterThan(inkBounds.bottom));
      expect(answerBounds.top, lessThan(inkBounds.bottom + 60));
    });

    testGoldens('writes a solution beside the equation if your ink is below', (
      tester,
    ) async {
      final editor = await _pumpEditor(tester);
      useRecognizer([read('2x+3=7')]);
      final page = editor.coreInfo.pages.first;
      final below = _stroke([const Offset(100, 210), const Offset(160, 250)]);
      page.insertStroke(below);
      final ink = write(editor);
      await pause(tester);

      final line = MathNoteLines.of(page).single;
      expect(line.shown, 'x = 2');
      final inkBounds = SelectionRasterizer.bounds(ink);
      final answerBounds = SelectionRasterizer.bounds(line.answer);
      expect(answerBounds.left, greaterThan(inkBounds.right));
      expect(answerBounds.bottom, closeTo(inkBounds.bottom, 20));
    });

    testGoldens('moves a solution that you write over', (tester) async {
      final editor = await _pumpEditor(tester);
      useRecognizer([read('2x+3=7'), read('hello')]);
      final page = editor.coreInfo.pages.first;
      final ink = write(editor);
      await pause(tester);
      final line = MathNoteLines.of(page).single;
      final before = SelectionRasterizer.bounds(line.answer);
      expect(before.top, greaterThan(SelectionRasterizer.bounds(ink).bottom));

      // The next step, written where the solution is.
      final next = write(editor, top: before.top);
      await tester.pump();
      final after = SelectionRasterizer.bounds(line.answer);
      expect(line.shown, 'x = 2');
      expect(after.left, greaterThan(SelectionRasterizer.bounds(ink).right));
      expect(page.strokes, containsAll([...ink, ...next, ...line.answer]));
      await pause(tester);
      expect(line.shown, 'x = 2');
    });

    testGoldens('solves with the note\'s variables', (tester) async {
      final editor = await _pumpEditor(tester);
      useRecognizer([read('a=3'), read('ax+1=7'), read('x^{2}=9')]);
      final page = editor.coreInfo.pages.first;
      write(editor);
      await pause(tester);
      final equation = write(editor, top: 300);
      await pause(tester);
      final square = write(editor, top: 500);
      await pause(tester);
      expect(lineOf(page, equation).shown, 'x = 2');
      expect(lineOf(page, square).shown, 'x = -3, 3');
      expect(editor.mathAutoConverter.variables, {'a': 3});
    });

    testGoldens('leaves out solutions that the next step repeats', (
      tester,
    ) async {
      final editor = await _pumpEditor(tester);
      useRecognizer([read('2x+3=7'), read('2x=4'), read('x=2')]);
      final page = editor.coreInfo.pages.first;
      final first = write(editor);
      await pause(tester);
      expect(lineOf(page, first).shown, 'x = 2');

      final second = write(editor, top: 300);
      await pause(tester);
      expect(lineOf(page, first).shown, isNull);
      expect(lineOf(page, first).answer, isEmpty);
      expect(lineOf(page, second).shown, 'x = 2');

      final last = write(editor, top: 500);
      await pause(tester);
      expect(lineOf(page, second).shown, isNull);
      expect(lineOf(page, last).shown, isNull, reason: 'a definition');
      expect(page.strokes, unorderedEquals([...first, ...second, ...last]));
    });

    testGoldens('finds the next step under a line, not beside it', (
      tester,
    ) async {
      final editor = await _pumpEditor(tester);
      useRecognizer([read('2x+3=7'), read('1+1='), read('2x=4')]);
      final page = editor.coreInfo.pages.first;
      final first = write(editor);
      await pause(tester);
      final beside = write(editor, left: 600, top: 110);
      await pause(tester);
      final second = write(editor, top: 300);
      await pause(tester);

      expect(lineOf(page, beside).shown, '2');
      expect(
        lineOf(page, first).shown,
        isNull,
        reason: 'the next step repeats it',
      );
      expect(lineOf(page, second).shown, 'x = 2');
    });

    testGoldens('converts equations as before when solving is off', (
      tester,
    ) async {
      final editor = await _pumpEditor(tester);
      mathStows.autoConvert.value = true;
      addTearDown(() => mathStows.autoConvert.value = false);
      mathStows.solve.value = false;
      addTearDown(() => mathStows.solve.value = true);
      useRecognizer([read('2x+3=7')]);
      final page = editor.coreInfo.pages.first;
      write(editor);
      await pause(tester);
      expect(page.strokes, isEmpty);
      expect((page.images.single as MathEditorImage).latex, '2x+3=7');
      expect(MathNoteLines.hasLines(page), isFalse);
    });

    testGoldens('converts calculations as before when answers are off', (
      tester,
    ) async {
      final editor = await _pumpEditor(tester);
      mathStows.autoConvert.value = true;
      addTearDown(() => mathStows.autoConvert.value = false);
      mathStows.answers.value = false;
      addTearDown(() => mathStows.answers.value = true);
      useRecognizer([read(r'12\times4=')]);
      final page = editor.coreInfo.pages.first;
      write(editor);
      await pause(tester);
      expect(page.strokes, isEmpty);
      expect((page.images.single as MathEditorImage).latex, r'12\times4=');
      expect(MathNoteLines.hasLines(page), isFalse);
    });
  });

  group('Math solver switch', () {
    MathRecognition read(String latex) =>
        MathRecognition(latex: latex, confidence: 0.99, engine: 'mock');

    void useRecognizer(List<Object> results) {
      MathAutoConverter.debugRecognizer = MockMathRecognizer(results);
      MathAnswers.debugGlyphs = HandwritingGlyphs.builtIn();
      addTearDown(() {
        MathAutoConverter.debugRecognizer = null;
        MathAnswers.debugGlyphs = null;
      });
    }

    /// Writes an X on the first page, as the pen tool would.
    List<Stroke> write(EditorState editor) {
      final page = editor.coreInfo.pages.first;
      final strokes = [
        _stroke([const Offset(100, 100), const Offset(160, 160)]),
        _stroke([const Offset(100, 160), const Offset(160, 100)]),
      ];
      for (final stroke in strokes) {
        editor.mathAutoConverter.onDrawStart();
        page.insertStroke(stroke);
        editor.mathAutoConverter
          ..onStrokeAdded(stroke)
          ..onNoteChanged(); // as the editor's autosave does
      }
      return strokes;
    }

    Future<void> pause(WidgetTester tester) async {
      await tester.pump(MathAutoConverter.pause);
      for (var i = 0; i < 4; i++) {
        await _settle(tester);
      }
    }

    testGoldens('is off in a new note: nothing is answered', (tester) async {
      final editor = await _pumpEditor(tester, mathSolver: false);
      useRecognizer([read('2+3=')]);
      final page = editor.coreInfo.pages.first;
      final ink = write(editor);
      await pause(tester);

      expect(page.strokes, unorderedEquals(ink), reason: 'no answer');
      expect(MathNoteLines.hasLines(page), isFalse);
    });

    testGoldens('turned on, answers what was already written', (tester) async {
      final editor = await _pumpEditor(tester, mathSolver: false);
      useRecognizer([read('2+3=')]);
      final page = editor.coreInfo.pages.first;
      write(editor);
      await pause(tester);
      expect(MathNoteLines.hasLines(page), isFalse);

      MathSolverSwitch.set(editor, true);
      await pause(tester);

      expect(editor.coreInfo.mathSolver, isTrue);
      expect(MathNoteLines.of(page).single.shown, '5');
      expect(editor.history.canUndo, isFalse, reason: 'not an undo step');
      expect(editor.history.isCurrentStateSaved, isFalse, reason: 'saved');
    });

    testGoldens('turned off, stops answering', (tester) async {
      final editor = await _pumpEditor(tester);
      useRecognizer([read('2+3=')]);
      MathSolverSwitch.set(editor, false);
      final page = editor.coreInfo.pages.first;
      final ink = write(editor);
      await pause(tester);

      expect(editor.coreInfo.mathSolver, isFalse);
      expect(page.strokes, unorderedEquals(ink), reason: 'no answer');
    });

    testGoldens('is in the writing tools menu', (tester) async {
      final editor = await _pumpEditor(tester, mathSolver: false);
      useRecognizer([read('1')]);

      await tester.tap(find.byTooltip(t.ai.tools));
      await tester.pumpAndSettle();
      final item = find.widgetWithText(ListTile, t.math.solver.title);
      expect(item, findsOneWidget);
      expect(
        tester
            .widget<Switch>(
              find.descendant(of: item, matching: find.byType(Switch)),
            )
            .value,
        isFalse,
      );

      await tester.tap(item);
      await tester.pumpAndSettle();
      expect(editor.coreInfo.mathSolver, isTrue);
      expect(item, findsNothing, reason: 'the menu closed');

      await tester.tap(find.byTooltip(t.ai.tools));
      await tester.pumpAndSettle();
      expect(
        tester
            .widget<Switch>(
              find.descendant(
                of: find.widgetWithText(ListTile, t.math.solver.title),
                matching: find.byType(Switch),
              ),
            )
            .value,
        isTrue,
      );
    });

    testGoldens('is disabled while answers are off in settings', (
      tester,
    ) async {
      await _pumpEditor(tester, mathSolver: false);
      useRecognizer([read('1')]);
      mathStows.answers.value = false;
      addTearDown(() => mathStows.answers.value = true);

      await tester.tap(find.byTooltip(t.ai.tools));
      await tester.pumpAndSettle();
      expect(find.text(t.math.solver.offInSettings), findsOneWidget);
      expect(
        tester
            .widget<ListTile>(
              find.widgetWithText(ListTile, t.math.solver.title),
            )
            .enabled,
        isFalse,
      );
    });

    group('saved format:', () {
      Map<String, dynamic> save(EditorCoreInfo note) => BsonCodec.deserialize(
        BsonBinary.from(note.saveToBinary(currentPageIndex: null).$1),
      );

      test('off is left out, so notes don\'t change', () {
        final note = EditorCoreInfo(filePath: '/a');
        expect(note.mathSolver, isFalse);
        expect(save(note).containsKey(EditorCoreInfo.mathSolverKey), isFalse);
      });

      test('on is saved, without a newer file version', () {
        final note = EditorCoreInfo(filePath: '/a')..mathSolver = true;
        final json = save(note);
        expect(json[EditorCoreInfo.mathSolverKey], isTrue);
        expect(json['v'], EditorCoreInfo.pagedSbnVersion);
        final loaded = EditorCoreInfo.fromJson(
          json,
          filePath: '/a',
          onlyFirstPage: false,
        );
        expect(loaded.mathSolver, isTrue);
        expect(loaded.copyWith().mathSolver, isTrue);
      });

      test('notes from before load with it off', () {
        final json = save(EditorCoreInfo(filePath: '/a'))
          ..remove(EditorCoreInfo.mathSolverKey);
        final loaded = EditorCoreInfo.fromJson(
          json,
          filePath: '/a',
          onlyFirstPage: false,
        );
        expect(loaded.mathSolver, isFalse);
      });
    });
  });

  group('By default', () {
    testGoldens('math stays ink', (tester) async {
      final editor = await _pumpEditor(tester);
      expect(mathStows.autoConvert.value, isFalse);
      final recognizer = MockMathRecognizer([
        // Two unknowns: neither a calculation nor solvable
        const MathRecognition(
          latex: 'x^{2}+y^{2}=1',
          confidence: 0.99,
          engine: 'mock',
        ),
      ]);
      MathAutoConverter.debugRecognizer = recognizer;
      MathAnswers.debugGlyphs = HandwritingGlyphs.builtIn();
      addTearDown(() {
        MathAutoConverter.debugRecognizer = null;
        MathAnswers.debugGlyphs = null;
      });

      final page = editor.coreInfo.pages.first;
      final strokes = [
        _stroke([const Offset(100, 100), const Offset(160, 160)]),
        _stroke([const Offset(100, 160), const Offset(160, 100)]),
      ];
      for (final stroke in strokes) {
        editor.mathAutoConverter.onDrawStart();
        page.insertStroke(stroke);
        editor.mathAutoConverter.onStrokeAdded(stroke);
      }
      await tester.pump(MathAutoConverter.pause);
      for (var i = 0; i < 4; i++) {
        await _settle(tester);
      }

      expect(page.strokes, unorderedEquals(strokes), reason: 'still ink');
      expect(page.images, isEmpty, reason: 'no equation');
    });
  });

  group('MathNoteLines', () {
    List<Stroke> strokes(int count) => [
      for (var i = 0; i < count; i++)
        _stroke([Offset(i * 10, 0), Offset(i * 10 + 5, 5)]),
    ];

    EditorPage reload(Map<String, dynamic> json) => EditorPage.fromJson(
      json,
      inlineAssets: null,
      readOnly: false,
      fileVersion: EditorCoreInfo.sbnVersion,
      sbnPath: '/test',
      assetCache: AssetCache(),
    );

    test('saves lines by stroke index and reads them back', () {
      final page = EditorPage(strokes: strokes(6));
      MathNoteLines.of(page).add(
        MathNoteLine(
          strokes: page.strokes.sublist(1, 4),
          latex: '2+2=',
          answer: page.strokes.sublist(4),
          shown: '4',
        ),
      );
      final json = page.toJson(OrderedAssetCache());
      expect(json[MathNoteLines.key], {
        'l': [
          {
            't': '2+2=',
            's': [1, 2, 3],
            'a': [4, 5],
            'r': '4',
          },
        ],
      });

      final copy = reload(json);
      final line = MathNoteLines.of(copy).single;
      expect(line.latex, '2+2=');
      expect(line.strokes, copy.strokes.sublist(1, 4));
      expect(line.answer, copy.strokes.sublist(4));
      expect(line.shown, '4');
      expect(line.active, isTrue);
    });

    test('saves nothing without lines, and skips erased ones', () {
      final page = EditorPage(strokes: strokes(2));
      expect(page.toJson(OrderedAssetCache()), isNot(contains('mx')));
      MathNoteLines.of(page).add(
        MathNoteLine(strokes: [...page.strokes], latex: 'x=1')..active = false,
      );
      expect(page.toJson(OrderedAssetCache()), isNot(contains('mx')));
    });

    test('older notes, and lines that do not fit, load without lines', () {
      final json = EditorPage(strokes: strokes(2)).toJson(OrderedAssetCache());
      expect(MathNoteLines.hasLines(reload(json)), isFalse);
      json[MathNoteLines.key] = {
        'l': [
          {
            't': '1+1=',
            's': [0, 9],
          },
          {
            's': [0],
          },
          'nonsense',
        ],
      };
      expect(MathNoteLines.hasLines(reload(json)), isFalse);
      json[MathNoteLines.key] = 'nonsense';
      expect(MathNoteLines.hasLines(reload(json)), isFalse);
    });
  });

  group('Convert math in the editor', () {
    testGoldens('replaces the handwriting, in one undo step', (tester) async {
      final editor = await _pumpEditor(tester);
      final strokes = _writeAndSelect(editor);
      final page = editor.coreInfo.pages.first;
      final recognizer = MockMathRecognizer.latex(r'\frac{a}{b}');

      final conversion = await _startConversion(tester, editor, recognizer);
      expect(recognizer.inputs, hasLength(1));
      expect(img.decodePng(recognizer.inputs.single.png), isNotNull);
      expect(recognizer.inputs.single.strokes, strokes);

      expect(find.byType(MathEditDialog), findsOneWidget);
      expect(find.text(r'\frac{a}{b}'), findsOneWidget);
      await tester.tap(find.text(t.math.editor.insert));
      await tester.pump();
      await tester.runAsync(() => conversion.done);
      await tester.pump();

      expect(page.strokes, isEmpty);
      final equation = page.images.single as MathEditorImage;
      expect(equation.latex, r'\frac{a}{b}');
      expect(equation.color, Colors.blue, reason: 'the ink colour');
      expect(
        equation.dstRect.overlaps(const Rect.fromLTRB(100, 100, 160, 160)),
        isTrue,
      );
      expect(
        PngTextChunk.read(
          (equation.imageProvider as MemoryImage).bytes,
          PngTextChunk.latexKeyword,
        ),
        r'\frac{a}{b}',
      );

      editor.undo();
      await tester.pump();
      expect(page.strokes, unorderedEquals(strokes));
      expect(page.images, isEmpty);
      expect(editor.history.canUndo, isFalse);

      editor.redo();
      await tester.pump();
      expect(page.strokes, isEmpty);
      expect(page.images, [equation]);
    });

    testGoldens('lets you type the LaTeX if the server is unreachable', (
      tester,
    ) async {
      final editor = await _pumpEditor(tester);
      _writeAndSelect(editor);
      final page = editor.coreInfo.pages.first;
      final recognizer = MockMathRecognizer([
        const MathServerUnreachable('Connection refused'),
      ]);

      final conversion = await _startConversion(tester, editor, recognizer);
      expect(find.text(t.math.errors.title), findsOneWidget);
      expect(find.byType(MathEditDialog), findsNothing);

      await tester.tap(find.text(t.math.actions.typeLatex));
      await _settle(tester);
      expect(find.byType(MathEditDialog), findsOneWidget);

      await tester.enterText(
        find.descendant(
          of: find.byType(MathEditDialog),
          matching: find.byType(TextField),
        ),
        r'\alpha',
      );
      await tester.pump(MathEditDialog.previewDebounce);
      await tester.tap(find.text(t.math.editor.insert));
      await tester.pump();
      await tester.runAsync(() => conversion.done);
      await tester.pump();

      expect(page.strokes, isEmpty);
      expect((page.images.single as MathEditorImage).latex, r'\alpha');
    });

    testGoldens('cancelling changes nothing', (tester) async {
      final editor = await _pumpEditor(tester);
      final strokes = _writeAndSelect(editor);
      final page = editor.coreInfo.pages.first;

      final conversion = await _startConversion(
        tester,
        editor,
        MockMathRecognizer.latex('x'),
      );
      await tester.tap(find.text(t.common.cancel));
      await tester.pump();
      await tester.runAsync(() => conversion.done);

      expect(page.strokes, unorderedEquals(strokes));
      expect(page.images, isEmpty);
      expect(editor.history.canUndo, isFalse);
    });
  });
  group('Editing an equation', () {
    PngEditorImage plainImage(EditorState editor, Uint8List png) =>
        PngEditorImage(
          id: editor.coreInfo.nextImageId++,
          extension: '.png',
          assetCache: editor.coreInfo.assetCache,
          imageProvider: MemoryImage(png),
          pageIndex: 0,
          pageSize: EditorPage.defaultSize,
          onMoveImage: null,
          onDeleteImage: null,
          onMiscChange: null,
          newImage: false,
          dstRect: const Rect.fromLTWH(50, 60, 120, 40),
          srcRect: const Rect.fromLTWH(0, 0, 30, 10),
          naturalSize: const Size(30, 10),
        );

    testWidgets('latexOf reads equations and recovered PNGs', (tester) async {
      final editor = await _pumpEditor(tester);
      final png = img.encodePng(img.Image(width: 30, height: 10));
      expect(await MathConversion.latexOf(plainImage(editor, png)), isNull);
      final withLatex = PngTextChunk.write(
        png,
        PngTextChunk.latexKeyword,
        r'\beta',
      );
      expect(
        await MathConversion.latexOf(plainImage(editor, withLatex)),
        r'\beta',
      );
    });

    testGoldens('restores an equation saved as a plain image', (tester) async {
      final editor = await _pumpEditor(tester);
      final page = editor.coreInfo.pages.first;
      final png = PngTextChunk.write(
        img.encodePng(img.Image(width: 30, height: 10)),
        PngTextChunk.latexKeyword,
        r'\beta',
      );
      final old = plainImage(editor, png);
      page.images.add(old);

      late Future<void> editing;
      await tester.runAsync(() async {
        editing = MathConversion.editEquation(editor, old);
        await Future<void>.delayed(const Duration(milliseconds: 100));
      });
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.text(r'\beta'), findsOneWidget);

      await tester.enterText(
        find.descendant(
          of: find.byType(MathEditDialog),
          matching: find.byType(TextField),
        ),
        r'\beta^2',
      );
      await tester.pump(MathEditDialog.previewDebounce);
      await tester.tap(find.text(t.math.editor.save));
      await tester.pump();
      await tester.runAsync(() => editing);
      await tester.pump();

      final equation = page.images.single as MathEditorImage;
      expect(equation.latex, r'\beta^2');
      expect(equation.dstRect.topLeft, old.dstRect.topLeft);
      expect(
        equation.dstRect.height / equation.srcRect.height,
        closeTo(old.dstRect.height / old.srcRect.height, 1e-9),
        reason: 'keeps the size of the text',
      );

      editor.undo();
      await tester.pump();
      expect(page.images, [old]);
    });
  });
}
