import 'dart:convert';
import 'dart:io';

import 'package:bson/bson.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:saber/data/search/note_extractor.dart';
import 'package:saber/data/search/search_index.dart';

import 'utils/ink_json.dart';

Map<String, dynamic> noteJson({
  List<Map<String, dynamic>> strokes = const [],
}) => {
  'v': 19,
  'tags': ['Physics', ' ', 42],
  'rec': [
    {'tx': 'Lecture about momentum'},
    {'tx': 5},
  ],
  'z': [
    {
      'w': 1000.0,
      'h': 1400.0,
      'q': [
        {'insert': 'Typed '},
        {
          'insert': 'words',
          'attributes': {'bold': true},
        },
        {
          'insert': {'image': 'x.png'},
        },
        {'insert': '\n'},
      ],
      'i': [
        {'a': 0, 'e': '.png', 'latex': r'\frac{a}{b}', 'i': 0},
        {
          'a': 1,
          'e': '.png',
          'graph': {
            'f': ['y = 2x + 1', 'y = x^2'],
            'v': [-10, 10, -10, 10],
          },
        },
        {'a': 2, 'e': '.jpg', 'ocr': 'Text in a photo'},
      ],
      's': strokes,
    },
    {
      'w': 1000.0,
      'h': 1400.0,
      'b': {'a': 3, 'e': '.png', 'ocr': 'Scanned page'},
    },
  ],
};

List<(SearchFieldKind, int, String)> describe(NoteContent content) => [
  for (final field in content.fields) (field.kind, field.page, field.text),
];

void main() {
  group('NoteExtractor', () {
    test('finds text, equations, graphs, tags, photos and recordings', () {
      final content = NoteExtractor.fromJson(
        noteJson(),
        withInk: false,
        rightToLeft: false,
      );
      expect(describe(content), [
        (SearchFieldKind.tag, -1, 'Physics'),
        (SearchFieldKind.recording, -1, 'Lecture about momentum'),
        (SearchFieldKind.text, 0, 'Typed words'),
        (SearchFieldKind.math, 0, r'\frac{a}{b}'),
        (SearchFieldKind.graph, 0, 'y = 2x + 1;  y = x^2'),
        (SearchFieldKind.photoText, 0, 'Text in a photo'),
        (SearchFieldKind.photoText, 1, 'Scanned page'),
      ]);
      expect(content.pageCount, 2);
      expect(content.inkLines, isEmpty);
    });

    test('finds the math that Answers read, with its answers', () {
      final json = noteJson();
      (json['z'] as List).first['mx'] = {
        'l': [
          {
            't': r'12\times4=',
            's': [0, 1],
            'a': [2],
            'r': '48',
          },
          {
            't': 'x=5',
            's': [3],
          },
          {'t': 7},
        ],
      };
      final content = NoteExtractor.fromJson(
        json,
        withInk: false,
        rightToLeft: false,
      );
      final math = [
        for (final field in content.fields)
          if (field.kind == .math) field.text,
      ];
      expect(math, [r'12\times4= 48', 'x=5', r'\frac{a}{b}']);
    });

    test('reads strokes only when asked to', () {
      final json = noteJson(strokes: wordJson(100, 100, 3));
      expect(
        NoteExtractor.fromJson(
          json,
          withInk: false,
          rightToLeft: false,
        ).inkLines,
        isEmpty,
      );
      final lines = NoteExtractor.fromJson(
        json,
        withInk: true,
        rightToLeft: false,
      ).inkLines;
      expect(lines, hasLength(1));
      expect(lines.single.page, 0);
      expect(lines.single.ink!.strokes, hasLength(3));
    });

    test('splits lines into lines of handwriting', () {
      final lines = NoteExtractor.fromJson(
        noteJson(strokes: [...wordJson(100, 100, 3), ...wordJson(100, 200, 2)]),
        withInk: true,
        rightToLeft: false,
      ).inkLines;
      expect([for (final line in lines) line.ink!.strokes.length], [3, 2]);
    });

    test('splits handwriting that is far apart on one line', () {
      final lines = NoteExtractor.fromJson(
        noteJson(strokes: [...wordJson(100, 100, 3), ...wordJson(600, 100, 2)]),
        withInk: true,
        rightToLeft: false,
      ).inkLines;
      expect([for (final line in lines) line.ink!.strokes.length], [3, 2]);
      // Each part starts at its left edge.
      for (final line in lines) {
        final xs = line.ink!.strokes.expand((s) => s.points).map((p) => p.x);
        expect(xs.reduce((a, b) => a < b ? a : b), 0);
      }
    });

    test('gives moved handwriting the same hash', () {
      String hashAt(double x, double y) => NoteExtractor.fromJson(
        noteJson(strokes: wordJson(x, y, 3)),
        withInk: true,
        rightToLeft: false,
      ).inkLines.single.hash;

      expect(hashAt(100, 100), hashAt(300, 500));
      final other = NoteExtractor.fromJson(
        noteJson(strokes: wordJson(100, 100, 4)),
        withInk: true,
        rightToLeft: false,
      ).inkLines.single.hash;
      expect(other, isNot(hashAt(100, 100)));
    });

    test('leaves out the ink of known lines', () {
      final json = noteJson(
        strokes: [...wordJson(100, 100, 3), ...wordJson(100, 200, 2)],
      );
      final first = NoteExtractor.fromJson(
        json,
        withInk: true,
        rightToLeft: false,
      ).inkLines;
      final second = NoteExtractor.fromJson(
        json,
        withInk: true,
        rightToLeft: false,
        knownHashes: {first.first.hash},
      ).inkLines;
      expect(
        [for (final line in second) line.hash],
        [for (final line in first) line.hash],
      );
      expect(second.first.ink, isNull);
      expect(second.last.ink, isNotNull);
    });

    test('reads strokes outside of pages, like before version 8', () {
      final content = NoteExtractor.fromJson(
        {
          'v': 13,
          's': [
            for (final stroke in wordJson(100, 100, 2)) {...stroke, 'i': 1},
          ],
        },
        withInk: true,
        rightToLeft: false,
      );
      expect(content.inkLines.single.page, 1);
    });

    group('files', () {
      late Directory directory;
      setUp(() async {
        directory = await Directory.systemTemp.createTemp('saber-search-');
      });
      tearDown(() => directory.delete(recursive: true));

      test('reads .sbn2 files in a background isolate', () async {
        final file = File('${directory.path}/note.sbn2');
        await file.writeAsBytes(
          BsonCodec.serialize(noteJson(strokes: wordJson(100, 100, 3)))
              .byteList,
        );
        final content = await NoteExtractor.readInBackground(
          file.path,
          withInk: true,
          rightToLeft: false,
        );
        expect(describe(content), hasLength(7));
        expect(content.inkLines, hasLength(1));
      });

      test('reads old .sbn json files', () async {
        final file = File('${directory.path}/note.sbn');
        await file.writeAsString(
          jsonEncode({
            'v': 11,
            'z': [
              {
                'q': [
                  {'insert': 'Old note\n'},
                ],
              },
            ],
          }),
        );
        final content = NoteExtractor.readFile(
          file.path,
          withInk: true,
          rightToLeft: false,
        );
        expect(describe(content), [(SearchFieldKind.text, 0, 'Old note')]);
      });

      test('fails on files that are not notes', () async {
        final file = File('${directory.path}/note.sbn2');
        await file.writeAsBytes([1, 2, 3, 4, 5]);
        expect(
          () => NoteExtractor.readFile(
            file.path,
            withInk: false,
            rightToLeft: false,
          ),
          throwsA(anything),
        );
      });
    });
  });
}
