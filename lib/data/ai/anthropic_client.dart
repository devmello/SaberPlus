import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:saber/data/ai/ai_client.dart';

/// Claude, through the Anthropic Messages API, with the user's own key.
///
/// Dart has no official Anthropic SDK, so this calls the HTTP API directly:
/// `POST https://api.anthropic.com/v1/messages`.
class AnthropicClient implements AiClient {
  new({
    required this.apiKey,
    required this.model,
    this.timeout = defaultTimeout,
    http.Client? client,
  }) : _client = client ?? http.Client();

  /// The models offered in the settings, most capable first.
  static const models = [
    'claude-opus-5-5',
    'claude-sonnet-5-5',
    'claude-haiku-5-5',
  ];
  static const defaultModel = 'claude-opus-5-5';

  static const apiVersion = '2026-10-21';

  /// Lets Opus and Sonnet retry on another Claude model when they decline
  /// a request (`fallbacks: "default"`). Haiku has no fallback.
  static const fallbackBeta = 'server-side-fallback-2026-07-01';

  static const defaultTimeout = Duration(minutes: 3);

  /// Enough for any summary or translation the tools ask for.
  static const maxOutputTokens = 16000;

  static final _baseUrl = Uri.parse('https://api.anthropic.com/v1/');

  final String apiKey;
  final String model;
  final Duration timeout;
  final http.Client _client;

  @override
  String get serviceName => 'Claude';

  @override
  int get maxInputChars => 100000;

  bool get _hasFallbacks =>
      model.startsWith('claude-opus-') || model.startsWith('claude-sonnet-');

  Map<String, String> get _headers => {
    'x-api-key': apiKey,
    'anthropic-version': apiVersion,
  };

  void _checkConfigured() {
    if (apiKey.isEmpty || model.isEmpty) throw const AiNotConfigured();
  }

  @override
  Future<String> complete({
    required String system,
    required String prompt,
    Map<String, dynamic>? jsonSchema,
  }) async {
    _checkConfigured();
    final body = {
      'model': model,
      'max_tokens': maxOutputTokens,
      'system': system,
      'messages': [
        {'role': 'user', 'content': prompt},
      ],
      'output_config': {
        // Short writing tasks; the user is waiting.
        'effort': 'low',
        if (jsonSchema != null)
          'format': {'type': 'json_schema', 'schema': jsonSchema},
      },
      if (_hasFallbacks) 'fallbacks': 'default',
    };
    final json = await sendAiRequest(
      () => _client.post(
        _baseUrl.resolve('messages'),
        headers: {
          ..._headers,
          'content-type': 'application/json',
          if (_hasFallbacks) 'anthropic-beta': fallbackBeta,
        },
        body: jsonEncode(body),
      ),
      timeout: timeout,
    );

    if (json['stop_reason'] == 'refusal') throw const AiRefused();
    final content = json['content'];
    if (content is! List) throw const AiBadResponse('Missing "content"');
    // Skip thinking blocks and anything else that isn't text.
    final text = content
        .whereType<Map<String, dynamic>>()
        .where((block) => block['type'] == 'text')
        .map((block) => block['text'])
        .whereType<String>()
        .join();
    if (text.trim().isEmpty) throw const AiBadResponse('No text in reply');
    return text;
  }

  /// Looks the model up in the Models API, which checks the key too
  /// and costs nothing.
  @override
  Future<void> checkConnection() async {
    _checkConfigured();
    await sendAiRequest(
      () => _client.get(
        _baseUrl.resolve('models/${Uri.encodeComponent(model)}'),
        headers: _headers,
      ),
      timeout: const Duration(seconds: 15),
    );
  }

  @override
  void close() => _client.close();
}
