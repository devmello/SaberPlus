import 'dart:io';

import 'package:bson/bson.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:saber/data/file_manager/file_manager.dart';
import 'package:saber/data/flavor_config.dart';
import 'package:saber/data/handwriting/handwriting_backend.dart';
import 'package:saber/data/prefs.dart';
import 'package:saber/data/search/search_indexer.dart';

import 'utils/ink_json.dart';
import 'utils/mock_handwriting_recognizer.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  FlavorConfig.setup();

  late Directory root;
  late String docs, indexDirectory;
  late MockHandwritingRecognizer recognizer;
  late SearchIndexer indexer;

  SearchIndexer newIndexer() => SearchIndexer(
    indexDirectory: indexDirectory,
    // Tests call flushWrites and save themselves.
    writeDelay: const Duration(days: 1),
    saveDelay: const Duration(days: 1),
    pauseBetweenNotes: .zero,
  );

  setUp(() async {
    root = await Directory.systemTemp.createTemp('saber-search-indexer-');
    docs = '${root.path}/docs'.replaceAll('\\', '/');
    indexDirectory = '${root.path}/index';
    await Directory(docs).create();
    await FileManager.init(
      documentsDirectory: docs,
      shouldWatchRootDirectory: false,
    );
    recognizer = MockHandwritingRecognizer(
      readings: [
        ['hello world', 'hollow word'],
        ['second line'],
        ['third line'],
      ],
    );
    HandwritingBackend.current = recognizer;
    stows.handwritingLanguage.value = '';
    indexer = newIndexer();
  });

  tearDown(() async {
    await indexer.dispose();
    stows.handwritingLanguage.value = '';
    HandwritingBackend.current = null;
    await root.delete(recursive: true);
  });

  Future<void> writeNote(
    String path, {
    String text = '',
    List<Map<String, dynamic>> strokes = const [],
  }) async {
    final file = File('$docs$path.sbn2');
    await file.parent.create(recursive: true);
    await file.writeAsBytes(
      BsonCodec.serialize({
        'v': 19,
        'z': [
          {
            'w': 1000.0,
            'h': 1400.0,
            if (text.isNotEmpty)
              'q': [
                {'insert': '$text\n'},
              ],
            if (strokes.isNotEmpty) 's': strokes,
          },
        ],
      }).byteList,
    );
  }

  Future<void> index() async {
    await indexer.refresh();
    await indexer.whenIdle();
  }

  /// Tells the indexer about changed files, like [FileManager] does.
  Future<void> notify(List<(FileOperationType, String)> changes) async {
    for (final (type, path) in changes) {
      FileManager.broadcastFileWrite(type, '$path.sbn2');
    }
    await pumpEventQueue();
    indexer.flushWrites();
    await indexer.whenIdle();
  }

  List<String> search(String query) => [
    for (final result in indexer.search(query)) result.entry.path,
  ];

  test('finds titles, typed text and handwriting', () async {
    await writeNote(
      '/folder/Lecture',
      text: 'Typed text',
      strokes: wordJson(100, 100, 3),
    );
    await writeNote('/Other');
    await index();

    expect(indexer.handwriting.value, HandwritingSearchState.ready);
    expect(indexer.pending.value, 0);
    expect(search('lecture'), ['/folder/Lecture']);
    expect(search('typed'), ['/folder/Lecture']);
    expect(search('hello'), ['/folder/Lecture']);
    expect(search('other'), ['/Other']);
    expect(recognizer.recognizedLines, hasLength(1));
    expect(recognizer.languageTags, ['en-US']);

    final result = indexer.search('hello').single;
    expect(result.snippet!.plainText, 'hello world');
  });

  test("doesn't recognize unchanged handwriting again", () async {
    await writeNote('/Lecture', strokes: wordJson(100, 100, 3));
    await index();
    expect(recognizer.recognizedLines, hasLength(1));

    // Another line, and the first line moved down.
    await writeNote(
      '/Lecture',
      strokes: [...wordJson(100, 300, 3), ...wordJson(100, 100, 2)],
    );
    await notify([(.write, '/Lecture')]);
    expect(recognizer.recognizedLines, hasLength(2));
    expect(recognizer.recognizedLines.last.strokes, hasLength(2));
    expect(search('hello'), ['/Lecture']);
    expect(search('second'), ['/Lecture']);

    // Nothing changed, so nothing is recognized.
    await index();
    expect(recognizer.recognizedLines, hasLength(2));
  });

  test('keeps the index of moved notes', () async {
    await writeNote('/Lecture', strokes: wordJson(100, 100, 3));
    await index();

    await Directory('$docs/folder').create();
    await File('$docs/Lecture.sbn2').rename('$docs/folder/Renamed.sbn2');
    await notify([(.delete, '/Lecture'), (.write, '/folder/Renamed')]);
    expect(search('hello'), ['/folder/Renamed']);

    // Moved outside of Saber, found by a full scan.
    await File('$docs/folder/Renamed.sbn2').rename('$docs/Again.sbn2');
    await index();
    expect(search('hello'), ['/Again']);
    expect(recognizer.recognizedLines, hasLength(1));
  });

  test('removes deleted notes', () async {
    await writeNote('/A', text: 'apple');
    await writeNote('/B', text: 'apple pie');
    await index();
    expect(search('apple'), unorderedEquals(['/A', '/B']));

    await File('$docs/A.sbn2').delete();
    await notify([(.delete, '/A')]);
    expect(search('apple'), ['/B']);

    await File('$docs/B.sbn2').delete();
    await index();
    expect(search('apple'), isEmpty);
    expect(indexer.entries, isEmpty);
  });

  test('indexes everything else without the handwriting model', () async {
    recognizer.modelDownloaded = false;
    await writeNote('/Lecture', text: 'Typed', strokes: wordJson(100, 100, 3));
    await index();

    expect(indexer.handwriting.value, HandwritingSearchState.modelMissing);
    expect(search('typed'), ['/Lecture']);
    expect(search('hello'), isEmpty);
    expect(recognizer.recognizedLines, isEmpty);
    expect(recognizer.downloadCount, 0);

    // The user downloads the model in the settings.
    recognizer.modelDownloaded = true;
    await index();
    expect(indexer.handwriting.value, HandwritingSearchState.ready);
    expect(search('hello'), ['/Lecture']);
  });

  test('searches text where handwriting is unsupported', () async {
    HandwritingBackend.current = MockHandwritingRecognizer(isAvailable: false);
    await writeNote('/Lecture', text: 'Typed', strokes: wordJson(100, 100, 3));
    await index();

    expect(indexer.handwriting.value, HandwritingSearchState.unsupported);
    expect(search('typed'), ['/Lecture']);
    expect(search('hello'), isEmpty);
  });

  test('recognizes handwriting again in a new language', () async {
    await writeNote('/Lecture', strokes: wordJson(100, 100, 3));
    await index();

    stows.handwritingLanguage.value = 'de-DE';
    await indexer.whenIdle();
    expect(recognizer.languageTags, ['en-US', 'de-DE']);
    expect(indexer.entries.single.handwritingLanguage, 'de-DE');
  });

  test('saves the index and loads it again', () async {
    await writeNote('/Lecture', strokes: wordJson(100, 100, 3));
    await index();
    await indexer.save();
    await indexer.dispose();

    indexer = newIndexer();
    await indexer.load();
    expect(search('hello'), ['/Lecture']);
    await index();
    expect(recognizer.recognizedLines, hasLength(1));
  });

  test('rebuilds an unreadable index', () async {
    await writeNote('/Lecture', strokes: wordJson(100, 100, 3));
    File('$indexDirectory/index.json')
      ..createSync(recursive: true)
      ..writeAsStringSync('not json');

    await index();
    expect(search('hello'), ['/Lecture']);
  });

  test('skips the whiteboard and unreadable notes', () async {
    await writeNote('/_whiteboard', text: 'secret');
    await File('$docs/Broken.sbn2').writeAsBytes([1, 2, 3]);
    await index();

    expect(search('secret'), isEmpty);
    expect(search('broken'), ['/Broken']);
  });

  test('tries failed handwriting again later', () async {
    await writeNote('/Lecture', text: 'Typed', strokes: wordJson(100, 100, 3));
    recognizer.failRecognition = true;
    await index();
    expect(search('typed'), ['/Lecture']);
    expect(search('hello'), isEmpty);

    recognizer.failRecognition = false;
    await index();
    expect(search('hello'), ['/Lecture']);
  });

  test('keeps the index while the notes folder is missing', () async {
    await writeNote('/Lecture', text: 'Typed');
    await index();
    expect(search('typed'), ['/Lecture']);

    await Directory(docs).rename('${root.path}/unmounted');
    await index();
    expect(search('typed'), ['/Lecture']);
  });
}
