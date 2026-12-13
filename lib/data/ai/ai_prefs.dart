import 'package:http/http.dart' as http;
import 'package:saber/data/ai/ai_client.dart';
import 'package:saber/data/ai/anthropic_client.dart';
import 'package:saber/data/ai/openai_compatible_client.dart';
import 'package:saber/data/prefs.dart';
import 'package:stow/stow.dart';
import 'package:stow_codecs/stow_codecs.dart';
import 'package:stow_plain/stow_plain.dart';
import 'package:stow_secure/stow_secure.dart';

/// Which AI service the writing tools use.
enum AiProvider {
  /// Nothing is sent anywhere. Only the on-device tools work.
  off,

  /// Anthropic's Claude API, with the user's own API key.
  claude,

  /// OpenAI's API (ChatGPT's models), with the user's own API key.
  openAi,

  /// A server with an OpenAI-compatible API, e.g. Ollama or LM Studio.
  custom,
}

final aiStows = AiStows();

/// Settings for the AI writing tools.
///
/// These live outside [Stows] to keep this feature separate from
/// upstream Saber, but follow the same rule: only the main isolate
/// reads and writes them.
class AiStows {
  static bool get _volatile => stows.customDataDir.volatile;

  /// Off until the user picks a service and accepts the consent dialog.
  final provider = PlainStow(
    'aiProvider',
    AiProvider.off,
    codec: const EnumCodec(AiProvider.values),
    volatile: _volatile,
  );

  final claudeKey = SecureStow('aiClaudeKey', '', volatile: _volatile);
  final claudeModel = PlainStow(
    'aiClaudeModel',
    AnthropicClient.defaultModel,
    volatile: _volatile,
  );

  final openAiKey = SecureStow('aiOpenAiKey', '', volatile: _volatile);
  final openAiModel = PlainStow(
    'aiOpenAiModel',
    OpenAiCompatibleClient.defaultOpenAiModel,
    volatile: _volatile,
  );

  final customUrl = PlainStow('aiCustomUrl', '', volatile: _volatile);
  final customKey = SecureStow('aiCustomKey', '', volatile: _volatile);
  final customModel = PlainStow('aiCustomModel', '', volatile: _volatile);

  /// The language last translated into (see `TranslationLanguages`),
  /// or empty to suggest the app's language.
  final translateTo = PlainStow('aiTranslateTo', '', volatile: _volatile);

  Future<void> _load(Iterable<Stow<dynamic, dynamic, dynamic>> all) =>
      Future.wait([
        for (final stow in all)
          if (!stow.loaded) stow.waitUntilRead(),
      ]);

  /// Whether an AI service is chosen. Reads the setting if needed.
  Future<bool> isOn() async {
    await _load([provider]);
    return provider.value != .off;
  }

  /// The client for the chosen service, or null if it's off.
  ///
  /// The client throws [AiNotConfigured] when used if the key, address
  /// or model is missing.
  Future<AiClient?> createClient({http.Client? httpClient}) async {
    await _load([
      provider,
      claudeKey,
      claudeModel,
      openAiKey,
      openAiModel,
      customUrl,
      customKey,
      customModel,
    ]);
    return switch (provider.value) {
      .off => null,
      .claude => AnthropicClient(
        apiKey: claudeKey.value.trim(),
        model: claudeModel.value.trim(),
        client: httpClient,
      ),
      .openAi => OpenAiCompatibleClient.openAi(
        apiKey: openAiKey.value.trim(),
        model: openAiModel.value.trim(),
        client: httpClient,
      ),
      .custom => OpenAiCompatibleClient.custom(
        baseUrl: customUrl.value.trim(),
        apiKey: customKey.value.trim(),
        model: customModel.value.trim(),
        client: httpClient,
      ),
    };
  }
}
