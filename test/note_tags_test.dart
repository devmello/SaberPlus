import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:bson/bson.dart';
import 'package:fixnum/fixnum.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:golden_screenshot/golden_screenshot.dart';
import 'package:material_ui/material_ui.dart';
import 'package:saber/components/canvas/image/editor_image.dart';
import 'package:saber/components/canvas/save_indicator.dart';
import 'package:saber/components/tags/note_tags_section.dart';
import 'package:saber/components/tags/tag_filter.dart';
import 'package:saber/data/editor/editor_core_info.dart';
import 'package:saber/data/editor/page.dart';
import 'package:saber/data/file_manager/file_manager.dart';
import 'package:saber/data/flavor_config.dart';
import 'package:saber/data/tags/note_tags.dart';
import 'package:saber/data/tags/tag_index.dart';
import 'package:saber/data/tools/select.dart';
import 'package:saber/i18n/strings.g.dart';
import 'package:saber/pages/editor/editor.dart';

import 'utils/test_mock_channel_handlers.dart';

/// A note like the editor saves it, with some typed text so that the
/// pages (`z`) take up space before the tags.
EditorCoreInfo _note(
  String path, {
  List<String> tags = const [],
  bool infinite = false,
}) {
  final coreInfo = EditorCoreInfo(filePath: path, isInfinite: infinite)
    ..tags = tags
    ..pages = [EditorPage()];
  coreInfo.pages.first.quill.controller.document.insert(0, 'Some text ' * 50);
  return coreInfo;
}

Uint8List _bson(EditorCoreInfo coreInfo) =>
    coreInfo.saveToBinary(currentPageIndex: null).$1;

/// Writes a note file into the documents directory.
Future<File> _writeNote(String path, {List<String> tags = const []}) async {
  final file = FileManager.getFile('$path${Editor.extension}');
  await file.create(recursive: true);
  await file.writeAsBytes(_bson(_note(path, tags: tags)));
  return file;
}

Future<File> _writeBson(Map<String, dynamic> json) async {
  final file = File(
    '${Directory.systemTemp.createTempSync('saber_tags_').path}/note.sbn2',
  );
  await file.writeAsBytes(BsonCodec.serialize(json).byteList);
  return file;
}

/// Points the file manager at a new, empty documents directory.
Future<void> _useEmptyDocumentsDirectory() async {
  final dir = Directory.systemTemp.createTempSync('saber_tags_docs_');
  await FileManager.init(
    documentsDirectory: dir.path.replaceAll('\\', '/'),
    shouldWatchRootDirectory: false,
  );
}

void main() {
  FlavorConfig.setup();
  TestWidgetsFlutterBinding.ensureInitialized();

  group('NoteTags', () {
    test('normalize cleans up typed tags', () {
      expect(NoteTags.normalize('  Math  '), 'Math');
      expect(NoteTags.normalize('#physics'), 'physics');
      expect(NoteTags.normalize('## to   do '), 'to do');
      expect(NoteTags.normalize('   '), isNull);
      expect(NoteTags.normalize('###'), isNull);
      expect(NoteTags.normalize('x' * 100), 'x' * NoteTags.maxLength);
    });

    test('add and remove ignore case and duplicates', () {
      var tags = NoteTags.add(const [], 'Math');
      tags = NoteTags.add(tags, 'math');
      tags = NoteTags.add(tags, ' ');
      tags = NoteTags.add(tags, 'Physics');
      expect(tags, ['Math', 'Physics']);
      expect(NoteTags.remove(tags, 'MATH'), ['Physics']);
    });

    test('fromJson keeps only usable tags', () {
      expect(NoteTags.fromJson(['a', 3, 'A', ' b ', null, '']), ['a', 'b']);
      expect(NoteTags.fromJson('a'), isEmpty);
      expect(NoteTags.fromJson(null), isEmpty);
    });
  });

  group('Saved format:', () {
    test('tags are a root list of strings', () {
      final json = BsonCodec.deserialize(
        BsonBinary.from(_bson(_note('/a', tags: ['Math', 'To do']))),
      );
      expect(json[NoteTags.key], ['Math', 'To do']);
      // Tags don't need a newer file version
      expect(json['v'], EditorCoreInfo.pagedSbnVersion);
    });

    test('infinite canvases keep their version', () {
      final json = BsonCodec.deserialize(
        BsonBinary.from(_bson(_note('/a', tags: ['x'], infinite: true))),
      );
      expect(json[NoteTags.key], ['x']);
      expect(json['v'], EditorCoreInfo.sbnVersion);
    });

    test('notes without tags have no tags key', () {
      final json = BsonCodec.deserialize(BsonBinary.from(_bson(_note('/a'))));
      expect(json.containsKey(NoteTags.key), isFalse);
    });

    test('tags survive saving and loading', () async {
      final loaded = await EditorCoreInfo.loadFromFileContents(
        bsonBytes: _bson(_note('/a', tags: ['Math', 'Physics'])),
        path: '/a',
        onlyFirstPage: false,
      );
      expect(loaded.tags, ['Math', 'Physics']);
      expect(loaded.copyWith().tags, ['Math', 'Physics']);
      expect(
        loaded.pages.first.quill.controller.document.toPlainText(),
        startsWith('Some text'),
      );
    });

    test('notes from before tags load without tags', () async {
      final json = BsonCodec.deserialize(BsonBinary.from(_bson(_note('/a'))))
        ..remove(NoteTags.key);
      final loaded = EditorCoreInfo.fromJson(
        json,
        filePath: '/a',
        onlyFirstPage: false,
      );
      expect(loaded.tags, isEmpty);
    });
  });

  group('readFromFile', () {
    test('reads the tags of a saved note', () async {
      final file = await _writeBson(
        BsonCodec.deserialize(
          BsonBinary.from(_bson(_note('/a', tags: ['Math', 'Ünïcode ✓']))),
        ),
      );
      expect(await NoteTags.readFromFile(file), ['Math', 'Ünïcode ✓']);
    });

    test('works wherever the key is and skips every value type', () async {
      final file = await _writeBson({
        'd': 1.5,
        's': 'text',
        'o': {'nested': true},
        'bin': BsonBinary.from(Uint8List.fromList([1, 2, 3])),
        'n': null,
        'b': true,
        'i': 7,
        'l': Int64(1 << 40),
        'a': [1, 'two'],
        NoteTags.key: ['found'],
        'after': 'x',
      });
      expect(await NoteTags.readFromFile(file), ['found']);
    });

    test('returns no tags for notes without them', () async {
      final file = await _writeBson(
        BsonCodec.deserialize(BsonBinary.from(_bson(_note('/a')))),
      );
      expect(await NoteTags.readFromFile(file), isEmpty);
    });

    test('returns no tags for unreadable files', () async {
      final dir = Directory.systemTemp.createTempSync('saber_tags_');
      final empty = File('${dir.path}/empty.sbn2')..writeAsBytesSync([]);
      final garbage = File('${dir.path}/garbage.sbn2')
        ..writeAsBytesSync(utf8.encode('this is not bson at all'));
      final wrongType = await _writeBson({NoteTags.key: 'Math'});
      final truncated = File('${dir.path}/truncated.sbn2')
        ..writeAsBytesSync(_bson(_note('/a', tags: ['x'])).sublist(0, 100));

      expect(await NoteTags.readFromFile(empty), isEmpty);
      expect(await NoteTags.readFromFile(garbage), isEmpty);
      expect(await NoteTags.readFromFile(wrongType), isEmpty);
      expect(await NoteTags.readFromFile(truncated), isEmpty);
      expect(
        await NoteTags.readFromFile(File('${dir.path}/missing.sbn2')),
        isEmpty,
      );
    });
  });

  group('TagIndex', () {
    setUp(_useEmptyDocumentsDirectory);

    test('reads the tags of requested notes', () async {
      await _writeNote('/a', tags: ['Math', 'Physics']);
      await _writeNote('/folder/b', tags: ['math']);
      await _writeNote('/c');
      final index = TagIndex(useCacheFile: false);
      addTearDown(index.dispose);

      index.requestAll(['/a', '/folder/b', '/c', '/missing']);
      await index.idle;

      expect(index.tagsOf('/a'), ['Math', 'Physics']);
      expect(index.tagsOf('/c'), isEmpty);
      expect(index.tagsOf('/missing'), isEmpty);
      expect(index.tagsAmong(['/a', '/folder/b', '/c']), ['Math', 'Physics']);
      expect(index.tagsAmong(['/folder/b']), ['math']);
      expect(index.filter(['/a', '/folder/b', '/c'], 'MATH'), [
        '/a',
        '/folder/b',
      ]);
      expect(index.filter(['/a', '/c'], null), ['/a', '/c']);
    });

    test('scanAllNotes finds notes in every folder', () async {
      await _writeNote('/a', tags: ['One']);
      await _writeNote('/deep/folder/b', tags: ['Two']);
      final index = TagIndex(useCacheFile: false);
      addTearDown(index.dispose);

      await index.scanAllNotes();
      expect(index.allTags, ['One', 'Two']);
    });

    test('reads notes again when they are written or deleted', () async {
      await _writeNote('/a', tags: ['Old']);
      final index = TagIndex(useCacheFile: false);
      addTearDown(index.dispose);
      index.request('/a');
      await index.idle;
      expect(index.tagsOf('/a'), ['Old']);

      var notified = 0;
      index.addListener(() => notified++);

      await _writeNote('/a', tags: ['New']);
      FileManager.broadcastFileWrite(.write, '/a${Editor.extension}');
      await Future<void>.delayed(Duration.zero);
      await index.idle;
      expect(index.tagsOf('/a'), ['New']);
      expect(notified, 1);

      await FileManager.getFile('/a${Editor.extension}').delete();
      FileManager.broadcastFileWrite(.delete, '/a${Editor.extension}');
      await Future<void>.delayed(Duration.zero);
      expect(index.tagsOf('/a'), isEmpty);
      expect(notified, 2);
    });

    test('setTags shows new tags before the note is saved', () async {
      await _writeNote('/a', tags: ['Old']);
      final index = TagIndex(useCacheFile: false);
      addTearDown(index.dispose);
      index.setTags('/a', ['Unsaved']);
      expect(index.tagsOf('/a'), ['Unsaved']);

      // The unknown modified time makes the next check read the file
      index.request('/a');
      await index.idle;
      expect(index.tagsOf('/a'), ['Old']);
    });

    test('the cache skips reading unchanged notes', () async {
      final file = await _writeNote('/a', tags: ['Real']);
      final stat = file.statSync();
      final cacheFile = File(
        '${Directory.systemTemp.createTempSync('saber_tags_').path}'
        '/tags/index.json',
      );
      await cacheFile.parent.create(recursive: true);
      await cacheFile.writeAsString(
        jsonEncode({
          'v': 1,
          'notes': {
            '/a': {
              'm': stat.modified.millisecondsSinceEpoch,
              's': stat.size,
              't': ['Cached'],
            },
          },
        }),
      );

      final index = TagIndex(cacheFile: cacheFile);
      addTearDown(index.dispose);
      index.request('/a');
      await index.idle;
      // Same modified time and size: the file wasn't read
      expect(index.tagsOf('/a'), ['Cached']);

      // A write event always reads the file
      index.requestAll(['/a'], force: true);
      await index.idle;
      expect(index.tagsOf('/a'), ['Real']);

      await index.saveNow();
      final reloaded = TagIndex(cacheFile: cacheFile);
      addTearDown(reloaded.dispose);
      reloaded.request('/a');
      await reloaded.idle;
      expect(reloaded.tagsOf('/a'), ['Real']);
    });

    test('a corrupt cache is ignored', () async {
      await _writeNote('/a', tags: ['Real']);
      final cacheFile = File(
        '${Directory.systemTemp.createTempSync('saber_tags_').path}'
        '/index.json',
      )..writeAsStringSync('{not json');
      final index = TagIndex(cacheFile: cacheFile);
      addTearDown(index.dispose);
      index.request('/a');
      await index.idle;
      expect(index.tagsOf('/a'), ['Real']);
    });
  });

  group('Home page:', () {
    late TagIndex index;
    setUp(() async {
      await _useEmptyDocumentsDirectory();
      index = TagIndex(useCacheFile: false);
      await _writeNote('/a', tags: ['Math', 'Physics', 'Exam', 'Week 3']);
      await _writeNote('/b', tags: ['Art']);
      await _writeNote('/c');
      index.requestAll(['/a', '/b', '/c']);
      await index.idle;
    });
    tearDown(() => index.dispose());

    testWidgets('previews show a note\'s tags', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Material(
            child: Column(
              children: [
                PreviewTags(filePath: '/a', tagIndex: index),
                PreviewTags(filePath: '/c', tagIndex: index),
              ],
            ),
          ),
        ),
      );
      await tester.pump();

      expect(find.text('Math'), findsOneWidget);
      expect(find.text('Physics'), findsOneWidget);
      expect(find.text('Exam'), findsOneWidget);
      expect(find.text('Week 3'), findsNothing);
      expect(find.text(t.tags.more(n: 1)), findsOneWidget);
    });

    testWidgets('the tag row filters the notes', (tester) async {
      final selectedFiles = ValueNotifier(['/a', '/b']);
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: CustomScrollView(
              slivers: [
                TagFilter(
                  files: const ['/a', '/b', '/c'],
                  selectedFiles: selectedFiles,
                  tagIndex: index,
                  builder: (context, files) => SliverList.list(
                    children: [for (final file in files) Text('note $file')],
                  ),
                ),
              ],
            ),
          ),
        ),
      );
      await tester.pump();

      expect(find.byType(FilterChip), findsNWidgets(5));
      expect(find.text('note /c'), findsOneWidget);

      await tester.tap(find.widgetWithText(FilterChip, 'Art'));
      await tester.pump();
      expect(find.text('note /a'), findsNothing);
      expect(find.text('note /b'), findsOneWidget);
      expect(find.text('note /c'), findsNothing);
      // Hidden notes are unselected
      expect(selectedFiles.value, ['/b']);

      // Tapping the selected tag shows every note again
      await tester.tap(find.widgetWithText(FilterChip, 'Art'));
      await tester.pump();
      expect(find.text('note /a'), findsOneWidget);
      expect(find.text('note /c'), findsOneWidget);
    });

    testWidgets('no tag row without tags', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: CustomScrollView(
              slivers: [
                TagFilter(
                  files: const ['/c'],
                  tagIndex: index,
                  builder: (context, files) => SliverList.list(
                    children: [for (final file in files) Text('note $file')],
                  ),
                ),
              ],
            ),
          ),
        ),
      );
      await tester.pump();
      expect(find.byType(FilterChip), findsNothing);
      expect(find.text('note /c'), findsOneWidget);
    });
  });

  group('Editor:', () {
    Future<EditorState> pumpEditor(WidgetTester tester) async {
      setupMockPathProvider();
      setupMockPrinting();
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
      await tester.pump();
      final editor = tester.state<EditorState>(find.byType(Editor));
      addTearDown(editor.cancelAutosaveAndMarkSaved);
      addTearDown(Select.currentSelect.unselect);
      return editor;
    }

    testWidgets('setNoteTags saves the tags with the note', (tester) async {
      final editor = await pumpEditor(tester);
      expect(editor.coreInfo.tags, isEmpty);

      setNoteTags(editor, ['Math']);
      expect(editor.coreInfo.tags, ['Math']);
      expect(editor.history.isCurrentStateSaved, isFalse);
      expect(editor.savingState.value, SavingState.waitingToSave);
      expect(TagIndex.instance.tagsOf(editor.coreInfo.filePath), ['Math']);

      final json = BsonCodec.deserialize(
        BsonBinary.from(_bson(editor.coreInfo)),
      );
      expect(json[NoteTags.key], ['Math']);
    });

    testWidgets('the menu adds and removes tags', (tester) async {
      final editor = await pumpEditor(tester);

      await tester.tap(find.byIcon(Icons.more_vert));
      await tester.pumpAndSettle();
      expect(find.text(t.tags.title), findsOneWidget);
      expect(find.text(t.noteLinks.copy), findsOneWidget);

      await tester.tap(find.text(t.tags.add));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField).last, '  #Homework ');
      await tester.pump();
      await tester.tap(find.widgetWithText(TextButton, t.tags.add));
      await tester.pumpAndSettle();

      expect(editor.coreInfo.tags, ['Homework']);
      expect(find.widgetWithText(InputChip, 'Homework'), findsOneWidget);

      await tester.tap(find.byTooltip(t.tags.remove));
      await tester.pumpAndSettle();
      expect(editor.coreInfo.tags, isEmpty);
      expect(find.byType(InputChip), findsNothing);
    });
  });
}
