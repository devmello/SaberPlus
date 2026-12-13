import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:saber/data/math/latex_utils.dart';
import 'package:saber/data/math/math_recognizer.dart';

/// Recognizes math with a self-hosted server (see `scripts/math_server/`).
///
/// API: `POST {baseUrl}/v1/recognize` with a PNG body returns
/// `{"latex": "...", "confidence": null, "engine": "texteller"}`.
/// Errors return `{"error": "<code>", "message": "..."}`.
class ServerMathRecognizer implements MathRecognizer {
  new({
    required this.baseUrl,
    this.token,
    this.timeout = defaultTimeout,
    http.Client? client,
  }) : _client = client ?? http.Client();

  static const defaultTimeout = Duration(seconds: 30);

  /// e.g. `http://192.168.1.20:8765`.
  final String baseUrl;

  /// Sent as a bearer token if non-empty.
  final String? token;

  final Duration timeout;
  final http.Client _client;

  @override
  String get id => 'server';

  /// Parses and checks a user-entered server URL.
  /// Returns null if it isn't an absolute http(s) URL.
  static Uri? parseBaseUrl(String url) {
    final uri = Uri.tryParse(url.trim());
    if (uri == null) return null;
    if (uri.scheme != 'http' && uri.scheme != 'https') return null;
    if (uri.host.isEmpty) return null;
    return uri;
  }

  Uri _endpoint(String path) {
    final base = parseBaseUrl(baseUrl);
    if (base == null) {
      throw MathServerUnreachable(FormatException('Invalid URL', baseUrl));
    }
    final basePath = base.path.endsWith('/')
        ? base.path.substring(0, base.path.length - 1)
        : base.path;
    return base.replace(path: '$basePath$path');
  }

  Map<String, String> get _authHeaders => {
    if (token?.isNotEmpty ?? false) 'Authorization': 'Bearer $token',
  };

  @override
  Future<MathRecognition> recognize(MathInput input) async {
    final json = await _send(
      () => _client.post(
        _endpoint('/v1/recognize'),
        headers: {..._authHeaders, 'Content-Type': 'image/png'},
        body: input.png,
      ),
    );

    final latex = json['latex'];
    if (latex is! String) {
      throw const MathBadResponse('Missing "latex" in response');
    }
    final normalized = normalizeLatex(latex);
    if (normalized.isEmpty) throw const MathEmptyResult();

    final confidence = json['confidence'];
    final engine = json['engine'];
    return MathRecognition(
      latex: normalized,
      confidence: confidence is num ? confidence.toDouble() : null,
      engine: engine is String ? engine : id,
    );
  }

  /// Checks that the server is reachable and the token is accepted.
  /// Returns the server's engine name.
  Future<String> checkHealth() async {
    final json = await _send(
      () => _client.get(_endpoint('/v1/health'), headers: _authHeaders),
    );
    final engine = json['engine'];
    return engine is String ? engine : id;
  }

  Future<Map<String, dynamic>> _send(
    Future<http.Response> Function() request,
  ) async {
    final http.Response response;
    try {
      response = await request().timeout(timeout);
    } on TimeoutException {
      throw MathTimeout(timeout);
    } on MathRecognitionException {
      rethrow;
    } catch (e) {
      // SocketException, http.ClientException, HandshakeException etc.
      throw MathServerUnreachable(e);
    }

    final Object? decoded;
    try {
      decoded = jsonDecode(utf8.decode(response.bodyBytes));
    } on FormatException {
      if (response.statusCode == 401) throw const MathUnauthorized();
      if (response.statusCode != 200) {
        throw MathServerError(response.statusCode, response.reasonPhrase ?? '');
      }
      throw const MathBadResponse('Response is not JSON');
    }
    if (decoded is! Map<String, dynamic>) {
      throw const MathBadResponse('Response is not a JSON object');
    }

    if (response.statusCode == 401) throw const MathUnauthorized();
    if (response.statusCode != 200) {
      final message = decoded['message'] ?? decoded['error'];
      throw MathServerError(
        response.statusCode,
        message is String ? message : (response.reasonPhrase ?? ''),
      );
    }
    return decoded;
  }

  void close() => _client.close();
}
