import 'package:saber/data/prefs.dart';
import 'package:stow_plain/stow_plain.dart';

final audioStows = AudioStows();

/// Settings for audio recordings.
///
/// These live outside [Stows] to keep this feature separate from
/// upstream Saber, but follow the same rule: only the main isolate
/// reads and writes them.
class AudioStows {
  static bool get _volatile => stows.customDataDir.volatile;

  /// Whether a recording is transcribed when it stops, if the
  /// speech-to-text model is downloaded. Nothing is downloaded for it.
  final autoTranscribe = PlainStow(
    'audioAutoTranscribe',
    true,
    volatile: _volatile,
  );
}
