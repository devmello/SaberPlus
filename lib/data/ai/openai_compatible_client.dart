import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:saber/data/ai/ai_client.dart';

/// A model behind an OpenAI-compatible Chat Completions API:
/// OpenAI itself, or a server like Ollama or LM Studio.
///
/// `POST {baseUrl}/chat/completions` with
/// `{"model": ..., "messages": [...]}`.
class OpenAiCompatibleClient implements AiClient {
  new({
    required this.serviceName,
    required this.baseUrl,
    required this.apiKey,
    required this.model,
    required this.requiresKey,
    required this.maxInputChars,
    this.timeout = defaultTimeout,
    http.Client? client,
  }) : _client = client ?? http.Client();

  /// ChatGPT, with the user's own OpenAI API key.
  new openAi({
    required String apiKey,
    required String model,
    http.Client? client,
  }) : this(
         serviceName: 'ChatGPT',
         baseUrl: openAiBaseUrl,
         apiKey: apiKey,
         model: model,
         requiresKey: true,
         maxInputChars: 100000,
         client: client,
       );

  /// A server the user runs, e.g. Ollama or LM Studio.
  /// Local models often have small context windows, so less text is sent.
  new custom({
    required String baseUrl,
    required String apiKey,
    required String model,
    http.Client? client,
  }) : this(
         serviceName: parseBaseUrl(baseUrl)?.host ?? baseUrl,
         baseUrl: baseUrl,
         apiKey: apiKey,
         model: model,
         requiresKey: false,
         maxInputChars: 24000,
         client: client,
       );

  static const openAiBaseUrl = 'https://api.openai.com/v1';

  /// OpenAI's model for everyday work, as of December 2026.
  /// The settings let the user type another one.
  static const defaultOpenAiModel = 'gpt-6.2-sol';

  /// Local models can be slow on modest hardware.
  static const defaultTimeout = Duration(minutes: 3);

  @override
  final String serviceName;

  /// e.g. `https://api.openai.com/v1` or `http://192.168.1.20:11434/v1`.
  final String baseUrl;

  /// Sent as a bearer token if non-empty.
  final String apiKey;
  final String model;
  final bool requiresKey;

  @override
  final int maxInputChars;

  final Duration timeout;
  final http.Client _client;

  /// Parses a user-entered server URL. Returns null if it isn't an
  /// absolute http(s) URL. A URL without a path gets `/v1`, where Ollama
  /// and LM Studio serve their OpenAI-compatible APIs.
  static Uri? parseBaseUrl(String url) {
    final uri = Uri.tryParse(url.trim());
    if (uri == null) return null;
    if (uri.scheme != 'http' && uri.scheme != 'https') return null;
    if (uri.host.isEmpty) return null;
    var path = uri.path;
    while (path.endsWith('/')) {
      path = path.substring(0, path.length - 1);
    }
    return uri.replace(path: path.isEmpty ? '/v1' : path);
  }

  Uri _endpoint(String path) {
    final base = parseBaseUrl(baseUrl);
    if (base == null) throw const AiNotConfigured();
    return base.replace(path: '${base.path}/$path');
  }

  Map<String, String> get _authHeaders => {
    if (apiKey.isNotEmpty) 'Authorization': 'Bearer $apiKey',
  };

  void _checkConfigured() {
    if (requiresKey && apiKey.isEmpty) throw const AiNotConfigured();
    if (model.isEmpty) throw const AiNotConfigured();
    if (parseBaseUrl(baseUrl) == null) throw const AiNotConfigured();
  }

  @override
  Future<String> complete({
    required String system,
    required String prompt,
    // Not every compatible server supports `response_format`,
    // so JSON replies rely on the instructions.
    Map<String, dynamic>? jsonSchema,
  }) async {
    _checkConfigured();
    final json = await sendAiRequest(
      () => _client.post(
        _endpoint('chat/completions'),
        headers: {..._authHeaders, 'Content-Type': 'application/json'},
        body: jsonEncode({
          'model': model,
          'messages': [
            {'role': 'system', 'content': system},
            {'role': 'user', 'content': prompt},
          ],
        }),
      ),
      timeout: timeout,
    );

    final choices = json['choices'];
    if (choices is! List || choices.isEmpty) {
      throw const AiBadResponse('Missing "choices"');
    }
    final choice = choices.first;
    if (choice is! Map<String, dynamic>) {
      throw const AiBadResponse('Invalid choice');
    }
    if (choice['finish_reason'] == 'content_filter') throw const AiRefused();
    final message = choice['message'];
    if (message is! Map<String, dynamic>) {
      throw const AiBadResponse('Missing "message"');
    }
    if (message['refusal'] case final String refusal when refusal.isNotEmpty) {
      throw const AiRefused();
    }
    final text = switch (message['content']) {
      final String text => text,
      // Some servers send a list of parts.
      final List<dynamic> parts =>
        parts
            .whereType<Map<String, dynamic>>()
            .map((part) => part['text'])
            .whereType<String>()
            .join(),
      _ => '',
    };
    if (text.trim().isEmpty) throw const AiBadResponse('No text in reply');
    return text;
  }

  /// Lists the server's models, which checks the address and key without
  /// using the model, and checks that [model] is among them.
  @override
  Future<void> checkConnection() async {
    _checkConfigured();
    final json = await sendAiRequest(
      () => _client.get(_endpoint('models'), headers: _authHeaders),
      timeout: const Duration(seconds: 15),
    );
    final data = json['data'];
    if (data is! List) return; // can't tell, but the server answered
    final ids = data
        .whereType<Map<String, dynamic>>()
        .map((entry) => entry['id'])
        .whereType<String>()
        .toSet();
    // Ollama lists `llama3.2:latest` but also accepts `llama3.2`.
    if (ids.isNotEmpty &&
        !ids.contains(model) &&
        !ids.contains('$model:latest')) {
      throw const AiNotFound();
    }
  }

  @override
  void close() => _client.close();
}
