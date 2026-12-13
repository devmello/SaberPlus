import 'dart:async';

import 'package:just_audio/just_audio.dart';
import 'package:material_ui/material_ui.dart';
import 'package:saber/components/audio/note_audio.dart';
import 'package:saber/components/toolbar/toolbar_button.dart';
import 'package:saber/data/audio/audio_recording.dart';
import 'package:saber/data/audio/whisper/whisper_model.dart';
import 'package:saber/i18n/strings.g.dart';

/// Formats [duration] like 4:05 or 1:04:05.
String formatAudioDuration(Duration duration) {
  final seconds = duration.inSeconds;
  String two(int n) => n.toString().padLeft(2, '0');
  final h = seconds ~/ 3600, m = seconds ~/ 60 % 60, s = seconds % 60;
  return h > 0 ? '$h:${two(m)}:${two(s)}' : '$m:${two(s)}';
}

/// The toolbar's microphone button.
class NoteAudioButton extends StatelessWidget {
  const new({super.key, required this.audio, required this.padding});

  final NoteAudio audio;
  final EdgeInsets padding;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: audio,
      builder: (context, _) {
        if (audio.isRecording) {
          return ToolbarIconButton(
            tooltip: t.audio.stopRecording,
            selected: true,
            onPressed: audio.stopRecording,
            padding: padding,
            child: const Icon(Icons.stop),
          );
        }
        if (audio.recordings.isEmpty) {
          if (!audio.canRecord) return const SizedBox.shrink();
          return ToolbarIconButton(
            tooltip: t.audio.record,
            onPressed: () => audio.startRecording(context),
            padding: padding,
            child: const Icon(Icons.mic),
          );
        }
        if (!audio.canRecord) {
          return ToolbarIconButton(
            tooltip: t.audio.recordings,
            onPressed: () => showRecordingsSheet(context, audio),
            padding: padding,
            child: const Icon(Icons.library_music),
          );
        }
        return MenuAnchor(
          menuChildren: [
            MenuItemButton(
              leadingIcon: const Icon(Icons.mic),
              onPressed: () => audio.startRecording(context),
              child: Text(t.audio.record),
            ),
            MenuItemButton(
              leadingIcon: const Icon(Icons.library_music),
              onPressed: () => showRecordingsSheet(context, audio),
              child: Text(t.audio.recordings),
            ),
          ],
          builder: (context, controller, _) => ToolbarIconButton(
            tooltip: t.audio.title,
            onPressed: () =>
                controller.isOpen ? controller.close() : controller.open(),
            padding: padding,
            child: const Icon(Icons.mic),
          ),
        );
      },
    );
  }
}

/// The bar above the toolbar while recording or playing.
///
/// While recording, leaving the editor stops and saves the recording
/// first.
class NoteAudioBar extends StatelessWidget {
  const new({super.key, required this.audio});

  final NoteAudio audio;

  @override
  Widget build(BuildContext context) {
    if (!NoteAudio.isSupported) return const SizedBox.shrink();
    return ListenableBuilder(
      listenable: audio,
      builder: (context, _) {
        final Widget? content;
        if (audio.isRecording) {
          content = _RecordingBar(audio: audio);
        } else if (audio.current case final recording?) {
          content = _PlayerBar(audio: audio, recording: recording);
        } else {
          content = null;
        }
        return PopScope(
          canPop: !audio.isRecording,
          onPopInvokedWithResult: (didPop, _) {
            if (!didPop && audio.isRecording) {
              audio.stopRecordingAndLeave(context);
            }
          },
          child: content == null
              ? const SizedBox.shrink()
              : Material(
                  color: ColorScheme.of(context).surfaceContainer,
                  child: SafeArea(
                    top: false,
                    bottom: false,
                    child: Padding(
                      padding: const .symmetric(horizontal: 8),
                      child: content,
                    ),
                  ),
                ),
        );
      },
    );
  }
}

class _RecordingBar extends StatefulWidget {
  const new({required this.audio});

  final NoteAudio audio;

  @override
  State<_RecordingBar> createState() => _RecordingBarState();
}

class _RecordingBarState extends State<_RecordingBar> {
  late final Timer _timer;

  @override
  void initState() {
    super.initState();
    _timer = Timer.periodic(
      const Duration(milliseconds: 500),
      (_) => setState(() {}),
    );
  }

  @override
  void dispose() {
    _timer.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final since = widget.audio.recordingSince;
    final elapsed = since == null
        ? Duration.zero
        : DateTime.now().difference(since);
    return Row(
      children: [
        Icon(Icons.fiber_manual_record, color: ColorScheme.of(context).error),
        const SizedBox(width: 8),
        Text(
          t.audio.recordingFor(time: formatAudioDuration(elapsed)),
          style: const TextStyle(fontFeatures: [FontFeature.tabularFigures()]),
        ),
        const Spacer(),
        TextButton.icon(
          onPressed: widget.audio.stopRecording,
          icon: const Icon(Icons.stop),
          label: Text(t.audio.stopRecording),
        ),
      ],
    );
  }
}

class _PlayerBar extends StatefulWidget {
  const new({required this.audio, required this.recording});

  final NoteAudio audio;
  final AudioRecording recording;

  @override
  State<_PlayerBar> createState() => _PlayerBarState();
}

class _PlayerBarState extends State<_PlayerBar> {
  /// The slider's position while it's dragged.
  double? _dragging;

  @override
  Widget build(BuildContext context) {
    final audio = widget.audio;
    // Another recording's state doesn't apply.
    final player = audio.isLoaded(widget.recording) ? audio.player : null;
    return StreamBuilder<PlayerState>(
      stream: player?.playerStateStream,
      builder: (context, _) {
        final playing =
            player != null &&
            player.playing &&
            player.processingState != ProcessingState.completed;
        return StreamBuilder<Duration>(
          stream: player?.positionStream,
          builder: (context, snapshot) {
            final total = player?.duration ?? widget.recording.duration;
            final position = snapshot.data ?? Duration.zero;
            final max = total.inMilliseconds.toDouble();
            final value = (_dragging ?? position.inMilliseconds.toDouble())
                .clamp(0.0, max > 0 ? max : 1.0);
            const figures = TextStyle(
              fontFeatures: [FontFeature.tabularFigures()],
            );
            return Row(
              children: [
                IconButton(
                  tooltip: playing ? t.audio.pause : t.audio.play,
                  onPressed: playing
                      ? audio.pause
                      : () => audio.play(widget.recording),
                  icon: Icon(playing ? Icons.pause : Icons.play_arrow),
                ),
                Text(
                  formatAudioDuration(Duration(milliseconds: value.round())),
                  style: figures,
                ),
                Expanded(
                  child: Slider(
                    value: value,
                    max: max > 0 ? max : 1.0,
                    onChanged: (value) => setState(() => _dragging = value),
                    onChangeEnd: (value) async {
                      await audio.seek(Duration(milliseconds: value.round()));
                      if (mounted) setState(() => _dragging = null);
                    },
                  ),
                ),
                Text(formatAudioDuration(total), style: figures),
                IconButton(
                  tooltip: t.audio.recordings,
                  onPressed: () => showRecordingsSheet(context, audio),
                  icon: const Icon(Icons.library_music),
                ),
                IconButton(
                  tooltip: t.audio.close,
                  onPressed: audio.close,
                  icon: const Icon(Icons.close),
                ),
              ],
            );
          },
        );
      },
    );
  }
}

/// Lists the note's recordings with their transcripts.
Future<void> showRecordingsSheet(BuildContext context, NoteAudio audio) =>
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (context) => ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.sizeOf(context).height * 0.8,
        ),
        child: _RecordingsSheet(audio: audio),
      ),
    );

class _RecordingsSheet extends StatelessWidget {
  const new({required this.audio});

  final NoteAudio audio;

  @override
  Widget build(BuildContext context) {
    final status = WhisperModelStatus.instance;
    return ListenableBuilder(
      listenable: Listenable.merge([audio, status]),
      builder: (context, _) {
        final recordings = audio.recordings;
        final download = status.progress;
        return ListView(
          shrinkWrap: true,
          padding: const .only(bottom: 16),
          children: [
            Padding(
              padding: const .symmetric(horizontal: 16),
              child: Text(
                t.audio.recordings,
                style: TextTheme.of(context).titleLarge,
              ),
            ),
            if (download != null)
              ListTile(
                leading: const Icon(Icons.download),
                title: Text(
                  t.audio.transcript.downloading(
                    percent: (download * 100).floor(),
                  ),
                ),
                subtitle: LinearProgressIndicator(value: download),
              ),
            if (recordings.isEmpty) ListTile(title: Text(t.audio.noRecordings)),
            for (final recording in recordings)
              _RecordingTile(audio: audio, recording: recording),
          ],
        );
      },
    );
  }
}

class _RecordingTile extends StatelessWidget {
  const new({required this.audio, required this.recording});

  final NoteAudio audio;
  final AudioRecording recording;

  Future<void> _confirmDelete(BuildContext context) async {
    final delete = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(t.audio.deleteTitle),
        content: Text(t.audio.deleteMessage),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: Text(t.common.cancel),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, true),
            child: Text(t.audio.delete),
          ),
        ],
      ),
    );
    if (delete ?? false) await audio.delete(recording);
  }

  @override
  Widget build(BuildContext context) {
    final localizations = MaterialLocalizations.of(context);
    final colorScheme = ColorScheme.of(context);
    final textTheme = TextTheme.of(context);
    final started = recording.startedAt;
    final transcribing = audio.isTranscribing(recording);
    final progress = audio.transcriptionProgress(recording);
    final error = audio.errors[recording];
    final strings = t.audio.transcript;

    return Column(
      crossAxisAlignment: .stretch,
      children: [
        ListTile(
          leading: IconButton(
            tooltip: t.audio.play,
            onPressed: () => audio.play(recording, at: Duration.zero),
            icon: const Icon(Icons.play_arrow),
          ),
          title: Text(
            '${localizations.formatMediumDate(started)} '
            '${localizations.formatTimeOfDay(TimeOfDay.fromDateTime(started))}',
          ),
          subtitle: Text(formatAudioDuration(recording.duration)),
          trailing: audio.editor.coreInfo.readOnly
              ? null
              : IconButton(
                  tooltip: t.audio.delete,
                  onPressed: () => _confirmDelete(context),
                  icon: const Icon(Icons.delete),
                ),
        ),
        Padding(
          padding: const .symmetric(horizontal: 16),
          child: Column(
            crossAxisAlignment: .stretch,
            children: [
              for (final segment in recording.segments)
                InkWell(
                  onTap: () => audio.play(recording, at: segment.start),
                  child: Padding(
                    padding: const .symmetric(vertical: 4),
                    child: Text.rich(
                      TextSpan(
                        children: [
                          TextSpan(
                            text: '${formatAudioDuration(segment.start)}  ',
                            style: TextStyle(color: colorScheme.primary),
                          ),
                          TextSpan(text: segment.text),
                        ],
                      ),
                    ),
                  ),
                ),
              if (transcribing) ...[
                const SizedBox(height: 4),
                LinearProgressIndicator(value: progress),
                Text(
                  strings.transcribing(
                    percent: ((progress ?? 0) * 100).floor(),
                  ),
                  style: textTheme.bodySmall,
                ),
              ] else if (error != null)
                Text(
                  strings.failed(message: error),
                  style: TextStyle(color: colorScheme.error),
                )
              else if (recording.isTranscribed && recording.segments.isEmpty)
                Text(strings.noSpeech, style: textTheme.bodySmall),
              if (!transcribing &&
                  !recording.isTranscribed &&
                  audio.canTranscribe)
                Align(
                  alignment: .centerLeft,
                  child: TextButton.icon(
                    onPressed: () => audio.transcribe(context, recording),
                    icon: const Icon(Icons.subtitles),
                    label: Text(
                      recording.transcribedUpTo != null
                          ? strings.resume
                          : strings.transcribe,
                    ),
                  ),
                ),
            ],
          ),
        ),
        const Divider(),
      ],
    );
  }
}
