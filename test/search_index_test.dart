import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:saber/data/search/note_search.dart';
import 'package:saber/data/search/search_index.dart';

SearchEntry entry(
  String path,
  List<SearchField> fields, {
  int modified = 0,
  int pageCount = 1,
}) => SearchEntry(
  path: path,
  modified: modified,
  size: 100,
  pageCount: pageCount,
  fields: fields,
);

void main() {
  group('SearchIndexFile', () {
    late Directory directory;
    late String path;
    setUp(() async {
      directory = await Directory.systemTemp.createTemp('saber-search-');
      path = '${directory.path}/search/index.json';
    });
    tearDown(() => directory.delete(recursive: true));

    test('reads what it wrote', () {
      SearchIndexFile.write(path, [
        SearchEntry(
          path: '/folder/note',
          modified: 1234,
          size: 56,
          pageCount: 3,
          handwritingLanguage: 'en-US',
          handwritingComplete: true,
          fields: [
            SearchField(.text, 'Typed', page: 0),
            SearchField(.handwriting, 'Written', page: 2, hash: 'abc'),
            SearchField(.tag, 'Tag'),
          ],
        ),
      ]);
      expect(File('$path.tmp').existsSync(), isFalse);

      final entries = SearchIndexFile.read(path)!;
      final read = entries.single;
      expect(read.path, '/folder/note');
      expect(read.name, 'note');
      expect(read.folder, '/folder');
      expect(read.modified, 1234);
      expect(read.size, 56);
      expect(read.pageCount, 3);
      expect(read.handwritingLanguage, 'en-US');
      expect(read.handwritingComplete, isTrue);
      expect(
        [for (final f in read.fields) (f.kind, f.page, f.text, f.hash)],
        [
          (SearchFieldKind.text, 0, 'Typed', null),
          (SearchFieldKind.handwriting, 2, 'Written', 'abc'),
          (SearchFieldKind.tag, -1, 'Tag', null),
        ],
      );
      expect(read.handwritingCache, {'abc': 'Written'});
    });

    test('returns an empty index if there is none', () {
      expect(SearchIndexFile.read(path), isEmpty);
    });

    test('deletes an unreadable index', () {
      File(path)
        ..createSync(recursive: true)
        ..writeAsStringSync('{"v": 1, "n": [');
      expect(SearchIndexFile.read(path), isNull);
      expect(File(path).existsSync(), isFalse);
    });

    test('deletes an index from another version', () {
      File(path)
        ..createSync(recursive: true)
        ..writeAsStringSync('{"v": 999, "n": []}');
      expect(SearchIndexFile.read(path), isNull);
      expect(File(path).existsSync(), isFalse);
    });

    test('skips broken entries', () {
      File(path)
        ..createSync(recursive: true)
        ..writeAsStringSync(
          '{"v": ${SearchIndexFile.version}, "n": ['
          '{"p": "/a", "m": 1, "z": 2, "f": [["t", 0, "ok"], ["?", 0, "x"]]},'
          '{"p": "no slash", "m": 1, "z": 2, "f": []},'
          '{"m": 1}'
          ']}',
        );
      final entries = SearchIndexFile.read(path)!;
      expect(entries.single.path, '/a');
      expect(entries.single.fields.single.text, 'ok');
    });
  });

  group('NoteSearch', () {
    final notes = [
      entry('/Physics', [
        SearchField(.text, 'Newton and momentum', page: 0),
      ], modified: 1),
      entry(
        '/school/Math',
        [
          SearchField(.handwriting, 'The physics of momentum', page: 1),
          SearchField(.math, r'\frac{a}{b}', page: 1),
        ],
        modified: 2,
        pageCount: 3,
      ),
      entry('/Café', [
        SearchField(.graph, 'y = 2x + 1', page: 0),
        SearchField(.tag, 'Recipes'),
      ], modified: 3),
    ];
    List<String> search(String query) => [
      for (final result in NoteSearch.run(notes, query)) result.entry.path,
    ];

    test('finds nothing for an empty query', () {
      expect(search(''), isEmpty);
      expect(search('  '), isEmpty);
    });

    test('ranks title matches first', () {
      expect(search('physics'), ['/Physics', '/school/Math']);
    });

    test('needs every word', () {
      expect(search('physics newton'), ['/Physics']);
      // Typed text counts more than handwriting.
      expect(search('momentum'), ['/Physics', '/school/Math']);
    });

    test('matches word prefixes, ignoring case and accents', () {
      expect(search('MOM'), ['/Physics', '/school/Math']);
      expect(search('cafe'), ['/Café']);
      expect(search('omentum'), isEmpty);
    });

    test('finds equations, graphs and tags', () {
      expect(search('frac'), ['/school/Math']);
      expect(search('2x'), ['/Café']);
      expect(search('recipe'), ['/Café']);
    });

    test('says what matched', () {
      final result = NoteSearch.run(notes, 'physics').last;
      expect(result.kinds, [SearchFieldKind.handwriting]);
      expect(result.snippetField!.page, 1);
      expect(result.snippet!.spans, [
        ('The ', false),
        ('physics', true),
        (' of momentum', false),
      ]);
      expect(result.title.spans, [('Math', false)]);

      final both = NoteSearch.run(notes, 'cafe recipes').single;
      expect(both.kinds, [SearchFieldKind.title, SearchFieldKind.tag]);
      expect(both.title.spans, [('Café', true)]);
    });
  });

  group('HighlightedText', () {
    test("doesn't cut emoji in two", () {
      for (var shift = 0; shift < 4; shift++) {
        final text =
            '${'x' * shift}${'\u{1F600}' * 120}needle${'\u{1F600}' * 120}';
        final highlighted = HighlightedText.of(text, ['needle']);
        final plain = highlighted.plainText;
        for (var i = 0; i < plain.length; i++) {
          final unit = plain.codeUnitAt(i);
          if (unit >= 0xD800 && unit <= 0xDBFF) {
            final next = plain.codeUnitAt(i + 1);
            expect(next >= 0xDC00 && next <= 0xDFFF, isTrue);
            i++;
          } else {
            expect(unit >= 0xDC00 && unit <= 0xDFFF, isFalse);
          }
        }
      }
    });

    test('shows the text around the first match', () {
      final text = '${'word ' * 40}needle ${'word ' * 40}';
      final highlighted = HighlightedText.of(text, ['needle']);
      expect(highlighted.cutStart, isTrue);
      expect(highlighted.cutEnd, isTrue);
      expect(highlighted.spans[1], ('needle', true));
      final before = highlighted.spans.first.$1;
      expect(before.length, lessThanOrEqualTo(HighlightedText.contextBefore));
      expect(before, startsWith('word'));
      expect(highlighted.plainText.length, lessThan(170));
    });

    test('replaces line breaks with spaces', () {
      final highlighted = HighlightedText.of('first\n\nsecond line', [
        'second',
      ]);
      expect(highlighted.plainText, 'first second line');
    });
  });
}
