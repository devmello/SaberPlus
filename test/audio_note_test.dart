import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:golden_screenshot/golden_screenshot.dart';
import 'package:material_ui/material_ui.dart';
import 'package:perfect_freehand/perfect_freehand.dart';
import 'package:saber/components/audio/note_audio.dart';
import 'package:saber/components/canvas/_stroke.dart';
import 'package:saber/data/audio/audio_recording.dart';
import 'package:saber/data/editor/page.dart';
import 'package:saber/data/file_manager/file_manager.dart';
import 'package:saber/data/flavor_config.dart';
import 'package:saber/data/tools/select.dart';
import 'package:saber/i18n/strings.g.dart';
import 'package:saber/pages/editor/editor.dart';
import 'package:sbn/has_size.dart';

import 'utils/test_mock_channel_handlers.dart';

Stroke _stroke(List<Offset> points) {
  final stroke = Stroke(
    color: Colors.black,
    pressureEnabled: false,
    options: StrokeOptions(size: 4),
    pageIndex: 0,
    page: const HasSize(EditorPage.defaultSize),
    toolId: .fountainPen,
  );
  for (final point in points) {
    stroke.addPoint(point);
  }
  stroke.options.isComplete = true;
  return stroke;
}

Future<EditorState> _pumpEditor(WidgetTester tester) async {
  setupMockPathProvider();
  setupMockPrinting();
  setupMockWindowManager();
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

void main() {
  FlavorConfig.setup();

  final start = DateTime.now().subtract(const Duration(minutes: 1));
  AudioRecording recording({File? file}) => AudioRecording(
    startedAt: start,
    duration: const Duration(minutes: 1),
    pendingFile: file,
    assetIndex: file == null ? 0 : null,
  );

  testWidgets('strokes written while recording get their time', (tester) async {
    final editor = await _pumpEditor(tester);
    final audio = editor.audio;
    final stroke = _stroke([const Offset(10, 10), const Offset(50, 50)]);

    audio.onDrawStart();
    expect(audio.onPenStroke(stroke), isFalse);
    expect(StrokeTimes.of(stroke), isNull, reason: 'not recording');

    audio.recordingSince = start;
    addTearDown(() => audio.recordingSince = null);
    final before = DateTime.now();
    audio.onDrawStart();
    expect(audio.onPenStroke(stroke), isFalse);
    expect(StrokeTimes.of(stroke)!.isBefore(before), isFalse);
  });

  testWidgets('tapping ink written during a recording plays it', (
    tester,
  ) async {
    final editor = await _pumpEditor(tester);
    final audio = editor.audio;
    final rec = recording();
    editor.coreInfo.recordings.add(rec);
    final ink = _stroke([const Offset(100, 100), const Offset(160, 160)]);
    StrokeTimes.set(ink, start.add(const Duration(seconds: 30)));
    editor.coreInfo.pages.first.insertStroke(ink);

    Stroke tap(Offset at) => _stroke([at, at + const Offset(1, 1)]);

    // Only while the player is open.
    expect(audio.onPenStroke(tap(const Offset(130, 130))), isFalse);
    audio.select(rec);
    expect(audio.onPenStroke(tap(const Offset(130, 130))), isTrue);
    expect(audio.onPenStroke(tap(const Offset(400, 400))), isFalse);
    // A real stroke, not a tap.
    expect(
      audio.onPenStroke(
        _stroke([const Offset(100, 130), const Offset(170, 130)]),
      ),
      isFalse,
    );
  });

  test('"Play from here" starts at the first ink of a recording', () {
    final recordings = [recording()];
    final strokes = [
      _stroke([const Offset(100, 100), const Offset(160, 160)]),
      _stroke([const Offset(100, 160), const Offset(160, 100)]),
      _stroke([const Offset(200, 160), const Offset(260, 100)]),
    ];
    expect(NoteAudio.earliestRecordedTime(strokes, recordings), isNull);

    StrokeTimes.set(strokes[1], start.add(const Duration(seconds: 20)));
    StrokeTimes.set(strokes[2], start.add(const Duration(seconds: 5)));
    // Ink from outside every recording doesn't count.
    StrokeTimes.set(strokes[0], start.subtract(const Duration(hours: 1)));
    expect(
      NoteAudio.earliestRecordedTime(strokes, recordings),
      start.add(const Duration(seconds: 5)),
    );
  });

  testWidgets('a new recording is saved into the note once', (tester) async {
    final editor = await _pumpEditor(tester);
    final directory = Directory.systemTemp.createTempSync('saber_audio');
    addTearDown(() => directory.deleteSync(recursive: true));
    final pending = File('${directory.path}/new.m4a')
      ..writeAsBytesSync([1, 2, 3]);
    final rec = recording(file: pending);
    editor.coreInfo.recordings.add(rec);

    final written = <String>[];
    final subscription = FileManager.fileWriteStream.stream.listen(
      (operation) => written.add(operation.filePath),
    );
    addTearDown(subscription.cancel);

    Future<void> save() async {
      editor.history.markChangedOutsideHistory();
      editor.autosaveAfterDelay();
      await tester.runAsync(() async {
        await editor.saveToFile();
        // Let the listeners delete the temporary file.
        await Future<void>.delayed(const Duration(milliseconds: 100));
      });
    }

    await save();
    final asset = '${editor.coreInfo.filePath}${Editor.extension}.0';
    expect(written, contains(asset));
    expect(FileManager.getFile(asset).readAsBytesSync(), [1, 2, 3]);
    expect(rec.assetIndex, 0);
    expect(rec.pendingFile, isNull);
    expect(pending.existsSync(), isFalse);

    // Saving again doesn't write (or upload) the audio again.
    written.clear();
    await save();
    expect(written, isNotEmpty);
    expect(written, isNot(contains(asset)));
    expect(FileManager.getFile(asset).readAsBytesSync(), [1, 2, 3]);

    await tester.runAsync(
      () => FileManager.deleteFile(
        '${editor.coreInfo.filePath}${Editor.extension}',
      ),
    );
  });
}
