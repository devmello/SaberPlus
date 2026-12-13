import 'dart:io';

import 'package:fixnum/fixnum.dart';
import 'package:logging/logging.dart';
import 'package:saber/components/canvas/_asset_cache.dart';
import 'package:saber/components/canvas/_stroke.dart';
import 'package:saber/data/editor/page.dart';
import 'package:saber/data/file_manager/file_manager.dart';
import 'package:saber/pages/editor/editor.dart';

/// A timed piece of a recording's transcript.
class TranscriptSegment {
  const new(this.start, this.end, this.text);

  /// From the start of the recording.
  final Duration start, end;
  final String text;

  List<Object> toJson() => [start.inMilliseconds, end.inMilliseconds, text];

  static TranscriptSegment? fromJson(Object? json) {
    if (json is! List || json.length < 3) return null;
    final start = _readInt(json[0]), end = _readInt(json[1]);
    final text = json[2];
    if (start == null || end == null || text is! String) return null;
    return TranscriptSegment(
      Duration(milliseconds: start),
      Duration(milliseconds: end),
      text,
    );
  }

  @override
  bool operator ==(Object other) =>
      other is TranscriptSegment &&
      other.start == start &&
      other.end == end &&
      other.text == text;

  @override
  int get hashCode => Object.hash(start, end, text);

  @override
  String toString() => 'TranscriptSegment($start-$end: $text)';
}

/// An audio recording saved with a note.
///
/// A note's recordings are stored under the root key [key] (`rec`), a list
/// with one map per recording:
/// - `a`: the asset number of the audio file, i.e. `<note>.sbn2.<a>`,
///   stored and synced like an image's file.
/// - `e`: the audio file's extension, `.m4a` (AAC in an MP4 container).
/// - `d`: the duration in milliseconds.
/// - `s`: when recording started, in milliseconds since the Unix epoch.
/// - `tx`: the full transcript, once transcription has started.
/// - `sg`: the transcript's timed segments, `[[startMs, endMs, text], ...]`.
/// - `tp`: how far transcription got, in milliseconds, while unfinished.
/// - `ink`: strokes written during the recording,
///   `[[pageIndex, strokeIndex, msFromStart], ...]`, where `strokeIndex`
///   is the stroke's position in that page's `s` list.
///
/// Saber versions without this feature ignore `rec`, and drop it (and
/// the audio files) when they save the note.
class AudioRecording {
  new({
    required this.startedAt,
    required this.duration,
    this.extension = defaultExtension,
    this.assetIndex,
    this.pendingFile,
    this.transcript,
    List<TranscriptSegment>? segments,
    this.transcribedUpTo,
  }) : segments = segments ?? [];

  static final log = Logger('AudioRecording');

  /// The root key of a note's recordings.
  static const key = 'rec';

  static const defaultExtension = '.m4a';

  /// When recording started (wall-clock time).
  final DateTime startedAt;

  final Duration duration;

  DateTime get endedAt => startedAt.add(duration);

  /// The audio file's extension, e.g. `.m4a`.
  final String extension;

  /// Where the audio is in the saved note: `<note>.sbn2.<assetIndex>`.
  /// Null until a new recording is first saved.
  int? assetIndex;

  /// A new recording's audio, until the note is saved.
  File? pendingFile;

  /// The asset number this recording got in the last [listToJson],
  /// which becomes [assetIndex] once that save is done
  /// (see [commitSave]).
  int? _savingIndex;

  /// The full transcript, or null if transcription hasn't started.
  String? transcript;

  final List<TranscriptSegment> segments;

  /// How far transcription got, while it's unfinished.
  Duration? transcribedUpTo;

  bool get isTranscribed => transcript != null && transcribedUpTo == null;

  /// Strokes written during this recording, as read from the file:
  /// applied by [applyStrokeTimes].
  List<(int page, int stroke, Duration offset)> _loadedInk = const [];

  /// The audio file of a note saved at [sbnPath] (without extension).
  File? fileIn(String sbnPath) {
    if (pendingFile case final file?) return file;
    if (assetIndex case final index?) {
      return FileManager.getFile('$sbnPath${Editor.extension}.$index');
    }
    return null;
  }

  /// Whether [time] is during this recording.
  bool contains(DateTime time) =>
      !time.isBefore(startedAt) && !time.isAfter(endedAt);

  /// Sets [transcript] from [segments].
  void updateTranscript() {
    transcript = segments.map((segment) => segment.text.trim()).join(' ');
  }

  /// Marks the last save as done: the audio is now at the asset number
  /// it was saved with.
  void commitSave() {
    final index = _savingIndex;
    if (index == null) return;
    _savingIndex = null;
    assetIndex = index;
    pendingFile = null;
  }

  Map<String, dynamic> _toJson({
    required int assetIndex,
    required List<List<int>> ink,
  }) => {
    'a': assetIndex,
    'e': extension,
    'd': duration.inMilliseconds,
    's': startedAt.millisecondsSinceEpoch,
    'tx': ?transcript,
    if (segments.isNotEmpty)
      'sg': [for (final segment in segments) segment.toJson()],
    'tp': ?transcribedUpTo?.inMilliseconds,
    if (ink.isNotEmpty) 'ink': ink,
  };

  static AudioRecording? _fromJson(Object? json) {
    if (json is! Map) return null;
    final assetIndex = _readInt(json['a']);
    final duration = _readInt(json['d']);
    final start = _readInt(json['s']);
    if (assetIndex == null || duration == null || start == null) {
      log.warning('Skipping a recording without audio: $json');
      return null;
    }
    final extension = json['e'];
    final transcript = json['tx'];
    final upTo = _readInt(json['tp']);
    return AudioRecording(
        startedAt: DateTime.fromMillisecondsSinceEpoch(start),
        duration: Duration(milliseconds: duration),
        extension: extension is String && extension.startsWith('.')
            ? extension
            : defaultExtension,
        assetIndex: assetIndex,
        transcript: transcript is String ? transcript : null,
        segments: [
          if (json['sg'] case final List segments)
            for (final segment in segments)
              ?TranscriptSegment.fromJson(segment),
        ],
        transcribedUpTo: upTo == null ? null : Duration(milliseconds: upTo),
      )
      .._loadedInk = [
        if (json['ink'] case final List ink)
          for (final mark in ink)
            if (mark is List && mark.length >= 3)
              if ((_readInt(mark[0]), _readInt(mark[1]), _readInt(mark[2]))
                  case (final int page, final int stroke, final int offset))
                (page, stroke, Duration(milliseconds: offset)),
      ];
  }

  /// Reads the recordings stored under [key].
  static List<AudioRecording> listFromJson(Object? json) => [
    if (json is List)
      for (final recording in json) ?_fromJson(recording),
  ];

  /// The JSON for [recordings], or null if there are none.
  ///
  /// Their audio is added to [assets] after everything else in the note,
  /// so adding or removing a recording never moves another file. Stroke
  /// times ([StrokeTimes]) are stored with the recording they fall in.
  static List<Map<String, dynamic>>? listToJson(
    List<AudioRecording> recordings, {
    required List<EditorPage> pages,
    required OrderedAssetCache assets,
    required String sbnPath,
  }) {
    if (recordings.isEmpty) return null;

    final ink = {for (final recording in recordings) recording: <List<int>>[]};
    for (var pageIndex = 0; pageIndex < pages.length; pageIndex++) {
      final strokes = pages[pageIndex].strokes;
      for (var strokeIndex = 0; strokeIndex < strokes.length; strokeIndex++) {
        final time = StrokeTimes.of(strokes[strokeIndex]);
        if (time == null) continue;
        for (final recording in recordings) {
          if (!recording.contains(time)) continue;
          ink[recording]!.add([
            pageIndex,
            strokeIndex,
            time.difference(recording.startedAt).inMilliseconds,
          ]);
          break;
        }
      }
    }

    final json = <Map<String, dynamic>>[];
    for (final recording in recordings) {
      final file = recording.fileIn(sbnPath);
      if (file == null) continue;
      final assetIndex = assets.addFile(file);
      recording._savingIndex = assetIndex;
      json.add(recording._toJson(assetIndex: assetIndex, ink: ink[recording]!));
    }
    return json;
  }

  /// Gives the strokes in [pages] the times stored with [recordings].
  ///
  /// Call this before the strokes are sorted, while they're still in the
  /// order they were saved in.
  static void applyStrokeTimes(
    List<AudioRecording> recordings,
    List<EditorPage> pages,
  ) {
    for (final recording in recordings) {
      for (final (page, stroke, offset) in recording._loadedInk) {
        if (page < 0 || page >= pages.length) continue;
        final strokes = pages[page].strokes;
        if (stroke < 0 || stroke >= strokes.length) continue;
        StrokeTimes.set(strokes[stroke], recording.startedAt.add(offset));
      }
      recording._loadedInk = const [];
    }
  }
}

/// When strokes were written, for strokes written while recording.
///
/// This is kept outside [Stroke] (and saved with the recordings, see
/// [AudioRecording]) so that strokes are saved exactly as before.
abstract final class StrokeTimes {
  static final _times = Expando<DateTime>('written at');

  static DateTime? of(Stroke stroke) => _times[stroke];

  static void set(Stroke stroke, DateTime? time) => _times[stroke] = time;
}

int? _readInt(Object? value) => switch (value) {
  final int value => value,
  final Int64 value => value.toInt(),
  final double value when value.isFinite => value.round(),
  _ => null,
};
