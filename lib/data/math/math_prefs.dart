import 'dart:async';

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

  /// On this device where it's supported, otherwise off: either way,
  /// handwriting isn't sent anywhere until the user picks a server.
  final backend = PlainStow(
    'mathBackend',
    OnDeviceMathRecognizer.isSupported ? MathBackend.onDevice : MathBackend.off,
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

  /// Whether handwriting that looks like math is converted after a
  /// pause in writing (on-device backend only, see `MathAutoConverter`).
  /// Off by default: handwriting stays ink, and LaTeX is only used for
  /// answers, search and, if chosen, PDF export.
  final autoConvert = PlainStow('mathAutoConvert', false, volatile: _volatile);

  /// Whether handwritten math ending in `=` gets its answer written
  /// after it (on-device backend only, see `MathAnswers`).
  final answers = PlainStow('mathAnswers', true, volatile: _volatile);

  /// Whether answers include solutions of equations with one unknown,
  /// like `2x + 3 = 7` (see `MathAnswers`).
  final solve = PlainStow('mathSolve', true, volatile: _volatile);

  /// Whether to look for math in new handwriting: on-device only, since
  /// it runs on every pause and must not send anything anywhere.
  bool get autoConvertsNow =>
      OnDeviceMathRecognizer.isSupported &&
      backend.value == .onDevice &&
      autoConvert.value;

  /// Whether to write answers now: on-device only, like [autoConvertsNow].
  bool get answersNow =>
      OnDeviceMathRecognizer.isSupported &&
      backend.value == .onDevice &&
      answers.value;

  /// Downloads the on-device model if automatic conversion needs it.
  Future<void> downloadModelIfNeeded() async {
    if (!OnDeviceMathRecognizer.isSupported) return;
    await Future.wait([
      if (!backend.loaded) backend.waitUntilRead(),
      if (!autoConvert.loaded) autoConvert.waitUntilRead(),
      if (!answers.loaded) answers.waitUntilRead(),
    ]);
    if (autoConvertsNow || answersNow) {
      await TexTellerModelStatus.instance.downloadOnce();
    }
  }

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
