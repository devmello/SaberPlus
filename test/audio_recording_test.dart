import 'dart:io';
import 'dart:typed_data';

import 'package:bson/bson.dart';
import 'package:fixnum/fixnum.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;
import 'package:perfect_freehand/perfect_freehand.dart';
import 'package:saber/components/canvas/_asset_cache.dart';
import 'package:saber/components/canvas/_stroke.dart';
import 'package:saber/data/audio/audio_recording.dart';
import 'package:saber/data/editor/editor_core_info.dart';
import 'package:saber/data/editor/page.dart';
import 'package:saber/data/file_manager/file_manager.dart';
import 'package:saber/data/flavor_config.dart';
import 'package:sbn/has_size.dart';
import 'package:sbn/tool_id.dart';

Stroke _stroke(double x, {ToolId toolId = .fountainPen}) {
  final stroke = Stroke(
    color: Colors.black,
    pressureEnabled: false,
    options: StrokeOptions(size: 4),
    pageIndex: 0,
    page: const HasSize(EditorPage.defaultSize),
    toolId: toolId,
  );
  stroke.addPoint(Offset(x, 10));
  stroke.addPoint(Offset(x + 10, 20));
  stroke.options.isComplete = true;
  return stroke;
}

/// Saves [coreInfo] to BSON and loads it back, like opening a saved note.
Future<(EditorCoreInfo, Map<String, dynamic>, List<Uint8List>)> _saveAndLoad(
  EditorCoreInfo coreInfo,
) async {
  final (bson, assets) = coreInfo.saveToBinary(currentPageIndex: null);
  final assetBytes = [
    for (var i = 0; i < assets.length; i++)
      Uint8List.fromList(await assets.getBytes(i)),
  ];
  final json = BsonCodec.deserialize(BsonBinary.from(bson));
  final loaded = EditorCoreInfo.fromJson(
    {...json, 'a': assetBytes},
    filePath: coreInfo.filePath,
    onlyFirstPage: false,
  );
  return (loaded, json, assetBytes);
}

void main() {
  FlavorConfig.setup();

  late Directory directory;
  setUp(() async {
    directory = Directory.systemTemp.createTempSync('saber_audio');
    await FileManager.init(
      documentsDirectory: directory.path,
      shouldWatchRootDirectory: false,
    );
  });
  tearDown(() => directory.deleteSync(recursive: true));

  final start = DateTime.fromMillisecondsSinceEpoch(1765000000000);

  AudioRecording newRecording({
    Duration duration = const Duration(minutes: 1),
  }) {
    final file = File(p.join(directory.path, 'recording.m4a'))
      ..writeAsBytesSync([1, 2, 3, 4]);
    return AudioRecording(
      startedAt: start,
      duration: duration,
      pendingFile: file,
    );
  }

  group('AudioRecording', () {
    test('round-trips through a saved note', () async {
      final recording = newRecording()
        ..segments.addAll(const [
          TranscriptSegment(Duration.zero, Duration(seconds: 2), ' Hello'),
          TranscriptSegment(
            Duration(seconds: 2),
            Duration(seconds: 5),
            'world.',
          ),
        ])
        ..updateTranscript()
        ..transcribedUpTo = const Duration(seconds: 30);
      final coreInfo = EditorCoreInfo(filePath: '/note')
        ..pages = [EditorPage()]
        ..recordings = [recording];

      final (loaded, json, assets) = await _saveAndLoad(coreInfo);
      final saved = (json[AudioRecording.key] as List).single as Map;
      expect(saved['tx'], 'Hello world.');
      expect(saved['a'], 0);
      expect(saved['e'], '.m4a');
      expect(assets.single, [1, 2, 3, 4]);

      final copy = loaded.recordings.single;
      expect(copy.startedAt, start);
      expect(copy.duration, const Duration(minutes: 1));
      expect(copy.assetIndex, 0);
      expect(copy.transcript, 'Hello world.');
      expect(copy.segments, recording.segments);
      expect(copy.transcribedUpTo, const Duration(seconds: 30));
      expect(copy.isTranscribed, isFalse);
      expect(
        copy.fileIn('/note')!.path,
        FileManager.getFile('/note.sbn2.0').path,
      );
    });

    test('is not saved when there are no recordings', () async {
      final coreInfo = EditorCoreInfo(filePath: '/note')
        ..pages = [EditorPage()];
      final (loaded, json, _) = await _saveAndLoad(coreInfo);
      expect(json.containsKey(AudioRecording.key), isFalse);
      expect(loaded.recordings, isEmpty);
    });

    test('keeps when strokes were written', () async {
      final before = _stroke(0)..pageIndex = 0;
      final during = _stroke(100);
      final highlight = _stroke(200, toolId: .highlighter);
      final onSecondPage = _stroke(300)..pageIndex = 1;
      StrokeTimes.set(during, start.add(const Duration(seconds: 10)));
      StrokeTimes.set(highlight, start.add(const Duration(seconds: 20)));
      StrokeTimes.set(onSecondPage, start.add(const Duration(seconds: 30)));
      // Written after the recording ended.
      StrokeTimes.set(before, start.add(const Duration(minutes: 5)));

      final coreInfo = EditorCoreInfo(filePath: '/note')
        ..pages = [
          EditorPage()
            ..insertStroke(highlight)
            ..insertStroke(before)
            ..insertStroke(during),
          EditorPage()..insertStroke(onSecondPage),
        ]
        ..recordings = [newRecording()];

      final (loaded, json, _) = await _saveAndLoad(coreInfo);
      final saved = (json[AudioRecording.key] as List).single as Map;
      expect(saved['ink'], hasLength(3));

      final times = {
        for (final page in loaded.pages)
          for (final stroke in page.strokes)
            stroke.points.first.x: StrokeTimes.of(stroke),
      };
      expect(times, {
        0: null,
        100: start.add(const Duration(seconds: 10)),
        200: start.add(const Duration(seconds: 20)),
        300: start.add(const Duration(seconds: 30)),
      });
    });

    test('leaves strokes saved exactly as before', () async {
      final stroke = _stroke(100);
      StrokeTimes.set(stroke, start.add(const Duration(seconds: 1)));
      final withRecording = EditorCoreInfo(filePath: '/note')
        ..pages = [EditorPage()..insertStroke(stroke)]
        ..recordings = [newRecording()];
      final without = EditorCoreInfo(filePath: '/note')
        ..pages = [EditorPage()..insertStroke(_stroke(100))];

      final (_, json, _) = await _saveAndLoad(withRecording);
      final (_, plainJson, _) = await _saveAndLoad(without);
      expect(json['z'], plainJson['z']);
      expect(json['v'], plainJson['v']);
    });

    test(
      'is dropped, with its stroke times, by older Saber versions',
      () async {
        final stroke = _stroke(100);
        StrokeTimes.set(stroke, start.add(const Duration(seconds: 1)));
        final coreInfo = EditorCoreInfo(filePath: '/note')
          ..pages = [EditorPage()..insertStroke(stroke)]
          ..recordings = [newRecording()];
        final (_, json, assets) = await _saveAndLoad(coreInfo);

        // An older version reads every key it knows, and nothing else.
        final olderVersion = EditorCoreInfo.fromJson(
          {...json, 'a': assets}..remove(AudioRecording.key),
          filePath: '/note',
          onlyFirstPage: false,
        );
        expect(olderVersion.pages.first.strokes, hasLength(1));
        final (_, resaved, resavedAssets) = await _saveAndLoad(olderVersion);
        expect(resaved.containsKey(AudioRecording.key), isFalse);
        expect(resavedAssets, isEmpty);
        // (Loading adds an empty page at the end, as usual.)
        expect((resaved['z'] as List).first, (json['z'] as List).first);
      },
    );

    test('comes after the note\'s other files', () {
      final assets = OrderedAssetCache()..addBytes([9, 9]);
      final recording = newRecording();
      final json = AudioRecording.listToJson(
        [recording],
        pages: [EditorPage()],
        assets: assets,
        sbnPath: '/note',
      )!;
      expect(json.single['a'], 1);
      expect(assets.length, 2);

      // Once saved, the audio is read from the note's own file.
      recording.commitSave();
      expect(recording.assetIndex, 1);
      expect(recording.pendingFile, isNull);
      final savedFile = FileManager.getFile('/note.sbn2.1');
      expect(recording.fileIn('/note')!.path, savedFile.path);

      // The editor skips writing a file onto itself.
      final nextAssets = OrderedAssetCache()..addBytes([9, 9]);
      AudioRecording.listToJson(
        [recording],
        pages: [EditorPage()],
        assets: nextAssets,
        sbnPath: '/note',
      );
      expect(nextAssets.isFileAt(1, savedFile.path), isTrue);
      expect(nextAssets.isFileAt(0, savedFile.path), isFalse);
    });

    test('reads BSON integers and tolerates damaged entries', () {
      final recordings = AudioRecording.listFromJson([
        3,
        {'a': 'x', 'd': 1, 's': 1},
        {
          'a': Int64(2),
          'd': 1500.0,
          's': Int64(start.millisecondsSinceEpoch),
          'e': 'm4a',
          'tx': 7,
          'sg': [
            [0, 1000, 'Hi'],
            ['bad'],
          ],
          'ink': [
            [0, 0, 5],
            'bad',
          ],
        },
      ]);
      final recording = recordings.single;
      expect(recording.assetIndex, 2);
      expect(recording.duration, const Duration(milliseconds: 1500));
      expect(recording.startedAt, start);
      expect(recording.extension, '.m4a');
      expect(recording.transcript, isNull);
      expect(recording.segments.single.text, 'Hi');
      expect(AudioRecording.listFromJson('not a list'), isEmpty);
    });
  });
}
