import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:saber/data/math/math_recognizer.dart';
import 'package:saber/data/math/server_math_recognizer.dart';

final _png = Uint8List.fromList([137, 80, 78, 71, 13, 10, 26, 10, 1, 2, 3]);
final _input = MathInput(png: _png);

http.Response _json(Object body, [int status = 200]) => http.Response(
  jsonEncode(body),
  status,
  headers: {'content-type': 'application/json'},
);

ServerMathRecognizer _recognizer(
  MockClientHandler handler, {
  String baseUrl = 'http://192.168.1.20:8765',
  String? token,
  Duration timeout = ServerMathRecognizer.defaultTimeout,
}) => ServerMathRecognizer(
  baseUrl: baseUrl,
  token: token,
  timeout: timeout,
  client: MockClient(handler),
);

void main() {
  group('ServerMathRecognizer request', () {
    test('posts the PNG to /v1/recognize with the token', () async {
      late http.Request sent;
      final recognizer = _recognizer((request) async {
        sent = request;
        return _json({'latex': 'x^2', 'confidence': null, 'engine': 'mock'});
      }, token: 'secret');

      await recognizer.recognize(_input);

      expect(sent.method, 'POST');
      expect(sent.url.toString(), 'http://192.168.1.20:8765/v1/recognize');
      expect(sent.headers['Content-Type'], 'image/png');
      expect(sent.headers['Authorization'], 'Bearer secret');
      expect(sent.bodyBytes, _png);
    });

    test('sends no Authorization header without a token', () async {
      for (final token in [null, '']) {
        late http.Request sent;
        await _recognizer((request) async {
          sent = request;
          return _json({'latex': 'x'});
        }, token: token).recognize(_input);
        expect(sent.headers.containsKey('Authorization'), isFalse);
      }
    });

    test('keeps a base path and ignores a trailing slash', () async {
      for (final baseUrl in [
        'https://example.ts.net/math',
        'https://example.ts.net/math/',
      ]) {
        late Uri url;
        await _recognizer((request) async {
          url = request.url;
          return _json({'latex': 'x'});
        }, baseUrl: baseUrl).recognize(_input);
        expect(url.toString(), 'https://example.ts.net/math/v1/recognize');
      }
    });
  });

  group('ServerMathRecognizer response', () {
    test('returns normalized LaTeX, confidence and engine', () async {
      final result = await _recognizer(
        (_) async => _json({
          'latex': r' $$\frac{a}{b}$$ ',
          'confidence': 0.75,
          'engine': 'texteller',
        }),
      ).recognize(_input);
      expect(result.latex, r'\frac{a}{b}');
      expect(result.confidence, 0.75);
      expect(result.engine, 'texteller');
    });

    test('accepts an integer confidence and a missing engine', () async {
      final result = await _recognizer(
        (_) async => _json({'latex': 'x', 'confidence': 1}),
      ).recognize(_input);
      expect(result.confidence, 1.0);
      expect(result.engine, 'server');
    });

    test('empty LaTeX throws MathEmptyResult', () async {
      for (final latex in ['', '   ', r'$$ $$']) {
        await expectLater(
          _recognizer((_) async => _json({'latex': latex})).recognize(_input),
          throwsA(isA<MathEmptyResult>()),
        );
      }
    });

    test('missing or non-string latex throws MathBadResponse', () async {
      for (final body in <Object>[
        {'engine': 'x'},
        {'latex': 3},
        [1, 2],
      ]) {
        await expectLater(
          _recognizer((_) async => _json(body)).recognize(_input),
          throwsA(isA<MathBadResponse>()),
        );
      }
    });

    test('non-JSON 200 throws MathBadResponse', () async {
      await expectLater(
        _recognizer((_) async => http.Response('<html>', 200))
            .recognize(_input),
        throwsA(isA<MathBadResponse>()),
      );
    });
  });

  group('ServerMathRecognizer errors', () {
    test('401 throws MathUnauthorized', () async {
      await expectLater(
        _recognizer(
          (_) async => _json({
            'error': 'unauthorized',
            'message': 'Missing or invalid bearer token.',
          }, 401),
        ).recognize(_input),
        throwsA(isA<MathUnauthorized>()),
      );
      // e.g. from a reverse proxy
      await expectLater(
        _recognizer((_) async => http.Response('Unauthorized', 401))
            .recognize(_input),
        throwsA(isA<MathUnauthorized>()),
      );
    });

    test('server error JSON throws MathServerError with its message', () {
      expect(
        _recognizer(
          (_) async => _json({
            'error': 'recognition_failed',
            'message': 'model exploded',
          }, 500),
        ).recognize(_input),
        throwsA(
          isA<MathServerError>()
              .having((e) => e.statusCode, 'statusCode', 500)
              .having((e) => e.message, 'message', 'model exploded'),
        ),
      );
    });

    test('non-JSON error throws MathServerError', () {
      expect(
        _recognizer((_) async => http.Response('Bad Gateway', 502))
            .recognize(_input),
        throwsA(
          isA<MathServerError>().having((e) => e.statusCode, 'statusCode', 502),
        ),
      );
    });

    test('connection failures throw MathServerUnreachable', () async {
      for (final error in [
        const SocketException('Connection refused'),
        http.ClientException('Connection closed'),
      ]) {
        await expectLater(
          _recognizer((_) async => throw error).recognize(_input),
          throwsA(
            isA<MathServerUnreachable>().having((e) => e.cause, 'cause', error),
          ),
        );
      }
    });

    test('an invalid base URL throws MathServerUnreachable', () async {
      var called = false;
      for (final baseUrl in ['', 'not a url', 'ftp://host', '192.168.1.2']) {
        await expectLater(
          _recognizer((_) async {
            called = true;
            return _json({'latex': 'x'});
          }, baseUrl: baseUrl).recognize(_input),
          throwsA(isA<MathServerUnreachable>()),
        );
      }
      expect(called, isFalse);
    });

    test('a slow server throws MathTimeout', () async {
      final never = Completer<http.Response>();
      await expectLater(
        _recognizer(
          (_) => never.future,
          timeout: const Duration(milliseconds: 10),
        ).recognize(_input),
        throwsA(
          isA<MathTimeout>().having(
            (e) => e.timeout,
            'timeout',
            const Duration(milliseconds: 10),
          ),
        ),
      );
    });
  });

  group('ServerMathRecognizer.checkHealth', () {
    test('GETs /v1/health and returns the engine', () async {
      late http.Request sent;
      final engine = await _recognizer((request) async {
        sent = request;
        return _json({'ok': true, 'api': 1, 'engine': 'texteller'});
      }, token: 't').checkHealth();
      expect(sent.method, 'GET');
      expect(sent.url.path, '/v1/health');
      expect(sent.headers['Authorization'], 'Bearer t');
      expect(engine, 'texteller');
    });

    test('a wrong token throws MathUnauthorized', () {
      expect(
        _recognizer((_) async => _json({'error': 'unauthorized'}, 401))
            .checkHealth(),
        throwsA(isA<MathUnauthorized>()),
      );
    });
  });

  test('parseBaseUrl', () {
    expect(
      ServerMathRecognizer.parseBaseUrl(' http://10.0.0.2:8765 '),
      isNotNull,
    );
    expect(
      ServerMathRecognizer.parseBaseUrl('https://mac.tail.ts.net'),
      isNotNull,
    );
    expect(ServerMathRecognizer.parseBaseUrl('10.0.0.2:8765'), isNull);
    expect(ServerMathRecognizer.parseBaseUrl('ftp://10.0.0.2'), isNull);
    expect(ServerMathRecognizer.parseBaseUrl('http://'), isNull);
    expect(ServerMathRecognizer.parseBaseUrl(''), isNull);
  });
}
