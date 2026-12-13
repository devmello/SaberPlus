import 'package:material_ui/material_ui.dart';
import 'package:saber/components/audio/note_audio.dart';
import 'package:saber/components/settings/settings_button.dart';
import 'package:saber/components/settings/settings_subtitle.dart';
import 'package:saber/components/settings/settings_switch.dart';
import 'package:saber/data/audio/audio_prefs.dart';
import 'package:saber/data/audio/whisper/whisper_model.dart';
import 'package:saber/i18n/strings.g.dart';

/// The "Audio recordings" section of the settings page: transcription
/// settings, on devices that can transcribe.
class AudioSettings extends StatefulWidget {
  const new({super.key});

  @override
  State<AudioSettings> createState() => _AudioSettingsState();
}

class _AudioSettingsState extends State<AudioSettings> {
  final status = WhisperModelStatus.instance;

  @override
  void initState() {
    super.initState();
    if (!NoteAudio.isTranscriptionSupported) return;
    status.addListener(_onChanged);
    if (status.installed == null) status.refresh();
  }

  void _onChanged() => setState(() {});

  @override
  void dispose() {
    status.removeListener(_onChanged);
    super.dispose();
  }

  Future<void> _download() async {
    if (await NoteAudio.confirmModelDownload(context)) {
      await status.download();
    }
  }

  @override
  Widget build(BuildContext context) {
    if (!NoteAudio.isTranscriptionSupported) return const SizedBox.shrink();
    final strings = t.audio.settings;
    final size = '${(WhisperModel.totalBytes / 1e6).round()} MB';
    final progress = status.progress;
    final error = status.error;
    final installed = status.installed ?? false;
    return Column(
      crossAxisAlignment: .stretch,
      children: [
        SettingsSubtitle(subtitle: strings.title),
        SettingsButton(
          title: installed ? strings.model : strings.download,
          subtitle: progress != null
              ? t.audio.transcript.downloading(
                  percent: (progress * 100).floor(),
                )
              : installed
              ? strings.installed(size: size)
              : error != null
              ? t.audio.transcript.downloadFailed(message: error)
              : strings.notInstalled(size: size),
          icon: installed ? Icons.download_done : Icons.download,
          onPressed: installed || progress != null ? null : _download,
        ),
        if (installed)
          SettingsButton(
            title: strings.delete,
            icon: Icons.delete,
            onPressed: status.delete,
          ),
        SettingsSwitch(
          title: strings.autoTranscribe,
          subtitle: strings.autoTranscribeDescription,
          icon: Icons.subtitles,
          pref: audioStows.autoTranscribe,
        ),
      ],
    );
  }
}
