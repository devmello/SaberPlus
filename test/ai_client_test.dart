import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:saber/data/ai/ai_client.dart';
import 'package:saber/data/ai/anthropic_client.dart';
import 'package:saber/data/ai/openai_compatible_client.dart';

http.Response _json(Object body, [int status = 200]) => http.Response(
  jsonEncode(body),
  status,
  headers: {'content-type': 'application/json'},
);

AnthropicClient _claude(
  MockClientHandler handler, {
  String apiKey = 'test-key',
  String model = AnthropicClient.defaultModel,
  Duration timeout = AnthropicClient.defaultTimeout,
}) => AnthropicClient(
  apiKey: apiKey,
  model: model,
  timeout: timeout,
  client: MockClient(handler),
);

Map<String, dynamic> _claudeReply(
  List<Map<String, dynamic>> content, {
  String stopReason = 'end_turn',
}) => {
  'id': 'msg_test',
  'type': 'message',
  'role': 'assistant',
  'content': content,
  'stop_reason': stopReason,
};

Map<String, dynamic> _chatReply(
  Object? content, {
  String finishReason = 'stop',
  String? refusal,
}) => {
  'choices': [
    {
      'index': 0,
      'finish_reason': finishReason,
      'message': {'role': 'assistant', 'content': content, 'refusal': refusal},
    },
  ],
};

void main() {
  group('AnthropicClient', () {
    test('sends the Messages API request', () async {
      late http.Request sent;
      final client = _claude((request) async {
        sent = request;
        return _json(
          _claudeReply([
            {'type': 'text', 'text': 'A summary.'},
          ]),
        );
      });

      final reply = await client.complete(system: 'sys', prompt: 'note');

      expect(reply, 'A summary.');
      expect(sent.method, 'POST');
      expect(sent.url.toString(), 'https://api.anthropic.com/v1/messages');
      expect(sent.headers['x-api-key'], 'test-key');
      expect(sent.headers['anthropic-version'], AnthropicClient.apiVersion);
      expect(sent.headers['anthropic-beta'], AnthropicClient.fallbackBeta);
      expect(sent.headers['content-type'], startsWith('application/json'));
      final body = jsonDecode(sent.body) as Map<String, dynamic>;
      expect(body['model'], 'claude-opus-5-5');
      expect(body['max_tokens'], AnthropicClient.maxOutputTokens);
      expect(body['system'], 'sys');
      expect(body['messages'], [
        {'role': 'user', 'content': 'note'},
      ]);
      expect(body['output_config'], {'effort': 'low'});
      expect(body['fallbacks'], 'default');
      // Rejected by API version 2026-10-21 and by these models.
      expect(body, isNot(contains('temperature')));
      expect(body, isNot(contains('top_p')));
      expect(body, isNot(contains('top_k')));
      expect(body, isNot(contains('thinking')));
    });

    test('asks for JSON with a schema', () async {
      late Map<String, dynamic> body;
      final client = _claude((request) async {
        body = jsonDecode(request.body) as Map<String, dynamic>;
        return _json(
          _claudeReply([
            {'type': 'text', 'text': '{"corrections": []}'},
          ]),
        );
      });
      const schema = {'type': 'object'};

      await client.complete(system: 's', prompt: 'p', jsonSchema: schema);

      expect(body['output_config'], {
        'effort': 'low',
        'format': {'type': 'json_schema', 'schema': schema},
      });
    });

    test('has no fallbacks for Haiku', () async {
      late http.Request sent;
      final client = _claude((request) async {
        sent = request;
        return _json(
          _claudeReply([
            {'type': 'text', 'text': 'ok'},
          ]),
        );
      }, model: 'claude-haiku-5-5');

      await client.complete(system: 's', prompt: 'p');

      expect(sent.headers, isNot(contains('anthropic-beta')));
      expect(jsonDecode(sent.body), isNot(contains('fallbacks')));
    });

    test('joins text blocks and skips thinking blocks', () async {
      final client = _claude(
        (_) async => _json(
          _claudeReply([
            {'type': 'thinking', 'thinking': '', 'signature': 'x'},
            {'type': 'text', 'text': 'Hello '},
            {'type': 'text', 'text': 'world'},
          ]),
        ),
      );
      expect(await client.complete(system: 's', prompt: 'p'), 'Hello world');
    });

    test('reports a refusal', () async {
      final client = _claude(
        (_) async => _json(_claudeReply(const [], stopReason: 'refusal')),
      );
      await expectLater(
        client.complete(system: 's', prompt: 'p'),
        throwsA(isA<AiRefused>()),
      );
    });

    test('reports an empty reply', () async {
      final client = _claude(
        (_) async => _json(
          _claudeReply([
            {'type': 'text', 'text': '  '},
          ]),
        ),
      );
      await expectLater(
        client.complete(system: 's', prompt: 'p'),
        throwsA(isA<AiBadResponse>()),
      );
    });

    test('sends nothing without a key', () async {
      var requests = 0;
      final client = _claude((_) async {
        requests++;
        return _json({});
      }, apiKey: '');
      await expectLater(
        client.complete(system: 's', prompt: 'p'),
        throwsA(isA<AiNotConfigured>()),
      );
      await expectLater(
        client.checkConnection(),
        throwsA(isA<AiNotConfigured>()),
      );
      expect(requests, 0);
    });

    test('checks the connection with the Models API', () async {
      late http.Request sent;
      final client = _claude((request) async {
        sent = request;
        return _json({'id': 'claude-sonnet-5-5', 'type': 'model'});
      }, model: 'claude-sonnet-5-5');

      await client.checkConnection();

      expect(sent.method, 'GET');
      expect(
        sent.url.toString(),
        'https://api.anthropic.com/v1/models/claude-sonnet-5-5',
      );
      expect(sent.headers['x-api-key'], 'test-key');
      expect(sent.body, isEmpty, reason: 'no note text');
    });
  });

  group('errors', () {
    Future<void> expectError(http.Response response, Matcher matcher) async {
      final client = _claude((_) async => response);
      await expectLater(
        client.complete(system: 's', prompt: 'p'),
        throwsA(matcher),
      );
    }

    Map<String, dynamic> error(String message) => {
      'type': 'error',
      'error': {'type': 'some_error', 'message': message},
    };

    test('maps HTTP statuses', () async {
      await expectError(_json(error('bad key'), 401), isA<AiUnauthorized>());
      await expectError(_json(error('no model'), 404), isA<AiNotFound>());
      await expectError(_json(error('too big'), 413), isA<AiTooLong>());
      await expectError(_json(error('slow down'), 429), isA<AiRateLimited>());
      await expectError(
        _json(error('overloaded'), 529),
        isA<AiUnavailable>().having((e) => e.status, 'status', 529),
      );
      await expectError(_json(error('down'), 503), isA<AiUnavailable>());
    });

    test('keeps the message of other errors', () async {
      await expectError(
        _json(error('prompt is too long'), 400),
        isA<AiServerError>()
            .having((e) => e.status, 'status', 400)
            .having((e) => e.message, 'message', 'prompt is too long'),
      );
      // Ollama's format
      await expectError(
        _json({'error': 'model not loaded'}, 400),
        isA<AiServerError>().having(
          (e) => e.message,
          'message',
          'model not loaded',
        ),
      );
    });

    test('reports a reply that is not JSON', () async {
      await expectError(
        http.Response('<html>proxy</html>', 200),
        isA<AiBadResponse>(),
      );
    });

    test('reports no connection', () async {
      final client = _claude(
        (_) async => throw const SocketException('Failed host lookup'),
      );
      await expectLater(
        client.complete(system: 's', prompt: 'p'),
        throwsA(isA<AiUnreachable>()),
      );
    });

    test('times out', () async {
      final never = Completer<http.Response>();
      final client = _claude(
        (_) => never.future,
        timeout: const Duration(milliseconds: 10),
      );
      await expectLater(
        client.complete(system: 's', prompt: 'p'),
        throwsA(isA<AiTimeout>()),
      );
    });
  });

  group('OpenAiCompatibleClient', () {
    test('sends a Chat Completions request to OpenAI', () async {
      late http.Request sent;
      final client = OpenAiCompatibleClient.openAi(
        apiKey: 'test-key',
        model: OpenAiCompatibleClient.defaultOpenAiModel,
        client: MockClient((request) async {
          sent = request;
          return _json(_chatReply('Bonjour'));
        }),
      );

      expect(await client.complete(system: 'sys', prompt: 'note'), 'Bonjour');
      expect(client.serviceName, 'ChatGPT');
      expect(sent.method, 'POST');
      expect(sent.url.toString(), 'https://api.openai.com/v1/chat/completions');
      expect(sent.headers['Authorization'], 'Bearer test-key');
      final body = jsonDecode(sent.body) as Map<String, dynamic>;
      expect(body, {
        'model': 'gpt-6.2-sol',
        'messages': [
          {'role': 'system', 'content': 'sys'},
          {'role': 'user', 'content': 'note'},
        ],
      });
    });

    test('needs a key for OpenAI but not for a custom server', () async {
      var requests = 0;
      MockClient mock() => MockClient((_) async {
        requests++;
        return _json(_chatReply('ok'));
      });

      final openAi = OpenAiCompatibleClient.openAi(
        apiKey: '',
        model: 'gpt-6.2-sol',
        client: mock(),
      );
      await expectLater(
        openAi.complete(system: 's', prompt: 'p'),
        throwsA(isA<AiNotConfigured>()),
      );
      expect(requests, 0);

      late http.Request sent;
      final custom = OpenAiCompatibleClient.custom(
        baseUrl: 'http://192.168.1.20:11434',
        apiKey: '',
        model: 'llama3.2',
        client: MockClient((request) async {
          sent = request;
          return _json(_chatReply('ok'));
        }),
      );
      expect(await custom.complete(system: 's', prompt: 'p'), 'ok');
      expect(
        sent.url.toString(),
        'http://192.168.1.20:11434/v1/chat/completions',
      );
      expect(sent.headers, isNot(contains('Authorization')));
      expect(custom.serviceName, '192.168.1.20');
    });

    test('parses server URLs', () {
      String? parse(String url) =>
          OpenAiCompatibleClient.parseBaseUrl(url)?.toString();
      expect(parse('http://localhost:11434'), 'http://localhost:11434/v1');
      expect(parse('http://localhost:1234/v1/'), 'http://localhost:1234/v1');
      expect(
        parse(' https://ai.example.com/api/v1 '),
        'https://ai.example.com/api/v1',
      );
      expect(parse('localhost:11434'), isNull);
      expect(parse('ftp://example.com'), isNull);
      expect(parse(''), isNull);
    });

    test('reads content sent as parts', () async {
      final client = OpenAiCompatibleClient.custom(
        baseUrl: 'http://localhost:1234',
        apiKey: '',
        model: 'm',
        client: MockClient(
          (_) async => _json(
            _chatReply([
              {'type': 'text', 'text': 'a'},
              {'type': 'text', 'text': 'b'},
            ]),
          ),
        ),
      );
      expect(await client.complete(system: 's', prompt: 'p'), 'ab');
    });

    test('reports refusals', () async {
      Future<void> expectRefused(Map<String, dynamic> reply) async {
        final client = OpenAiCompatibleClient.openAi(
          apiKey: 'k',
          model: 'm',
          client: MockClient((_) async => _json(reply)),
        );
        await expectLater(
          client.complete(system: 's', prompt: 'p'),
          throwsA(isA<AiRefused>()),
        );
      }

      await expectRefused(_chatReply(null, finishReason: 'content_filter'));
      await expectRefused(_chatReply(null, refusal: "I can't help with that"));
    });

    test('reports a reply without choices', () async {
      final client = OpenAiCompatibleClient.openAi(
        apiKey: 'k',
        model: 'm',
        client: MockClient((_) async => _json({'choices': []})),
      );
      await expectLater(
        client.complete(system: 's', prompt: 'p'),
        throwsA(isA<AiBadResponse>()),
      );
    });

    test('checks the model is on the server', () async {
      late http.Request sent;
      OpenAiCompatibleClient custom(String model) =>
          OpenAiCompatibleClient.custom(
            baseUrl: 'http://localhost:11434',
            apiKey: 'secret',
            model: model,
            client: MockClient((request) async {
              sent = request;
              return _json({
                'object': 'list',
                'data': [
                  {'id': 'llama3.2:latest', 'object': 'model'},
                  {'id': 'qwen3:8b', 'object': 'model'},
                ],
              });
            }),
          );

      await custom('llama3.2').checkConnection();
      expect(sent.method, 'GET');
      expect(sent.url.toString(), 'http://localhost:11434/v1/models');
      expect(sent.headers['Authorization'], 'Bearer secret');

      await custom('qwen3:8b').checkConnection();
      await expectLater(
        custom('mistral').checkConnection(),
        throwsA(isA<AiNotFound>()),
      );
    });
  });
}
