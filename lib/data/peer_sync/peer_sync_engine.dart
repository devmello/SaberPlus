import 'package:saber/data/peer_sync/peer_store.dart';

/// What a sync did, counted in files.
class PeerSyncResult {
  var sent = 0;
  var received = 0;
  var deletedHere = 0;
  var deletedThere = 0;

  void add(PeerSyncResult other) {
    sent += other.sent;
    received += other.received;
    deletedHere += other.deletedHere;
    deletedThere += other.deletedThere;
  }

  bool get changedAnything => sent + received + deletedHere + deletedThere > 0;

  @override
  String toString() =>
      'PeerSyncResult(sent: $sent, received: $received, '
      'deletedHere: $deletedHere, deletedThere: $deletedThere)';
}

/// A sync that would delete most of one side's notes, which is more
/// likely a lost folder or a reset index than what you did.
class TooManyDeletions implements Exception {
  const new({required this.here, required this.notes});

  /// Whether the notes would be deleted on this device, not the peer.
  final bool here;
  final int notes;

  @override
  String toString() =>
      'TooManyDeletions(${here ? 'here' : 'there'}: $notes notes)';
}

/// Syncs the files of two [PeerStore]s, both ways.
///
/// [index] is what both sides had after the last sync with this peer
/// (path to last modified time, in ms). It's how a deletion is told
/// from a new file: a file that's on one side only was deleted on the
/// other if both had it last time, and unchanged since; otherwise
/// it's new (or edited since, which beats the deletion) and copied
/// over. A file on both sides is copied from the newer one, as
/// Nextcloud sync does. With an empty index (the first sync), nothing
/// is deleted.
///
/// [index] is updated as each file is done, so an interrupted sync
/// keeps what it did.
abstract final class PeerSyncEngine {
  /// Last modified times closer than this are the same, as in
  /// `SaberSyncInterface.getBestFile`.
  static const sameTime = Duration(milliseconds: 500);

  static Future<PeerSyncResult> sync({
    required PeerStore local,
    required PeerStore remote,
    required Map<String, int> index,
    bool allowManyDeletions = false,
  }) async {
    // One after the other, so a failure keeps its type.
    final here = await local.list();
    final there = await remote.list();
    final result = PeerSyncResult();

    final send = <PeerFile>[];
    final receive = <PeerFile>[];
    final deleteHere = <String>[];
    final deleteThere = <String>[];
    for (final path in {...here.keys, ...there.keys, ...index.keys}) {
      final mine = here[path];
      final theirs = there[path];
      final last = index[path];
      if (mine != null && theirs != null) {
        if (_same(mine.modified, theirs.modified)) {
          index[path] = mine.modified.millisecondsSinceEpoch;
        } else if (mine.modified.isAfter(theirs.modified)) {
          send.add(mine);
        } else {
          receive.add(theirs);
        }
      } else if (mine != null) {
        if (last != null && _same(mine.modified, _time(last))) {
          deleteHere.add(path);
        } else {
          send.add(mine);
        }
      } else if (theirs != null) {
        if (last != null && _same(theirs.modified, _time(last))) {
          deleteThere.add(path);
        } else {
          receive.add(theirs);
        }
      } else {
        index.remove(path);
      }
    }

    if (!allowManyDeletions) {
      _checkDeletions(deleteHere, here.keys, here: true);
      _checkDeletions(deleteThere, there.keys, here: false);
    }

    for (final file in send) {
      final bytes = await local.read(file.path);
      await remote.write(file.path, bytes, file.modified);
      index[file.path] = file.modified.millisecondsSinceEpoch;
      result.sent++;
    }
    for (final file in receive) {
      final bytes = await remote.read(file.path);
      await local.write(file.path, bytes, file.modified);
      index[file.path] = file.modified.millisecondsSinceEpoch;
      result.received++;
    }
    for (final path in deleteThere) {
      await remote.delete(path);
      index.remove(path);
      result.deletedThere++;
    }
    for (final path in deleteHere) {
      await local.delete(path);
      index.remove(path);
      result.deletedHere++;
    }
    return result;
  }

  static bool _same(DateTime a, DateTime b) => a.difference(b).abs() < sameTime;

  static DateTime _time(int ms) => DateTime.fromMillisecondsSinceEpoch(ms);

  static bool _isNote(String path) =>
      path.endsWith('.sbn2') || path.endsWith('.sbn');

  /// Throws [TooManyDeletions] if [deletions] would remove more than
  /// half of the notes in [existing], and at least 5.
  static void _checkDeletions(
    List<String> deletions,
    Iterable<String> existing, {
    required bool here,
  }) {
    final notes = deletions.where(_isNote).length;
    final total = existing.where(_isNote).length;
    if (notes >= 5 && notes * 2 > total) {
      throw TooManyDeletions(here: here, notes: notes);
    }
  }
}
