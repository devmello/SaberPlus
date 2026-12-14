import 'package:material_ui/material_ui.dart';
import 'package:saber/components/settings/settings_button.dart';
import 'package:saber/components/settings/settings_selection.dart';
import 'package:saber/components/settings/settings_subtitle.dart';
import 'package:saber/components/settings/settings_switch.dart';
import 'package:saber/components/theming/adaptive_toggle_buttons.dart';
import 'package:saber/data/math/math_prefs.dart';
import 'package:saber/data/math/math_recognizer.dart';
import 'package:saber/data/math/on_device_math_recognizer.dart';
import 'package:saber/data/math/server_math_recognizer.dart';
import 'package:saber/data/math/texteller/texteller_model.dart';
import 'package:saber/data/prefs.dart';
import 'package:saber/i18n/strings.g.dart';
import 'package:stow/stow.dart';

/// The "Math recognition" section of the settings page.
class MathSettings extends StatefulWidget {
  const new({super.key});

  @override
  State<MathSettings> createState() => _MathSettingsState();
}

class _MathSettingsState extends State<MathSettings> {
  /// [MathStows.backend] as an int, for [SettingsSelection].
  static final _backend = TransformedStow(
    mathStows.backend,
    (MathBackend value) => value.index,
    (int value) => MathBackend.values[value],
  );

  var testing = false;

  @override
  void initState() {
    super.initState();
    mathStows.backend.addListener(_onChanged);
  }

  void _onChanged() => setState(() {});

  @override
  void dispose() {
    mathStows.backend.removeListener(_onChanged);
    super.dispose();
  }

  Future<void> testConnection() async {
    final messenger = ScaffoldMessenger.of(context);
    void show(String message) =>
        messenger.showSnackBar(SnackBar(content: Text(message)));

    final url = mathStows.serverUrl.value.trim();
    if (ServerMathRecognizer.parseBaseUrl(url) == null) {
      show(t.math.settings.invalidUrl);
      return;
    }
    setState(() => testing = true);
    final recognizer = ServerMathRecognizer(
      baseUrl: url,
      token: mathStows.serverToken.value.trim(),
      timeout: const Duration(seconds: 10),
    );
    try {
      final engine = await recognizer.checkHealth();
      show(t.math.settings.connected(engine: engine));
    } on MathRecognitionException catch (e) {
      show(switch (e) {
        MathServerUnreachable() => t.math.errors.unreachable(url: url),
        MathTimeout() => t.math.errors.timeout,
        MathUnauthorized() => t.math.errors.unauthorized,
        MathServerError(:final message) => t.math.errors.server(
          message: message,
        ),
        MathBadResponse() ||
        MathModelError() ||
        MathEmptyResult() => t.math.errors.badResponse,
      });
    } finally {
      recognizer.close();
      if (mounted) setState(() => testing = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final isServer = mathStows.backend.value == .server;
    return Column(
      crossAxisAlignment: .stretch,
      children: [
        SettingsSubtitle(subtitle: t.math.settings.title),
        SettingsSelection(
          title: t.math.settings.backend,
          subtitle: t.math.settings.backendDescription,
          icon: Icons.functions,
          pref: _backend,
          optionsWidth: 120,
          options: [
            ToggleButtonsOption(
              MathBackend.off.index,
              Text(t.math.settings.backends.off),
            ),
            ToggleButtonsOption(
              MathBackend.server.index,
              Text(t.math.settings.backends.server),
            ),
            if (OnDeviceMathRecognizer.isSupported)
              ToggleButtonsOption(
                MathBackend.onDevice.index,
                Text(t.math.settings.backends.onDevice),
              ),
          ],
        ),
        if (mathStows.backend.value == .onDevice &&
            OnDeviceMathRecognizer.isSupported) ...[
          const _OnDeviceModel(),
          SettingsSwitch(
            title: t.math.settings.autoConvert,
            subtitle: t.math.settings.autoConvertDescription,
            icon: Icons.auto_fix_high,
            pref: mathStows.autoConvert,
          ),
          SettingsSwitch(
            title: t.math.settings.answers,
            subtitle: t.math.settings.answersDescription,
            icon: Icons.calculate,
            pref: mathStows.answers,
          ),
          SettingsSwitch(
            title: t.math.settings.solve,
            subtitle: t.math.settings.solveDescription,
            icon: Icons.functions,
            pref: mathStows.solve,
          ),
        ],
        if (isServer) ...[
          _SettingsTextField(
            title: t.math.settings.serverUrl,
            subtitle: t.math.settings.serverUrlDescription,
            icon: Icons.dns,
            pref: mathStows.serverUrl,
            keyboardType: .url,
          ),
          _SettingsTextField(
            title: t.math.settings.token,
            subtitle: t.math.settings.tokenDescription,
            icon: Icons.key,
            pref: mathStows.serverToken,
            obscureText: true,
          ),
          SettingsButton(
            title: t.math.settings.testConnection,
            icon: Icons.network_check,
            onPressed: testing ? null : testConnection,
          ),
        ],
        SettingsSwitch(
          title: t.math.settings.replaceStrokes,
          subtitle: t.math.settings.replaceStrokesDescription,
          icon: Icons.find_replace,
          pref: mathStows.replaceStrokes,
        ),
      ],
    );
  }
}

/// Downloads or deletes the on-device model.
class _OnDeviceModel extends StatefulWidget {
  const new();

  @override
  State<_OnDeviceModel> createState() => _OnDeviceModelState();
}

class _OnDeviceModelState extends State<_OnDeviceModel> {
  final status = TexTellerModelStatus.instance;

  @override
  void initState() {
    super.initState();
    status.addListener(_onChanged);
    if (status.installed == null) status.refresh();
  }

  void _onChanged() => setState(() {});

  @override
  void dispose() {
    status.removeListener(_onChanged);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final strings = t.math.settings.model;
    final size = '${(TexTellerModel.totalBytes / 1e6).round()} MB';
    final progress = status.progress;
    final error = status.error;
    final installed = status.installed ?? false;
    return Column(
      crossAxisAlignment: .stretch,
      children: [
        SettingsButton(
          title: installed ? strings.title : strings.download,
          subtitle: progress != null
              ? strings.downloading(percent: (progress * 100).floor())
              : installed
              ? strings.installed(size: size)
              : error != null
              ? strings.failed(message: error)
              : strings.notInstalled(size: size),
          icon: installed ? Icons.download_done : Icons.download,
          onPressed: installed || progress != null ? null : status.download,
        ),
        if (installed)
          SettingsButton(
            title: strings.delete,
            icon: Icons.delete,
            onPressed: status.delete,
          ),
      ],
    );
  }
}

/// A text setting that saves as you type.
class _SettingsTextField extends StatefulWidget {
  const new({
    required this.title,
    required this.subtitle,
    required this.icon,
    required this.pref,
    this.keyboardType,
    this.obscureText = false,
  });

  final String title;
  final String subtitle;
  final IconData icon;
  final Stow<dynamic, String, dynamic> pref;
  final TextInputType? keyboardType;
  final bool obscureText;

  @override
  State<_SettingsTextField> createState() => _SettingsTextFieldState();
}

class _SettingsTextFieldState extends State<_SettingsTextField> {
  late final controller = TextEditingController(text: widget.pref.value);

  @override
  void initState() {
    super.initState();
    if (!widget.pref.loaded) {
      widget.pref.waitUntilRead().then((_) {
        if (mounted && controller.text.isEmpty) {
          controller.text = widget.pref.value;
        }
      });
    }
  }

  @override
  void dispose() {
    controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return ListTile(
      contentPadding: const .symmetric(vertical: 4, horizontal: 16),
      leading: Icon(widget.icon),
      title: Padding(
        padding: const .only(bottom: 4),
        child: TextField(
          controller: controller,
          onChanged: (value) => widget.pref.value = value,
          keyboardType: widget.keyboardType,
          obscureText: widget.obscureText,
          autocorrect: false,
          enableSuggestions: false,
          decoration: InputDecoration(labelText: widget.title),
        ),
      ),
      subtitle: Text(widget.subtitle, style: const TextStyle(fontSize: 13)),
    );
  }
}
