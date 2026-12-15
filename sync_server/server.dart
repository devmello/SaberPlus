import 'dart:io';
import 'dart:typed_data';

import 'package:logging/logging.dart';
import 'package:saber/data/peer_sync/peer_server.dart';
import 'package:saber/data/peer_sync/peer_store.dart';

import 'pairing_page.dart';

/// SaberPlus Sync: keeps your notes on a home server, such as an Umbrel,
/// for SaberPlus on your devices to sync with. See docs/peer_sync.md.
///
/// Settings, from the environment:
/// - `SABERPLUS_SYNC_DATA`: the folder for the notes and pairing code,
///   `/data` by default.
/// - `SABERPLUS_SYNC_PORT`: the port, 47615 by default.
///
/// It answers any connection with the pairing code, over plain HTTP,
/// so reach it over Tailscale (which encrypts) or a network you trust,
/// and keep its page (which shows the code) behind a login.
Future<void> main() async {
  Logger.root.onRecord.listen((record) {
    stdout.writeln(
      '${record.time.toUtc().toIso8601String()} ${record.level.name} '
      '${record.message}${record.error == null ? '' : ': ${record.error}'}',
    );
  });
  final log = Logger('SaberPlusSync');

  final env = Platform.environment;
  final data = env['SABERPLUS_SYNC_DATA'] ?? '/data';
  final port =
      int.tryParse(env['SABERPLUS_SYNC_PORT'] ?? '') ?? PeerServer.defaultPort;
  final notes = Directory('$data/notes')..createSync(recursive: true);

  final page = await PairingPage.open(
    codeFile: File('$data/pairing_code'),
    store: _LoggedStore(notes.path, log),
  );
  final server = await PeerServer.start(
    store: page.store,
    code: page.code,
    address: InternetAddress.anyIPv4,
    port: port,
    allowFrom: (_) => true,
    otherRequests: page.handle,
  );
  page.onNewCode = (code) {
    server.code = code;
    log.info('Made a new pairing code');
  };
  log.info('Serving the notes in ${notes.path} on port ${server.port}');
}

/// A [FolderStore] that logs what devices change.
class _LoggedStore extends FolderStore {
  new(super.root, this.log);

  final Logger log;

  @override
  Future<void> write(String path, Uint8List bytes, DateTime modified) async {
    await super.write(path, bytes, modified);
    log.info('Saved $path');
  }

  @override
  Future<void> delete(String path) async {
    await super.delete(path);
    log.info('Deleted $path');
  }
}
