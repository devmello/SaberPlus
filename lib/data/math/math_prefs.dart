import 'package:saber/data/math/math_recognizer.dart';
import 'package:saber/data/math/on_device_math_recognizer.dart';
import 'package:saber/data/math/server_math_recognizer.dart';
import 'package:saber/data/math/texteller/texteller_model.dart';
import 'package:saber/data/prefs.dart';
import 'package:stow_codecs/stow_codecs.dart';
import 'package:stow_plain/stow_plain.dart';
import 'package:stow_secure/stow_secure.dart';

/// Where handwritten math is sent to be recognized.
enum MathBackend {
  /// Nothing is sent anywhere.
  off,

  /// A self-hosted server (see scripts/math_server).
  server,

  /// TexTeller on this device (Android only). Nothing is sent anywhere.
  onDevice,
}

final mathStows = MathStows();

/// Settings for converting handwritten math to LaTeX.
///
/// These live outside [Stows] to keep this feature separate from
/// upstream Saber, but follow the same rule: only the main isolate
/// reads and writes them.
class MathStows {
  static bool get _volatile => stows.customDataDir.volatile;

  /// Off by default: nothing is sent until the user picks a backend.
  final backend = PlainStow(
    'mathBackend',
    MathBackend.off,
    codec: const EnumCodec(MathBackend.values),
    volatile: _volatile,
  );

  final serverUrl = PlainStow('mathServerUrl', '', volatile: _volatile);

  final serverToken = SecureStow('mathServerToken', '', volatile: _volatile);

  /// Whether converting removes the handwriting.
  final replaceStrokes = PlainStow(
    'mathReplaceStrokes',
    true,
    volatile: _volatile,
  );

  /// The recognizer for the chosen backend, or null if it's off
  /// or not set up (no server URL, or no on-device model).
  Future<MathRecognizer?> createRecognizer() async {
    await Future.wait([
      if (!backend.loaded) backend.waitUntilRead(),
      if (!serverUrl.loaded) serverUrl.waitUntilRead(),
      if (!serverToken.loaded) serverToken.waitUntilRead(),
    ]);
    switch (backend.value) {
      case .off:
        return null;
      case .server:
        if (ServerMathRecognizer.parseBaseUrl(serverUrl.value) == null) {
          return null;
        }
        return ServerMathRecognizer(
          baseUrl: serverUrl.value.trim(),
          token: serverToken.value.trim(),
        );
      case .onDevice:
        if (!OnDeviceMathRecognizer.isSupported) return null;
        final directory = await TexTellerModel.defaultDirectory();
        if (!await TexTellerModel.isInstalled(directory)) return null;
        return OnDeviceMathRecognizer(modelDirectory: directory.path);
    }
  }
}
