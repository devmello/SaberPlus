import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:logging/logging.dart';
import 'package:path_provider/path_provider.dart';
import 'package:saber/data/file_manager/file_manager.dart';
import 'package:saber/data/peer_sync/peer_client.dart';
import 'package:saber/data/peer_sync/peer_server.dart';
import 'package:saber/data/peer_sync/peer_store.dart';
import 'package:saber/data/peer_sync/peer_sync_engine.dart';
import 'package:saber/data/prefs.dart';
import 'package:saber/pages/editor/editor.dart';
import 'package:stow_plain/stow_plain.dart';
import 'package:stow_secure/stow_secure.dart';

final peerSyncStows = PeerSyncStows();

/// Settings for SaberPlus Sync.
///
/// Like `MathStows`, these live outside [Stows] to keep this feature
/// separate from upstream Saber.
class PeerSyncStows {
  static bool get _volatile => stows.customDataDir.volatile;

  /// Whether this device syncs with a SaberPlus Sync server, or with a
  /// computer that serves its notes.
  final enabled = PlainStow('peerSyncEnabled', false, volatile: _volatile);

  /// The server's address, see [HttpPeerStore.parseAddress].
  final address = PlainStow('peerSyncAddress', '', volatile: _volatile);

  /// The server's pairing code.
  final code = SecureStow('peerSyncCode', '', volatile: _volatile);

  /// On a computer, whether your other devices may sync with it.
  final serve = PlainStow('peerSyncServe', false, volatile: _volatile);

  /// On a computer, the code your other devices need to sync with it.
  final serveCode = SecureStow('peerSyncServeCode', '', volatile: _volatile);
}

/// The notes on this device, written and deleted through [FileManager],
/// so the app sees the changes and Nextcloud sync (if on) uploads them.
class NotesStore extends FolderStore {
  new({Set<String>? touched})
    : touched = touched ?? {},
      super(FileManager.documentsDirectory);

  /// What was written or deleted, as [FileManager.fileWriteStream]
  /// reports it (without a note's extension), to tell these changes
  /// from yours.
  final Set<String> touched;

  static String eventPath(String path) {
    for (final extension in [Editor.extension, Editor.extensionOldJson]) {
      if (path.endsWith(extension)) {
        return path.substring(0, path.length - extension.length);
      }
    }
    return path;
  }

  @override
  Future<void> write(String path, Uint8List bytes, DateTime modified) {
    fileAt(path); // checks the path
    touched.add(eventPath(path));
    return FileManager.writeFile(
      path,
      bytes,
      awaitWrite: true,
      lastModified: modified,
    );
  }

  @override
  Future<void> delete(String path) {
    fileAt(path);
    touched.add(eventPath(path));
    return FileManager.deleteFile(path, alsoDeleteAssets: false);
  }
}

sealed class PeerSyncStatus {
  const new();
}

class PeerSyncOff extends PeerSyncStatus {
  const new();
}

/// A computer serving its notes at [address]:[port].
class PeerServing extends PeerSyncStatus {
  const new(this.address, this.port);
  final InternetAddress address;
  final int port;
}

/// A computer that can't serve: it has no Tailscale address.
class PeerNoTailscale extends PeerSyncStatus {
  const new();
}

/// A computer that can't serve, for example because the port is taken.
class PeerServerFailed extends PeerSyncStatus {
  const new(this.error);
  final Object error;
}

class PeerSyncing extends PeerSyncStatus {
  const new();
}

class PeerSynced extends PeerSyncStatus {
  const new(this.at, this.result);
  final DateTime at;
  final PeerSyncResult result;
}

/// The last sync failed with [error]: a [PeerSyncFailure],
/// [TooManyDeletions], or something unexpected.
class PeerSyncFailed extends PeerSyncStatus {
  const new(this.error);
  final Object error;
}

/// Syncs notes with a SaberPlus Sync server, such as on an Umbrel, or
/// with SaberPlus on a computer, without Nextcloud.
///
/// This device does the syncing, with [PeerSyncEngine]: when SaberPlus
/// opens, when you come back to it, a few seconds after you change a
/// note, and every minute while it's open. A computer (macOS, Windows
/// or Linux) can also serve its notes to your other devices, with a
/// [PeerServer] on its Tailscale address while SaberPlus is open.
class PeerSync {
  new _();

  static final instance = PeerSync._();
  static final log = Logger('PeerSync');

  /// Whether this device can serve its notes: whether it's a computer.
  static bool get canServe =>
      Platform.isMacOS || Platform.isWindows || Platform.isLinux;

  /// How syncing with the server is going.
  final status = ValueNotifier<PeerSyncStatus>(const PeerSyncOff());

  /// How serving this computer's notes is going.
  final serverStatus = ValueNotifier<PeerSyncStatus>(const PeerSyncOff());

  var _started = false;

  Future<void> start() async {
    if (_started) return;
    _started = true;
    final prefs = peerSyncStows;
    await Future.wait([
      prefs.enabled.waitUntilRead(),
      prefs.address.waitUntilRead(),
      prefs.code.waitUntilRead(),
      prefs.serve.waitUntilRead(),
      prefs.serveCode.waitUntilRead(),
    ]);
    for (final pref in [prefs.enabled, prefs.address, prefs.code]) {
      pref.addListener(_settingsChanged);
    }
    _lifecycle = AppLifecycleListener(
      onResume: () => _syncSoon(.zero),
      onPause: () => _periodic?.cancel(),
    );
    _updateClient();
    if (prefs.enabled.value) unawaited(syncNow());
    if (canServe) {
      prefs.serve.addListener(_updateServer);
      prefs.serveCode.addListener(_updateServer);
      await _updateServer();
    }
  }

  // Serving this computer's notes

  PeerServer? _server;
  Timer? _retry;
  var _serverUpdate = Future<void>.value();

  /// How often a computer without Tailscale looks for it again.
  static const retryEvery = Duration(seconds: 30);

  /// Starts, stops or updates the server for the settings, one update
  /// at a time.
  Future<void> _updateServer() =>
      _serverUpdate = _serverUpdate.then((_) => _updateServerNow());

  Future<void> _updateServerNow() async {
    final prefs = peerSyncStows;
    _retry?.cancel();
    if (!prefs.serve.value) {
      await _server?.close();
      _server = null;
      serverStatus.value = const PeerSyncOff();
      return;
    }
    if (prefs.serveCode.value.isEmpty) {
      // Its listener calls this again.
      prefs.serveCode.value = PeerCode.generate();
      return;
    }

    final address = await findTailscaleAddress();
    if (_server case final server?) {
      if (server.address == address) {
        server.code = prefs.serveCode.value;
        return;
      }
      await server.close();
      _server = null;
    }
    if (address == null) {
      serverStatus.value = const PeerNoTailscale();
      _retry = Timer(retryEvery, _updateServer);
      return;
    }
    try {
      _server = await PeerServer.start(
        store: NotesStore(),
        code: prefs.serveCode.value,
        address: address,
      );
      serverStatus.value = PeerServing(address, _server!.port);
    } on SocketException catch (e) {
      log.warning('Failed to serve notes on $address', e);
      serverStatus.value = PeerServerFailed(e);
      _retry = Timer(retryEvery, _updateServer);
    }
  }

  /// This computer's Tailscale IPv4 address, if it's on a tailnet.
  static Future<InternetAddress?> findTailscaleAddress() async {
    final interfaces = await NetworkInterface.list();
    return pickTailscaleAddress([
      for (final interface in interfaces) ...interface.addresses,
    ]);
  }

  @visibleForTesting
  static InternetAddress? pickTailscaleAddress(
    Iterable<InternetAddress> addresses,
  ) {
    for (final address in addresses) {
      if (address.type == InternetAddressType.IPv4 &&
          !address.isLoopback &&
          isTailnetOrLoopback(address)) {
        return address;
      }
    }
    return null;
  }

  // Syncing with the server

  AppLifecycleListener? _lifecycle;
  StreamSubscription<FileOperation>? _writes;
  Timer? _periodic;
  Timer? _soon;
  var _syncing = false;
  var _again = false;
  var _touched = <String>{};

  /// How long after a change a sync starts: long enough to finish a
  /// stroke or type an address.
  static const afterChange = Duration(seconds: 5);
  static const every = Duration(minutes: 1);

  void _settingsChanged() {
    _updateClient();
    if (peerSyncStows.enabled.value) _syncSoon(afterChange);
  }

  void _updateClient() {
    if (!peerSyncStows.enabled.value) {
      _writes?.cancel();
      _writes = null;
      _periodic?.cancel();
      _soon?.cancel();
      status.value = const PeerSyncOff();
      return;
    }
    _writes ??= FileManager.fileWriteStream.stream.listen((operation) {
      // Written by the last sync, including the file system's echoes.
      if (_touched.contains(operation.filePath)) return;
      if (_syncing) {
        _again = true;
      } else {
        _syncSoon(afterChange);
      }
    });
    _restartPeriodic();
  }

  void _restartPeriodic() {
    _periodic?.cancel();
    _periodic = Timer.periodic(every, (_) => syncNow());
  }

  void _syncSoon(Duration delay) {
    if (!peerSyncStows.enabled.value) return;
    _soon?.cancel();
    _soon = Timer(delay, syncNow);
    _restartPeriodic();
  }

  /// Syncs with the server now, or once the sync that's running ends.
  ///
  /// A sync that would delete most notes on either side stops with
  /// [TooManyDeletions] unless [allowManyDeletions].
  Future<void> syncNow({bool allowManyDeletions = false}) async {
    if (_syncing) {
      _again = true;
      return;
    }
    final prefs = peerSyncStows;
    if (!prefs.enabled.value) return;
    final uri = HttpPeerStore.parseAddress(prefs.address.value);
    if (uri == null || prefs.code.value.trim().isEmpty) {
      status.value = const PeerSyncFailed(PeerNotSetUp());
      return;
    }

    _syncing = true;
    status.value = const PeerSyncing();
    final remote = HttpPeerStore(uri, prefs.code.value.trim());
    final index = await PeerSyncIndex.load(
      peer: uri.authority,
      folder: FileManager.documentsDirectory,
    );
    _touched = {};
    final total = PeerSyncResult();
    try {
      // Again if you changed something while it was syncing.
      do {
        _again = false;
        final result = await PeerSyncEngine.sync(
          local: NotesStore(touched: _touched),
          remote: remote,
          index: index.files,
          allowManyDeletions: allowManyDeletions,
        );
        log.info('Synced with ${uri.authority}: $result');
        total.add(result);
      } while (_again);
      status.value = PeerSynced(DateTime.now(), total);
    } catch (e, st) {
      if (e is! PeerSyncFailure && e is! TooManyDeletions) {
        log.warning('Failed to sync with ${uri.authority}', e, st);
      }
      status.value = PeerSyncFailed(e);
    } finally {
      remote.close();
      await index.save();
      _syncing = false;
    }
  }

  @visibleForTesting
  Future<void> stop() async {
    final prefs = peerSyncStows;
    for (final pref in [prefs.enabled, prefs.address, prefs.code]) {
      pref.removeListener(_settingsChanged);
    }
    prefs.serve.removeListener(_updateServer);
    prefs.serveCode.removeListener(_updateServer);
    _lifecycle?.dispose();
    await _writes?.cancel();
    _periodic?.cancel();
    _soon?.cancel();
    _retry?.cancel();
    await _server?.close();
    _server = null;
    _started = false;
  }
}

/// What this device and the server [peer] both had after their last
/// sync, see [PeerSyncEngine.sync]. Kept outside the notes folder so it
/// isn't synced, and only for one server and one notes [folder]: with
/// another, nothing is known and nothing is deleted.
class PeerSyncIndex {
  new _(this._file, this.peer, this.folder, this.files);

  final File _file;
  final String peer;
  final String folder;
  final Map<String, int> files;

  @visibleForTesting
  static Directory? directory;

  static Future<PeerSyncIndex> load({
    required String peer,
    required String folder,
  }) async {
    final dir = directory ?? await getApplicationSupportDirectory();
    final file = File('${dir.path}/peer_sync_index.json');
    var files = <String, int>{};
    try {
      final json = jsonDecode(await file.readAsString()) as Map;
      if (json['peer'] == peer && json['folder'] == folder) {
        files = (json['files'] as Map).cast<String, int>();
      }
    } on PathNotFoundException {
      // First sync
    } on FormatException {
      // Unreadable: start again, which deletes nothing
    }
    return PeerSyncIndex._(file, peer, folder, files);
  }

  Future<void> save() async {
    await _file.parent.create(recursive: true);
    final tmp = File('${_file.path}.tmp');
    await tmp.writeAsString(
      jsonEncode({'peer': peer, 'folder': folder, 'files': files}),
      flush: true,
    );
    await tmp.rename(_file.path);
  }
}
