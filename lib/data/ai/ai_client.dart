import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;

/// Sends text to a language model: the AI assistant chosen in the settings.
///
/// Nothing is sent until [complete] or [checkConnection] is called, and
/// the writing tools only call them when the user uses a tool.
abstract interface class AiClient {
  /// The service's name for messages, e.g. "Claude".
  String get serviceName;

  /// The most characters of note text to send in one request.
  /// Longer text is cut, with a notice.
  int get maxInputChars;

  /// Sends [prompt] with the [system] instructions, and returns the reply.
  ///
  /// If [jsonSchema] is given, the reply is JSON. Services that can't
  /// enforce a schema rely on the instructions in [system].
  ///
  /// Throws an [AiException] if anything goes wrong.
  Future<String> complete({
    required String system,
    required String prompt,
    Map<String, dynamic>? jsonSchema,
  });

  /// Checks the API key, address and model without sending any note text.
  ///
  /// Throws an [AiException] if anything is wrong.
  Future<void> checkConnection();

  void close();
}

/// Why a request to the AI assistant failed.
sealed class AiException implements Exception {
  const new();
}

/// The API key, server address or model is missing.
class const AiNotConfigured() extends AiException;

/// The service rejected the API key.
class const AiUnauthorized() extends AiException;

/// The service didn't find the model (or the address is wrong).
class const AiNotFound() extends AiException;

/// Too many requests, or a spending limit was reached.
class const AiRateLimited() extends AiException;

/// The service couldn't be reached, e.g. no internet.
class const AiUnreachable(final Object cause) extends AiException {
  @override
  String toString() => 'AiUnreachable($cause)';
}

class const AiTimeout() extends AiException;

/// The request was too large for the service.
class const AiTooLong() extends AiException;

/// The model declined to answer.
class const AiRefused() extends AiException;

/// The service is overloaded or down.
class const AiUnavailable(final int status) extends AiException {
  @override
  String toString() => 'AiUnavailable($status)';
}

/// Any other error the service reported.
class const AiServerError(final int status, final String message)
    extends AiException {
  @override
  String toString() => 'AiServerError($status, $message)';
}

/// The reply wasn't in the expected format.
class const AiBadResponse(final String message) extends AiException {
  @override
  String toString() => 'AiBadResponse($message)';
}

/// Sends a request and decodes the JSON object it returns,
/// turning every failure into an [AiException].
Future<Map<String, dynamic>> sendAiRequest(
  Future<http.Response> Function() request, {
  required Duration timeout,
}) async {
  final http.Response response;
  try {
    response = await request().timeout(timeout);
  } on TimeoutException {
    throw const AiTimeout();
  } catch (e) {
    // SocketException, http.ClientException, HandshakeException etc.
    throw AiUnreachable(e);
  }

  Object? decoded;
  try {
    decoded = jsonDecode(utf8.decode(response.bodyBytes));
  } on FormatException {
    decoded = null;
  }
  final json = decoded is Map<String, dynamic> ? decoded : null;

  final status = response.statusCode;
  if (status >= 200 && status < 300) {
    if (json == null) throw const AiBadResponse('Response is not JSON');
    return json;
  }
  throw switch (status) {
    401 => const AiUnauthorized(),
    404 => const AiNotFound(),
    413 => const AiTooLong(),
    429 => const AiRateLimited(),
    500 || 502 || 503 || 504 || 529 => AiUnavailable(status),
    _ => AiServerError(
      status,
      _errorMessage(json) ?? response.reasonPhrase ?? '',
    ),
  };
}

/// The message in an error response from Anthropic
/// (`{"error": {"message": ...}}`), OpenAI (the same) or Ollama
/// (`{"error": "..."}`).
String? _errorMessage(Map<String, dynamic>? json) {
  if (json == null) return null;
  return switch (json['error']) {
    {'message': final String message} => message,
    final String message => message,
    _ => switch (json['message']) {
      final String message => message,
      _ => null,
    },
  };
}
