import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:logging/logging.dart';
import 'package:saber/data/peer_sync/peer_store.dart';

/// The pairing code: 12 characters of Crockford's base32 (60 random
/// bits), shown in groups of 4. Typing is forgiving, see [normalize].
abstract final class PeerCode {
  static const _alphabet = '0123456789ABCDEFGHJKMNPQRSTVWXYZ';

  static String generate([Random? random]) {
    random ??= Random.secure();
    final chars = [
      for (var i = 0; i < 12; i++) _alphabet[random.nextInt(_alphabet.length)],
    ].join();
    return '${chars.substring(0, 4)}-${chars.substring(4, 8)}-'
        '${chars.substring(8)}';
  }

  /// [code] in capitals, without spaces and dashes, and with the
  /// letters that look like digits (O, I, L) read as those digits.
  static String normalize(String code) => code
      .toUpperCase()
      .replaceAll(RegExp(r'[\s-]'), '')
      .replaceAll('O', '0')
      .replaceAll(RegExp('[IL]'), '1');

  /// Whether [a] and [b] are the same code, in a time that doesn't
  /// depend on where they differ.
  static bool matches(String a, String b) {
    final x = utf8.encode(normalize(a));
    final y = utf8.encode(normalize(b));
    var differences = x.length ^ y.length;
    for (var i = 0; i < min(x.length, y.length); i++) {
      differences |= x[i] ^ y[i];
    }
    return differences == 0 && x.isNotEmpty;
  }
}

/// Whether [address] is this device or on a tailnet: Tailscale gives
/// devices addresses in 100.64.0.0/10 and fd7a:115c:a1e0::/48.
bool isTailnetOrLoopback(InternetAddress address) {
  if (address.isLoopback) return true;
  final bytes = address.rawAddress;
  return switch (address.type) {
    InternetAddressType.IPv4 => bytes[0] == 100 && (bytes[1] & 0xC0) == 64,
    InternetAddressType.IPv6 =>
      bytes[0] == 0xfd &&
          bytes[1] == 0x7a &&
          bytes[2] == 0x11 &&
          bytes[3] == 0x5c &&
          bytes[4] == 0xa1 &&
          bytes[5] == 0xe0,
    _ => false,
  };
}

/// Serves a [PeerStore] to the peer that has [code], for
/// `HttpPeerStore`. Only connections from this device or a tailnet
/// are answered: Tailscale encrypts them, so plain HTTP is enough.
///
/// - `GET  /saberplus/v1/files`: every file, as JSON `[{p, m, s}]`.
/// - `GET  /saberplus/v1/file?path=`: a file's bytes.
/// - `PUT  /saberplus/v1/file?path=&modified=` (ms): writes a file.
/// - `DELETE /saberplus/v1/file?path=`: deletes a file.
///
/// Every request has the header `Authorization: Bearer <code>`.
class PeerServer {
  new _(this._server, this.store, this.code);

  static final log = Logger('PeerServer');

  static const defaultPort = 47615;
  static const filesPath = '/saberplus/v1/files';
  static const filePath = '/saberplus/v1/file';

  final HttpServer _server;
  final PeerStore store;

  /// The pairing code a peer must send.
  String code;

  InternetAddress get address => _server.address;
  int get port => _server.port;

  static Future<PeerServer> start({
    required PeerStore store,
    required String code,
    required InternetAddress address,
    int port = defaultPort,
  }) async {
    final server = await HttpServer.bind(address, port);
    final peerServer = PeerServer._(server, store, code);
    server.listen(peerServer._handle);
    return peerServer;
  }

  Future<void> close() => _server.close(force: true);

  Future<void> _handle(HttpRequest request) async {
    final response = request.response;
    try {
      final remote = request.connectionInfo?.remoteAddress;
      if (remote == null || !isTailnetOrLoopback(remote)) {
        return await _end(response, HttpStatus.forbidden);
      }
      final auth = request.headers.value(HttpHeaders.authorizationHeader);
      if (auth == null ||
          !auth.startsWith('Bearer ') ||
          !PeerCode.matches(auth.substring(7), code)) {
        return await _end(response, HttpStatus.unauthorized);
      }

      if (request.uri.path == filesPath && request.method == 'GET') {
        final files = await store.list();
        response.headers.contentType = ContentType.json;
        response.write(jsonEncode([for (final f in files.values) f.toJson()]));
        return await _end(response);
      }
      if (request.uri.path != filePath) {
        return await _end(response, HttpStatus.notFound);
      }
      final path = request.uri.queryParameters['path'];
      if (path == null || !isSafePeerPath(path)) {
        return await _end(response, HttpStatus.badRequest);
      }
      switch (request.method) {
        case 'GET':
          final Uint8List bytes;
          try {
            bytes = await store.read(path);
          } on PathNotFoundException {
            return await _end(response, HttpStatus.notFound);
          }
          response.headers.contentType = ContentType.binary;
          response.add(bytes);
          return await _end(response);
        case 'PUT':
          final modified = int.tryParse(
            request.uri.queryParameters['modified'] ?? '',
          );
          if (modified == null)
            return await _end(response, HttpStatus.badRequest);
          final builder = BytesBuilder(copy: false);
          await request.forEach(builder.add);
          await store.write(
            path,
            builder.takeBytes(),
            DateTime.fromMillisecondsSinceEpoch(modified),
          );
          return await _end(response, HttpStatus.noContent);
        case 'DELETE':
          await store.delete(path);
          return await _end(response, HttpStatus.noContent);
        default:
          return await _end(response, HttpStatus.methodNotAllowed);
      }
    } catch (e, st) {
      log.warning('Failed to answer ${request.method} ${request.uri}', e, st);
      try {
        return await _end(response, HttpStatus.internalServerError);
      } catch (_) {
        // The response was already started or the peer went away.
      }
    }
  }

  /// Ends [response], with [status] if the body hasn't been started.
  static Future<void> _end(HttpResponse response, [int? status]) async {
    if (status != null) response.statusCode = status;
    await response.close();
  }
}
