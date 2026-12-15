import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:saber/data/peer_sync/peer_server.dart';
import 'package:saber/data/peer_sync/peer_store.dart';

/// Why a peer couldn't be synced with.
sealed class PeerSyncFailure implements Exception {
  const new();
}

/// Nothing answered at the address: wrong address, the server is off
/// (or SaberPlus isn't open on the computer), or Tailscale is off.
class PeerUnreachable extends PeerSyncFailure {
  const new(this.cause);
  final Object cause;
  @override
  String toString() => 'PeerUnreachable($cause)';
}

/// The server's address or code isn't filled in.
class PeerNotSetUp extends PeerSyncFailure {
  const new();
}

/// The server has a different pairing code.
class PeerWrongCode extends PeerSyncFailure {
  const new();
}

/// The server answered something unexpected.
class PeerBadResponse extends PeerSyncFailure {
  const new(this.status);
  final int status;
  @override
  String toString() => 'PeerBadResponse($status)';
}

/// The files on a server, or a computer, running a [PeerServer].
class HttpPeerStore implements PeerStore {
  new(this.baseUri, this.code, {this.timeout = const Duration(seconds: 20)});

  /// `http://host:port`, see [parseAddress].
  final Uri baseUri;
  final String code;
  final Duration timeout;

  final _client = HttpClient();

  /// The server at [address]: a name or IP address, with an optional
  /// port (`umbrel`, `100.101.102.103:47615`, `[fd7a:115c:a1e0::1]`),
  /// or an `https://` address. Null if it isn't one.
  static Uri? parseAddress(String address) {
    address = address.trim();
    var scheme = 'http';
    for (final prefix in const ['http', 'https']) {
      if (address.toLowerCase().startsWith('$prefix://')) {
        scheme = prefix;
        address = address.substring(prefix.length + 3);
      }
    }
    if (address.endsWith('/')) {
      address = address.substring(0, address.length - 1);
    }
    if (address.isEmpty || address.contains('/') || address.contains('@')) {
      return null;
    }
    final uri = Uri.tryParse('$scheme://$address');
    if (uri == null ||
        uri.host.isEmpty ||
        uri.path.isNotEmpty ||
        uri.hasQuery ||
        uri.hasFragment) {
      return null;
    }
    // Uri drops a scheme's own port (80, 443), so look for one here.
    if (RegExp(r':\d+$').hasMatch(address) || scheme == 'https') return uri;
    return uri.replace(port: PeerServer.defaultPort);
  }

  void close() => _client.close(force: true);

  @override
  Future<Map<String, PeerFile>> list() async {
    final bytes = await _send('GET', PeerServer.filesPath);
    final List<dynamic> json;
    try {
      json = jsonDecode(utf8.decode(bytes)) as List<dynamic>;
    } on FormatException {
      throw const PeerBadResponse(HttpStatus.ok);
    }
    return {
      for (final file in json.cast<Map<String, dynamic>>().map(
        PeerFile.fromJson,
      ))
        file.path: file,
    };
  }

  @override
  Future<Uint8List> read(String path) =>
      _send('GET', PeerServer.filePath, {'path': path});

  @override
  Future<void> write(String path, Uint8List bytes, DateTime modified) => _send(
    'PUT',
    PeerServer.filePath,
    {'path': path, 'modified': '${modified.millisecondsSinceEpoch}'},
    bytes,
  );

  @override
  Future<void> delete(String path) =>
      _send('DELETE', PeerServer.filePath, {'path': path});

  Future<Uint8List> _send(
    String method,
    String path, [
    Map<String, String>? query,
    Uint8List? body,
  ]) async {
    final uri = baseUri.replace(path: path, queryParameters: query);
    final HttpClientResponse response;
    final BytesBuilder bytes;
    try {
      final request = await _client.openUrl(method, uri).timeout(timeout);
      request.headers.set(HttpHeaders.authorizationHeader, 'Bearer $code');
      if (body != null) {
        request.contentLength = body.length;
        request.add(body);
      }
      response = await request.close().timeout(timeout);
      bytes = await response
          .fold(BytesBuilder(copy: false), (b, chunk) => b..add(chunk))
          .timeout(timeout);
    } on SocketException catch (e) {
      throw PeerUnreachable(e);
    } on TimeoutException catch (e) {
      throw PeerUnreachable(e);
    } on HttpException catch (e) {
      throw PeerUnreachable(e);
    }
    switch (response.statusCode) {
      case HttpStatus.ok || HttpStatus.noContent:
        return bytes.takeBytes();
      case HttpStatus.unauthorized:
        throw const PeerWrongCode();
      case final status:
        throw PeerBadResponse(status);
    }
  }
}
