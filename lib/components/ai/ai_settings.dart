import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:saber/components/ai/writing_tools.dart';
import 'package:saber/components/settings/settings_button.dart';
import 'package:saber/components/settings/settings_dropdown.dart';
import 'package:saber/components/settings/settings_subtitle.dart';
import 'package:saber/components/theming/adaptive_alert_dialog.dart';
import 'package:saber/components/theming/adaptive_toggle_buttons.dart';
import 'package:saber/data/ai/ai_client.dart';
import 'package:saber/data/ai/ai_prefs.dart';
import 'package:saber/data/ai/anthropic_client.dart';
import 'package:saber/data/ai/offline_translator.dart';
import 'package:saber/data/ai/openai_compatible_client.dart';
import 'package:saber/data/ai/spell_check.dart';
import 'package:saber/i18n/strings.g.dart';
import 'package:stow/stow.dart';

/// The "AI assistant" section of the settings page.
class AiSettings extends StatefulWidget {
  const new({super.key});

  @override
  State<AiSettings> createState() => _AiSettingsState();
}

class _AiSettingsState extends State<AiSettings> {
  var testing = false;

  @override
  void initState() {
    super.initState();
    aiStows.provider.addListener(_onChanged);
    if (!aiStows.provider.loaded) aiStows.provider.waitUntilRead();
  }

  void _onChanged() => setState(() {});

  @override
  void dispose() {
    aiStows.provider.removeListener(_onChanged);
    super.dispose();
  }

  static String _providerName(AiProvider provider) {
    final strings = t.ai.settings.providers;
    return switch (provider) {
      .off => strings.off,
      .claude => strings.claude,
      .openAi => strings.openAi,
      .custom => strings.custom,
    };
  }

  /// Turning on a service first asks for consent, naming the service and
  /// what is sent to it.
  Future<void> _setProvider(AiProvider provider) async {
    if (provider == aiStows.provider.value) return;
    if (provider != .off && !await _confirm(provider)) return;
    aiStows.provider.value = provider;
  }

  Future<bool> _confirm(AiProvider provider) async {
    final strings = t.ai.settings;
    final service = switch (provider) {
      .claude => strings.services.claude,
      .openAi => strings.services.openAi,
      .custom || .off => strings.services.custom,
    };
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AdaptiveAlertDialog(
        title: Text(strings.consent.title(service: service)),
        content: Text(strings.consent.body(service: service)),
        actions: [
          CupertinoDialogAction(
            onPressed: () => Navigator.pop(context, false),
            child: Text(t.common.cancel),
          ),
          CupertinoDialogAction(
            isDefaultAction: true,
            onPressed: () => Navigator.pop(context, true),
            child: Text(strings.consent.confirm),
          ),
        ],
      ),
    );
    return confirmed ?? false;
  }

  Future<void> _testConnection() async {
    final messenger = ScaffoldMessenger.of(context);
    void show(String message) =>
        messenger.showSnackBar(SnackBar(content: Text(message)));

    if (aiStows.provider.value == .custom &&
        OpenAiCompatibleClient.parseBaseUrl(aiStows.customUrl.value) == null) {
      show(t.ai.settings.invalidUrl);
      return;
    }
    final client = await aiStows.createClient();
    if (client == null) return;
    setState(() => testing = true);
    try {
      await client.checkConnection();
      show(t.ai.settings.connected(service: client.serviceName));
    } on AiException catch (e) {
      show(WritingTools.errorMessage(e, client.serviceName).$1);
    } finally {
      client.close();
      if (mounted) setState(() => testing = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final strings = t.ai.settings;
    final provider = aiStows.provider.value;
    return Column(
      crossAxisAlignment: .stretch,
      children: [
        SettingsSubtitle(subtitle: strings.title),
        _ProviderTile(
          title: strings.provider,
          subtitle: strings.providerDescription,
          value: provider,
          nameOf: _providerName,
          onChanged: _setProvider,
        ),
        switch (provider) {
          .off => _offlineHint(),
          .claude => Column(
            crossAxisAlignment: .stretch,
            children: [
              _SettingsTextField(
                title: strings.apiKey,
                subtitle: strings.claudeKeyDescription,
                icon: Icons.key,
                pref: aiStows.claudeKey,
                obscureText: true,
              ),
              SettingsDropdown<String>(
                title: strings.model,
                subtitle: strings.claudeModelDescription,
                icon: Icons.psychology,
                pref: aiStows.claudeModel,
                options: [
                  for (final model in AnthropicClient.models)
                    ToggleButtonsOption(model, Text(model)),
                ],
              ),
            ],
          ),
          .openAi => Column(
            crossAxisAlignment: .stretch,
            children: [
              _SettingsTextField(
                title: strings.apiKey,
                subtitle: strings.openAiKeyDescription,
                icon: Icons.key,
                pref: aiStows.openAiKey,
                obscureText: true,
              ),
              _SettingsTextField(
                title: strings.model,
                subtitle: strings.openAiModelDescription(
                  model: OpenAiCompatibleClient.defaultOpenAiModel,
                ),
                icon: Icons.psychology,
                pref: aiStows.openAiModel,
              ),
            ],
          ),
          .custom => Column(
            crossAxisAlignment: .stretch,
            children: [
              _SettingsTextField(
                title: strings.customUrl,
                subtitle: strings.customUrlDescription,
                icon: Icons.dns,
                pref: aiStows.customUrl,
                keyboardType: .url,
              ),
              _SettingsTextField(
                title: strings.customKey,
                subtitle: strings.customKeyDescription,
                icon: Icons.key,
                pref: aiStows.customKey,
                obscureText: true,
              ),
              _SettingsTextField(
                title: strings.model,
                subtitle: strings.customModelDescription,
                icon: Icons.psychology,
                pref: aiStows.customModel,
              ),
            ],
          ),
        },
        if (provider != .off)
          SettingsButton(
            title: strings.testConnection,
            subtitle: strings.testConnectionDescription,
            icon: Icons.network_check,
            onPressed: testing ? null : _testConnection,
          ),
      ],
    );
  }

  /// Says what works without an AI assistant, where anything does.
  Widget _offlineHint() {
    if (!OfflineTranslation.isAvailable && !SpellCheck.isPlatformAvailable) {
      return const SizedBox.shrink();
    }
    return Padding(
      padding: const .symmetric(horizontal: 16, vertical: 4),
      child: Text(
        t.ai.settings.offline,
        style: TextTheme.of(context).bodySmall,
      ),
    );
  }
}

/// Picks the AI service. Unlike [SettingsDropdown], it doesn't change the
/// setting directly, so turning a service on can ask for consent first.
class _ProviderTile extends StatelessWidget {
  const new({
    required this.title,
    required this.subtitle,
    required this.value,
    required this.nameOf,
    required this.onChanged,
  });

  final String title;
  final String subtitle;
  final AiProvider value;
  final String Function(AiProvider) nameOf;
  final ValueChanged<AiProvider> onChanged;

  @override
  Widget build(BuildContext context) {
    return ListTile(
      contentPadding: const .symmetric(vertical: 4, horizontal: 16),
      leading: const Icon(Icons.auto_awesome),
      title: Text(title, style: const TextStyle(fontSize: 18)),
      subtitle: Text(subtitle, style: const TextStyle(fontSize: 13)),
      trailing: PopupMenuButton<AiProvider>(
        initialValue: value,
        onSelected: onChanged,
        itemBuilder: (context) => [
          for (final provider in AiProvider.values)
            PopupMenuItem(value: provider, child: Text(nameOf(provider))),
        ],
        child: Padding(
          padding: const .symmetric(horizontal: 8, vertical: 8),
          child: Row(
            mainAxisSize: .min,
            children: [Text(nameOf(value)), const Icon(Icons.arrow_drop_down)],
          ),
        ),
      ),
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
