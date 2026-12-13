import 'dart:io';

import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_quill/flutter_quill.dart' hide EditorState;
import 'package:flutter_quill/quill_delta.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:saber/components/note_links/copy_note_link_button.dart';
import 'package:saber/components/note_links/note_link_actions.dart';
import 'package:saber/components/note_links/note_picker_dialog.dart';
import 'package:saber/data/file_manager/file_manager.dart';
import 'package:saber/data/flavor_config.dart';
import 'package:saber/data/note_links/note_links.dart';
import 'package:saber/data/routes.dart';
import 'package:saber/i18n/strings.g.dart';
import 'package:saber/pages/editor/editor.dart';
import 'package:saber/pages/home/whiteboard.dart';

/// An app with a home route showing [home], and an edit route
/// that shows which note it would open.
Widget _app(Widget home) {
  final router = GoRouter(
    routes: [
      GoRoute(path: '/', builder: (context, state) => home),
      GoRoute(
        path: RoutePaths.edit,
        builder: (context, state) =>
            Text('Editing ${state.uri.queryParameters['path']}'),
      ),
    ],
  );
  return MaterialApp.router(
    routerConfig: router,
    localizationsDelegates: const [FlutterQuillLocalizations.delegate],
  );
}

Future<void> _createNote(String path) async {
  final file = FileManager.getFile('$path${Editor.extension}');
  await file.create(recursive: true);
  await file.writeAsBytes([0]);
}

void main() {
  FlavorConfig.setup();
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() async {
    final dir = Directory.systemTemp.createTempSync('saber_links_docs_');
    await FileManager.init(
      documentsDirectory: dir.path.replaceAll('\\', '/'),
      shouldWatchRootDirectory: false,
    );
  });

  group('Link format:', () {
    test('a link holds the URL-encoded note path', () {
      expect(
        NoteLinks.linkTo('/Folder/My note'),
        'saber://note/%2FFolder%2FMy%20note',
      );
    });

    for (final path in [
      '/a',
      '/Folder/My note',
      '/odd #?&%=+ name',
      '/Ünïcode ✓/数学',
      '/trailing.dot.',
    ]) {
      test('round-trips $path', () {
        final link = NoteLinks.linkTo(path);
        expect(NoteLinks.isNoteLink(link), isTrue);
        expect(NoteLinks.pathOf(link), path);
      });
    }

    test('reads unusual but harmless forms', () {
      expect(NoteLinks.pathOf('saber://note/Folder/x'), '/Folder/x');
      expect(NoteLinks.pathOf('  SABER://NOTE/%2Fa '), '/a');
    });

    test('rejects other links', () {
      expect(NoteLinks.pathOf('https://example.com'), isNull);
      expect(NoteLinks.pathOf('saber://note/'), isNull);
      expect(NoteLinks.pathOf('saber://note/%2F'), isNull);
      expect(NoteLinks.pathOf('saber://note/%E0%A4%A'), isNull);
      expect(NoteLinks.isNoteLink('saber://other/x'), isFalse);
    });

    test('nameOf', () {
      expect(NoteLinks.nameOf('/Folder/My note'), 'My note');
      expect(NoteLinks.nameOf('/a'), 'a');
    });
  });

  group('insertNoteLink', () {
    test('inserts the note name as a link at the cursor', () async {
      final controller = QuillController.basic()
        ..replaceText(0, 0, 'See ', const TextSelection.collapsed(offset: 4));
      var changes = 0;
      final subscription = controller.changes.listen((_) => changes++);
      addTearDown(subscription.cancel);

      insertNoteLink(controller, '/Folder/Notes');

      final link = NoteLinks.linkTo('/Folder/Notes');
      expect(
        controller.document.toDelta(),
        Delta()
          ..insert('See ')
          ..insert('Notes', {'link': link})
          ..insert('\n'),
      );
      expect(controller.selection, const TextSelection.collapsed(offset: 9));
      await Future<void>.delayed(Duration.zero);
      expect(changes, 1, reason: 'one undo step');
    });

    test('turns selected text into a link', () {
      final controller = QuillController.basic()
        ..replaceText(0, 0, 'see notes', null)
        ..updateSelection(
          const TextSelection(baseOffset: 4, extentOffset: 9),
          ChangeSource.local,
        );

      insertNoteLink(controller, '/a');

      expect(
        controller.document.toDelta(),
        Delta()
          ..insert('see ')
          ..insert('notes', {'link': NoteLinks.linkTo('/a')})
          ..insert('\n'),
      );
    });

    test('appends without a valid cursor', () {
      final controller = QuillController(
        document: Document()..insert(0, 'Text'),
        selection: const TextSelection.collapsed(offset: -1),
      );
      insertNoteLink(controller, '/a');
      expect(controller.document.toPlainText(), 'Texta\n');
    });
  });

  group('noteLinkRecognizerBuilder', () {
    testWidgets('only handles links to notes', (tester) async {
      late BuildContext context;
      await tester.pumpWidget(
        Builder(
          builder: (c) {
            context = c;
            return const SizedBox();
          },
        ),
      );
      final builder = noteLinkRecognizerBuilder(context);
      final leaf = QuillText('x');

      final recognizer = builder(LinkAttribute(NoteLinks.linkTo('/a')), leaf);
      expect(recognizer, isA<TapGestureRecognizer>());
      recognizer!.dispose();
      expect(builder(const LinkAttribute('https://example.com'), leaf), isNull);
      expect(builder(Attribute.bold, leaf), isNull);
    });
  });

  group('Opening links:', () {
    Future<BuildContext> pumpHome(WidgetTester tester) async {
      late BuildContext context;
      await tester.pumpWidget(
        _app(
          Scaffold(
            body: Builder(
              builder: (c) {
                context = c;
                return const SizedBox();
              },
            ),
          ),
        ),
      );
      return context;
    }

    testWidgets('opens the linked note', (tester) async {
      await tester.runAsync(() => _createNote('/Folder/Target'));
      final context = await pumpHome(tester);

      openNoteLink(context, NoteLinks.linkTo('/Folder/Target'));
      await tester.pumpAndSettle();
      expect(find.text('Editing /Folder/Target'), findsOneWidget);
    });

    testWidgets('explains when the note is gone', (tester) async {
      final context = await pumpHome(tester);

      openNoteLink(context, NoteLinks.linkTo('/Folder/Gone'));
      await tester.pump();
      expect(find.text(t.noteLinks.missing(name: 'Gone')), findsOneWidget);
      expect(find.textContaining('Editing'), findsNothing);
    });

    testWidgets('a link to the open note does nothing', (tester) async {
      await tester.runAsync(() => _createNote('/Here'));
      final context = await pumpHome(tester);

      openNoteLink(context, NoteLinks.linkTo('/Here'), currentPath: '/Here');
      await tester.pumpAndSettle();
      expect(find.textContaining('Editing'), findsNothing);
    });

    testWidgets('tapping a link in typed text opens the note', (tester) async {
      await tester.runAsync(() => _createNote('/Target'));
      final controller = QuillController(
        document: Document.fromDelta(
          Delta()
            ..insert('Target', {'link': NoteLinks.linkTo('/Target')})
            ..insert('\n'),
        ),
        selection: const TextSelection.collapsed(offset: 0),
      );
      addTearDown(controller.dispose);

      await tester.pumpWidget(
        _app(
          Scaffold(
            body: Builder(
              builder: (context) => QuillEditor.basic(
                controller: controller,
                config: QuillEditorConfig(
                  padding: EdgeInsets.zero,
                  customRecognizerBuilder: noteLinkRecognizerBuilder(context),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tapAt(
        tester.getTopLeft(find.byType(QuillEditor)) + const Offset(8, 8),
      );
      await tester.pumpAndSettle();
      expect(find.text('Editing /Target'), findsOneWidget);
    });
  });

  group('Copy link', () {
    testWidgets('copies the link and closes the menu', (tester) async {
      final copied = <String?>[];
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        (call) async {
          if (call.method == 'Clipboard.setData') {
            copied.add((call.arguments as Map)['text'] as String?);
          }
          return null;
        },
      );
      addTearDown(
        () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
          SystemChannels.platform,
          null,
        ),
      );

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                onPressed: () => showModalBottomSheet(
                  context: context,
                  builder: (context) =>
                      const CopyNoteLinkButton(filePath: '/Folder/My note'),
                ),
                child: const Text('menu'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('menu'));
      await tester.pumpAndSettle();

      await tester.tap(find.text(t.noteLinks.copy));
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 50)),
      );
      await tester.pumpAndSettle();

      expect(find.text(t.noteLinks.copy), findsNothing, reason: 'menu closed');
      expect(find.text(t.noteLinks.copied), findsOneWidget);
      // Without the native clipboard (in tests), the plain link is copied
      expect(copied, [NoteLinks.linkTo('/Folder/My note')]);
    });

    testWidgets('not for the whiteboard', (tester) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: CopyNoteLinkButton(filePath: Whiteboard.filePath),
        ),
      );
      expect(find.byType(TextButton), findsNothing);
    });
  });

  group('Note picker', () {
    testWidgets('lists and searches notes, except the open one', (
      tester,
    ) async {
      await tester.runAsync(() async {
        await _createNote('/Physics');
        await _createNote('/School/Math homework');
        await _createNote('/Open note');
      });

      String? picked = 'not picked';
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                onPressed: () async {
                  picked = await showNotePicker(context, exclude: '/Open note');
                },
                child: const Text('pick'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('pick'));
      await tester.pump();
      // Listing files is real IO: let it run, step by step
      for (var i = 0; i < 100 && find.text('Physics').evaluate().isEmpty; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 5)),
        );
        await tester.pump();
      }
      await tester.pumpAndSettle();

      expect(find.text('Physics'), findsOneWidget);
      expect(find.text('Math homework'), findsOneWidget);
      expect(find.text('/School'), findsOneWidget);
      expect(find.text('Open note'), findsNothing);

      await tester.enterText(find.byType(TextField), 'math');
      await tester.pump();
      expect(find.text('Physics'), findsNothing);

      await tester.tap(find.text('Math homework'));
      await tester.pumpAndSettle();
      expect(picked, '/School/Math homework');
    });
  });
}
