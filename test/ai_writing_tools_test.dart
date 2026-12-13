import 'package:flutter_quill/quill_delta.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:golden_screenshot/golden_screenshot.dart';
import 'package:material_ui/material_ui.dart';
import 'package:saber/components/ai/writing_tools.dart';
import 'package:saber/components/canvas/image/editor_image.dart';
import 'package:saber/data/ai/ai_client.dart';
import 'package:saber/data/editor/editor_history.dart';
import 'package:saber/data/file_manager/file_manager.dart';
import 'package:saber/data/flavor_config.dart';
import 'package:saber/data/tools/select.dart';
import 'package:saber/i18n/strings.g.dart';
import 'package:saber/pages/editor/editor.dart';

import 'utils/test_mock_channel_handlers.dart';

/// Replies with [reply] and records what it was sent.
class _FakeAiClient implements AiClient {
  new(this.reply);

  final String reply;
  final prompts = <String>[];
  var closed = false;

  @override
  String get serviceName => 'Fake';

  @override
  int get maxInputChars => 10000;

  @override
  Future<String> complete({
    required String system,
    required String prompt,
    Map<String, dynamic>? jsonSchema,
  }) async {
    prompts.add(prompt);
    return reply;
  }

  @override
  Future<void> checkConnection() async {}

  @override
  void close() => closed = true;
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

/// Types [text] on the first page, as a separate undo step.
Future<void> _type(WidgetTester tester, EditorState editor, String text) async {
  editor.coreInfo.pages.first.quill.controller.replaceText(0, 0, text, null);
  await tester.pump();
  // Quill merges changes less than 400 ms apart into one undo step.
  await tester.runAsync(
    () => Future.delayed(const Duration(milliseconds: 500)),
  );
}

String _text(EditorState editor, int pageIndex) =>
    editor.coreInfo.pages[pageIndex].quill.controller.document.toPlainText();

void main() {
  testGoldens('inserting a summary adds a page in one undo step', (
    tester,
  ) async {
    final editor = await _pumpEditor(tester);

    WritingTools.insertResult(
      editor,
      const NoteTarget(0),
      'Short summary.\n- **first** point\n- second point',
    );
    await tester.pump();

    final page = editor.coreInfo.pages[1];
    expect(
      page.quill.controller.document.toDelta(),
      Delta()
        ..insert('Short summary.\n')
        ..insert('first', {'bold': true})
        ..insert(' point')
        ..insert('\n', {'list': 'bullet'})
        ..insert('second point')
        ..insert('\n', {'list': 'bullet'}),
    );
    expect(editor.history.peekUndo(), isA<HistoricPageInsert>());

    editor.undo();
    await tester.pump();
    expect(editor.coreInfo.pages, isNot(contains(page)));
    expect(editor.history.canUndo, isFalse);

    editor.redo();
    await tester.pump();
    expect(editor.coreInfo.pages[1], page);
  });

  testGoldens('inserts after the selected text', (tester) async {
    final editor = await _pumpEditor(tester);
    await _type(tester, editor, 'Bonjour le monde\nEnd');

    WritingTools.insertResult(
      editor,
      const TypedTarget(pageIndex: 0, start: 0, end: 16),
      'Hello world',
    );
    await tester.pump();

    expect(_text(editor, 0), 'Bonjour le monde\nHello world\n\nEnd\n');
    editor.undo();
    await tester.pump();
    expect(_text(editor, 0), 'Bonjour le monde\nEnd\n');
  });

  testGoldens('formatting is previewed, then applied in one undo step', (
    tester,
  ) async {
    final editor = await _pumpEditor(tester);
    final controller = editor.coreInfo.pages.first.quill.controller;
    await _type(tester, editor, 'shopping list apples pears');
    final client = _FakeAiClient('# Shopping list\n- apples\n- pears');

    final done = WritingTools.run(
      editor,
      WritingTool.format,
      const NoteTarget(0),
      client: client,
    );
    for (var i = 0; i < 10; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }

    expect(client.prompts.single, contains('shopping list apples pears'));
    expect(find.text(t.ai.result.formatted), findsOneWidget);
    expect(_text(editor, 0), 'shopping list apples pears\n');

    await tester.tap(find.text(t.ai.result.apply));
    await tester.pumpAndSettle();
    await done;

    expect(
      controller.document.toDelta(),
      Delta()
        ..insert('Shopping list')
        ..insert('\n', {'header': 1})
        ..insert('apples')
        ..insert('\n', {'list': 'bullet'})
        ..insert('pears')
        ..insert('\n', {'list': 'bullet'})
        ..insert('\n'),
    );
    expect(client.closed, isTrue);

    editor.undo();
    await tester.pump();
    expect(_text(editor, 0), 'shopping list apples pears\n');
  });

  testGoldens('spelling fixes check the text has not changed', (tester) async {
    final editor = await _pumpEditor(tester);
    await _type(tester, editor, 'teh cat');

    expect(
      WritingTools.replaceTypedText(
        editor,
        pageIndex: 0,
        start: 0,
        original: 'cat',
        replacement: 'dog',
      ),
      isFalse,
    );
    expect(
      WritingTools.replaceTypedText(
        editor,
        pageIndex: 0,
        start: 0,
        original: 'teh',
        replacement: 'the',
      ),
      isTrue,
    );
    await tester.pump();
    expect(_text(editor, 0), 'the cat\n');

    editor.undo();
    await tester.pump();
    expect(_text(editor, 0), 'teh cat\n');
  });

  testGoldens('translating without an AI assistant asks to set one up', (
    tester,
  ) async {
    final editor = await _pumpEditor(tester);
    await _type(tester, editor, 'Bonjour le monde');

    final done = WritingTools.run(
      editor,
      WritingTool.translate,
      const NoteTarget(0),
    );
    for (var i = 0; i < 10; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(find.text(t.ai.setup.title), findsOneWidget);
    expect(find.text(t.ai.translateDialog.title), findsNothing);

    await tester.tap(find.text(t.common.cancel));
    await tester.pumpAndSettle();
    await done;
  });

  testGoldens('translation goes to the AI assistant', (tester) async {
    final editor = await _pumpEditor(tester);
    await _type(tester, editor, 'Bonjour le monde');
    final client = _FakeAiClient('Hello world');

    final done = WritingTools.run(
      editor,
      WritingTool.translate,
      const NoteTarget(0),
      client: client,
    );
    for (var i = 0; i < 10; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    await tester.tap(find.text(t.ai.translateDialog.translate).last);
    for (var i = 0; i < 10; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }

    expect(client.prompts.single, contains('Bonjour le monde'));
    expect(find.text(t.ai.result.translation), findsOneWidget);

    Navigator.pop(tester.element(find.text(t.ai.result.translation)));
    await tester.pumpAndSettle();
    await done;
    expect(client.closed, isTrue);
  });

  test('error messages name the service', () {
    final (message, canRetry) = WritingTools.errorMessage(
      const AiUnauthorized(),
      'Claude',
    );
    expect(message, contains('Claude'));
    expect(canRetry, isFalse);
    expect(WritingTools.errorMessage(const AiRateLimited(), 'X').$2, isTrue);
  });
}
