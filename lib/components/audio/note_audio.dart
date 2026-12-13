import 'dart:async';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:just_audio/just_audio.dart';
import 'package:logging/logging.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:record/record.dart';
import 'package:saber/components/canvas/_stroke.dart';
import 'package:saber/data/audio/audio_decoding.dart';
import 'package:saber/data/audio/audio_prefs.dart';
import 'package:saber/data/audio/audio_recording.dart';
import 'package:saber/data/audio/whisper/whisper_model.dart';
import 'package:saber/data/audio/whisper/whisper_transcriber.dart';
import 'package:saber/data/tools/select.dart';
import 'package:saber/i18n/strings.g.dart';
import 'package:saber/pages/editor/editor.dart';

/// Audio recordings in the editor: recording while the user writes,
/// playback, seeking from ink, and on-device transcription.
class NoteAudio extends ChangeNotifier {
  new(this.editor) {
    editor.savingState.addListener(_onSavingStateChanged);
  }

  static final log = Logger('NoteAudio');

  /// Where recording and playback work (the `record` and `just_audio`
  /// packages). Elsewhere, recordings are kept in notes but hidden.
  static final isSupported =
      !kIsWeb && (Platform.isAndroid || Platform.isIOS || Platform.isMacOS);

  /// Where transcription works (ONNX Runtime and the decoder: Android).
  static bool get isTranscriptionSupported =>
      isSupported &&
      AudioDecoding.isSupported &&
      WhisperTranscriber.isSupported;

  /// Playback starts this long before a stroke, since people usually
  /// write just after they hear something.
  static const leadIn = Duration(seconds: 2);

  final EditorState editor;

  List<AudioRecording> get recordings => editor.coreInfo.recordings;

  bool get canRecord => isSupported && !editor.coreInfo.readOnly;

  bool get canTranscribe =>
      isTranscriptionSupported && !editor.coreInfo.readOnly;

  var _disposed = false;

  // Recording

  AudioRecorder? _recorder;
  StreamSubscription<RecordStop>? _onStopped;

  /// When the current recording started, or null if not recording.
  DateTime? recordingSince;
  bool get isRecording => recordingSince != null;
  var _startingOrStopping = false;

  /// When the stroke being drawn started.
  DateTime? _drawStartedAt;

  Future<void> startRecording(BuildContext context) async {
    if (!canRecord || isRecording || _startingOrStopping) return;
    final messenger = ScaffoldMessenger.maybeOf(context);
    _startingOrStopping = true;
    try {
      await pause();
      final recorder = _recorder ??= AudioRecorder();
      if (!await recorder.hasPermission()) {
        _showMessage(messenger, t.audio.microphoneDenied);
        return;
      }
      final directory = await getTemporaryDirectory();
      final path = p.join(
        directory.path,
        'saber_recording_${DateTime.now().millisecondsSinceEpoch}'
        '${AudioRecording.defaultExtension}',
      );
      // Speech at 16 kHz mono: what Whisper needs, about 15 MB an hour.
      await recorder.start(
        const RecordConfig(
          encoder: AudioEncoder.aacLc,
          sampleRate: 16000,
          numChannels: 1,
          bitRate: 32000,
          // Keep the recording running, so it stays in step with the ink.
          audioInterruption: AudioInterruptionMode.none,
          audioRouteChange: AudioRouteChangeMode.follow,
        ),
        path: path,
      );
      recordingSince = DateTime.now();
      _onStopped ??= recorder.onStopped().listen((stop) {
        if (stop.reason == RecordStopReason.stop || !isRecording) return;
        log.warning('Recording stopped: $stop');
        _showMessage(messenger, t.audio.recordingStopped);
        unawaited(_finishRecording(stop.path, DateTime.now()));
      });
    } catch (e, st) {
      log.severe('Could not start recording: $e', e, st);
      recordingSince = null;
      _showMessage(messenger, t.audio.recordingFailed);
    } finally {
      _startingOrStopping = false;
      if (!_disposed) notifyListeners();
    }
  }

  Future<void> stopRecording() async {
    if (!isRecording || _startingOrStopping) return;
    _startingOrStopping = true;
    try {
      final stoppedAt = DateTime.now();
      final path = await _recorder!.stop();
      await _finishRecording(path, stoppedAt);
    } catch (e, st) {
      log.severe('Could not stop recording: $e', e, st);
      recordingSince = null;
    } finally {
      _startingOrStopping = false;
      if (!_disposed) notifyListeners();
    }
  }

  /// Adds the recording at [path] to the note.
  Future<void> _finishRecording(String? path, DateTime stoppedAt) async {
    final startedAt = recordingSince;
    recordingSince = null;
    if (startedAt == null || path == null || _disposed) return;
    final file = File(path);
    if (!file.existsSync() || file.lengthSync() == 0) return;
    final recording = AudioRecording(
      startedAt: startedAt,
      duration: stoppedAt.difference(startedAt),
      pendingFile: file,
    );
    recordings.add(recording);
    current = recording;
    _markChanged();
    notifyListeners();

    if (canTranscribe) {
      await audioStows.autoTranscribe.waitUntilRead();
      final status = WhisperModelStatus.instance;
      if (status.installed == null) await status.refresh();
      if (audioStows.autoTranscribe.value && (status.installed ?? false)) {
        _enqueue(recording);
      }
    }
  }

  /// Stops recording, saves, then leaves the editor.
  Future<void> stopRecordingAndLeave(BuildContext context) async {
    final navigator = Navigator.of(context);
    await stopRecording();
    await editor.saveToFile();
    // Let the editor see that it's saved first.
    await WidgetsBinding.instance.endOfFrame;
    if (!isRecording) await navigator.maybePop();
  }

  // Stroke times

  void onDrawStart() => _drawStartedAt = DateTime.now();

  /// Called with a new pen [stroke] before it's added to the page.
  /// Returns true if the stroke was a tap on ink written during a
  /// recording, which plays that moment instead of drawing a dot.
  bool onPenStroke(Stroke stroke) {
    final drawStartedAt = _drawStartedAt ?? DateTime.now();
    _drawStartedAt = null;
    if (isRecording) {
      StrokeTimes.set(stroke, drawStartedAt);
      return false;
    }
    if (current == null || !_isTap(stroke)) return false;
    final time = _timedInkAt(stroke);
    if (time == null) return false;
    unawaited(playFrom(time));
    return true;
  }

  static bool _isTap(Stroke stroke) {
    final bounds = stroke.lowQualityPath.getBounds();
    return bounds.longestSide <= math.max(12, stroke.options.size * 2);
  }

  /// When the ink under the tap [stroke] was written, if it was during
  /// a recording.
  DateTime? _timedInkAt(Stroke tap) {
    final pages = editor.coreInfo.pages;
    if (tap.pageIndex < 0 || tap.pageIndex >= pages.length) return null;
    final center = tap.lowQualityPath.getBounds().center;
    const tolerance = 12.0;
    DateTime? best;
    var bestDistance = double.infinity;
    for (final stroke in pages[tap.pageIndex].strokes) {
      final time = StrokeTimes.of(stroke);
      if (time == null || !recordings.any((r) => r.contains(time))) continue;
      final path = stroke.lowQualityPath;
      if (!path.getBounds().inflate(tolerance).contains(center)) continue;
      var distance = path.contains(center) ? 0.0 : double.infinity;
      for (final point in stroke.lowQualityPolygon) {
        distance = math.min(distance, (point - center).distance);
      }
      if (distance <= tolerance && distance < bestDistance) {
        best = time;
        bestDistance = distance;
      }
    }
    return best;
  }

  /// Plays from the earliest selected stroke written during a recording,
  /// or null if there's none.
  VoidCallback? get playSelection {
    if (!isSupported || isRecording) return null;
    final select = Select.currentSelect;
    if (!select.doneSelecting) return null;
    final earliest = earliestRecordedTime(
      select.selectResult.strokes,
      recordings,
    );
    if (earliest == null) return null;
    return () => playFrom(earliest);
  }

  /// When the first of [strokes] written during one of [recordings]
  /// was written.
  static DateTime? earliestRecordedTime(
    Iterable<Stroke> strokes,
    List<AudioRecording> recordings,
  ) {
    DateTime? earliest;
    for (final stroke in strokes) {
      final time = StrokeTimes.of(stroke);
      if (time == null || !recordings.any((r) => r.contains(time))) continue;
      if (earliest == null || time.isBefore(earliest)) earliest = time;
    }
    return earliest;
  }

  // Playback

  AudioPlayer? _player;
  AudioPlayer? get player => _player;

  /// The recording in the player bar, or null if it's closed.
  AudioRecording? current;

  /// The file the player has loaded.
  String? _loadedPath;

  /// Whether the player has [recording] loaded.
  bool isLoaded(AudioRecording recording) =>
      _loadedPath != null &&
      _loadedPath == recording.fileIn(editor.coreInfo.filePath)?.path;

  /// Shows the player bar for [recording].
  void select(AudioRecording recording) {
    current = recording;
    notifyListeners();
  }

  /// Plays the moment [time] (wall clock) of the recording it's in.
  Future<void> playFrom(DateTime time) async {
    final recording =
        (current != null && current!.contains(time) ? current : null) ??
        recordings.where((r) => r.contains(time)).firstOrNull;
    if (recording == null) return;
    final offset = time.difference(recording.startedAt) - leadIn;
    await play(recording, at: offset < Duration.zero ? Duration.zero : offset);
  }

  Future<void> play(AudioRecording recording, {Duration? at}) async {
    if (!isSupported || isRecording) return;
    current = recording;
    notifyListeners();
    final player = await _load(recording, at: at);
    if (player != null) {
      if (player.processingState == ProcessingState.completed && at == null) {
        await player.seek(Duration.zero);
      }
      unawaited(player.play());
    }
    if (!_disposed) notifyListeners();
  }

  /// Loads [recording] into the player at [at], or returns null if it
  /// can't be played.
  Future<AudioPlayer?> _load(AudioRecording recording, {Duration? at}) async {
    final file = recording.fileIn(editor.coreInfo.filePath);
    if (file == null) return null;
    try {
      final player = _player ??= AudioPlayer();
      if (_loadedPath != file.path) {
        _loadedPath = null;
        await player.setFilePath(file.path, initialPosition: at);
        _loadedPath = file.path;
      } else if (at != null) {
        await player.seek(at);
      }
      return player;
    } catch (e, st) {
      log.severe('Could not play ${file.path}: $e', e, st);
      _loadedPath = null;
      if (editor.mounted) {
        _showMessage(
          ScaffoldMessenger.maybeOf(editor.context),
          t.audio.playbackFailed,
        );
      }
      return null;
    }
  }

  Future<void> pause() async => _player?.pause();

  Future<void> seek(Duration position) async {
    final recording = current;
    if (recording == null || !isSupported || isRecording) return;
    await _load(recording, at: position);
    if (!_disposed) notifyListeners();
  }

  /// Hides the player bar.
  Future<void> close() async {
    await pause();
    current = null;
    notifyListeners();
  }

  /// Removes [recording] from the note. This can't be undone.
  Future<void> delete(AudioRecording recording) async {
    if (editor.coreInfo.readOnly) return;
    if (_active == recording) _cancelActive?.call();
    _queue.remove(recording);
    errors.remove(recording);
    if (current == recording) current = null;
    // Saving may move other recordings' files: unload the player.
    await _player?.stop();
    _loadedPath = null;
    recordings.remove(recording);
    final pending = recording.pendingFile;
    if (pending != null) unawaited(_deleteQuietly(pending));
    _markChanged();
    notifyListeners();
  }

  // Transcription

  final _queue = <AudioRecording>[];
  AudioRecording? _active;
  VoidCallback? _cancelActive;

  /// The last transcription error of each recording.
  final errors = <AudioRecording, String>{};

  bool isTranscribing(AudioRecording recording) =>
      _active == recording || _queue.contains(recording);

  /// Transcribes [recording], first downloading the model if the user
  /// agrees.
  Future<void> transcribe(
    BuildContext context,
    AudioRecording recording,
  ) async {
    if (!canTranscribe || isTranscribing(recording)) return;
    final status = WhisperModelStatus.instance;
    if (status.installed == null) await status.refresh();
    if (!(status.installed ?? false)) {
      if (!context.mounted || !await confirmModelDownload(context)) return;
      if (!await status.download()) {
        errors[recording] = t.audio.transcript.downloadFailed(
          message: status.error ?? '',
        );
        if (!_disposed) notifyListeners();
        return;
      }
    }
    if (_disposed || !recordings.contains(recording)) return;
    _enqueue(recording);
  }

  /// Asks before downloading the speech-to-text model.
  static Future<bool> confirmModelDownload(BuildContext context) async {
    final strings = t.audio.transcript;
    final size = '${(WhisperModel.totalBytes / 1e6).round()} MB';
    final agreed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(strings.downloadTitle),
        content: Text(strings.downloadMessage(size: size)),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: Text(t.common.cancel),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, true),
            child: Text(strings.download),
          ),
        ],
      ),
    );
    return agreed ?? false;
  }

  void _enqueue(AudioRecording recording) {
    if (isTranscribing(recording)) return;
    _queue.add(recording);
    errors.remove(recording);
    notifyListeners();
    unawaited(_runNext());
  }

  /// When transcription progress was last marked as a change to save.
  var _lastMarked = DateTime(0);
  var _unmarkedProgress = false;

  Future<void> _runNext() async {
    if (_active != null || _queue.isEmpty || _disposed) return;
    final recording = _active = _queue.removeAt(0);
    notifyListeners();
    File? pcm;
    try {
      final source = recording.fileIn(editor.coreInfo.filePath);
      if (source == null || !source.existsSync()) {
        throw const AudioDecodingException('The audio file is missing');
      }
      final temp = await getTemporaryDirectory();
      pcm = File(
        p.join(
          temp.path,
          'saber_transcribe_${DateTime.now().microsecondsSinceEpoch}.pcm',
        ),
      );
      final format = await AudioDecoding.decodeToPcm(source.path, pcm.path);
      final model = await WhisperModel.defaultDirectory();
      if (_disposed || _active != recording) return;

      recording
        ..transcript ??= ''
        ..transcribedUpTo ??= Duration.zero;
      final done = Completer<void>();
      final subscription =
          WhisperTranscriber.transcribe(
            pcmPath: pcm.path,
            sampleRate: format.sampleRate,
            channels: format.channels,
            modelDirectory: model.path,
            from: recording.transcribedUpTo!,
          ).listen(
            (event) => _onTranscriptionEvent(recording, event),
            onDone: () {
              if (!done.isCompleted) done.complete();
            },
          );
      _cancelActive = () {
        unawaited(subscription.cancel());
        if (!done.isCompleted) done.complete();
      };
      await done.future;
    } on AudioDecodingException catch (e) {
      errors[recording] = e.message;
    } catch (e, st) {
      log.severe('Transcription failed: $e', e, st);
      errors[recording] = '$e';
    } finally {
      _cancelActive = null;
      if (_active == recording) _active = null;
      if (pcm != null) unawaited(_deleteQuietly(pcm));
      if (!_disposed) {
        notifyListeners();
        unawaited(_runNext());
      }
    }
  }

  void _onTranscriptionEvent(AudioRecording recording, TranscriptionEvent e) {
    if (_disposed || !recordings.contains(recording)) return;
    switch (e) {
      case TranscriptionProgress():
        recording
          ..segments.addAll(e.segments)
          ..updateTranscript()
          ..transcribedUpTo = e.upTo;
        // Save now and then, not after every 30 s of audio.
        if (DateTime.now().difference(_lastMarked) >
            const Duration(minutes: 1)) {
          _markChanged();
        } else {
          _unmarkedProgress = true;
        }
      case TranscriptionDone():
        recording
          ..transcribedUpTo = null
          ..updateTranscript();
        _markChanged();
      case TranscriptionFailed(:final message):
        errors[recording] = message;
    }
    notifyListeners();
  }

  /// How far [recording]'s transcription got, from 0 to 1, if unfinished.
  double? transcriptionProgress(AudioRecording recording) {
    final upTo = recording.transcribedUpTo;
    if (upTo == null) return null;
    final total = recording.duration.inMilliseconds;
    if (total <= 0) return 0;
    return (upTo.inMilliseconds / total).clamp(0, 1);
  }

  /// Continues unfinished transcriptions of the loaded note.
  Future<void> onNoteLoaded() async {
    current = null;
    _loadedPath = null;
    if (!canTranscribe) return;
    await audioStows.autoTranscribe.waitUntilRead();
    if (!audioStows.autoTranscribe.value) return;
    final status = WhisperModelStatus.instance;
    if (status.installed == null) await status.refresh();
    if (!(status.installed ?? false) || _disposed) return;
    for (final recording in recordings) {
      if (recording.transcribedUpTo != null) _enqueue(recording);
    }
  }

  // Saving

  var _changedWhileSaving = false;

  /// Marks the note as changed, to be saved.
  void _markChanged() {
    if (_disposed) return;
    _unmarkedProgress = false;
    _lastMarked = DateTime.now();
    if (editor.savingState.value == .saving) {
      // The file being written doesn't have this change.
      _changedWhileSaving = true;
      return;
    }
    editor.history.markChangedOutsideHistory();
    editor.autosaveAfterDelay();
  }

  void _onSavingStateChanged() {
    final state = editor.savingState.value;
    if (state == .saving) return;
    if (state == .saved) {
      for (final recording in recordings) {
        final pending = recording.pendingFile;
        recording.commitSave();
        if (pending != null && recording.pendingFile == null) {
          // Play the note's own copy from now on.
          if (_loadedPath == pending.path) unawaited(_reload(recording));
          unawaited(_deleteQuietly(pending));
        }
      }
      if (current case final recording? when _loadedPath != null) {
        if (recording.fileIn(editor.coreInfo.filePath)?.path != _loadedPath) {
          unawaited(_reload(recording));
        }
      }
    }
    if (_changedWhileSaving) {
      _changedWhileSaving = false;
      _markChanged();
    }
  }

  /// Loads [recording]'s file again, at the same position.
  Future<void> _reload(AudioRecording recording) async {
    final player = _player;
    final file = recording.fileIn(editor.coreInfo.filePath);
    if (player == null || file == null || _loadedPath == file.path) return;
    final playing = player.playing;
    final position = player.position;
    _loadedPath = file.path;
    try {
      await player.setFilePath(file.path, initialPosition: position);
      if (playing) unawaited(player.play());
    } catch (e, st) {
      log.warning('Could not reload ${file.path}: $e', e, st);
      _loadedPath = null;
    }
  }

  static Future<void> _deleteQuietly(File file) async {
    try {
      if (file.existsSync()) await file.delete();
    } on FileSystemException catch (e) {
      log.warning('Could not delete ${file.path}: $e');
    }
  }

  static void _showMessage(ScaffoldMessengerState? messenger, String text) =>
      messenger?.showSnackBar(SnackBar(content: Text(text)));

  @override
  void dispose() {
    // Before the editor's last save, so it has the latest transcript.
    if (_unmarkedProgress) _markChanged();
    _disposed = true;
    editor.savingState.removeListener(_onSavingStateChanged);
    _cancelActive?.call();
    _queue.clear();
    unawaited(_onStopped?.cancel());
    if (isRecording) {
      // The editor was closed without the player bar's back handling.
      log.warning('Editor closed while recording: the recording is lost');
      unawaited(_recorder?.cancel());
    }
    unawaited(_recorder?.dispose());
    unawaited(_player?.dispose());
    super.dispose();
  }
}
