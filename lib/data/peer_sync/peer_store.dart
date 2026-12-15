import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

/// A file in a [PeerStore]: its path from the notes folder, starting
/// with `/` and separated by `/` on every platform.
class PeerFile {
  const new(this.path, this.modified, this.size);

  factory fromJson(Map<String, dynamic> json) => PeerFile(
    json['p'] as String,
    DateTime.fromMillisecondsSinceEpoch(json['m'] as int),
    json['s'] as int,
  );

  final String path;
  final DateTime modified;
  final int size;

  Map<String, dynamic> toJson() => {
    'p': path,
    'm': modified.millisecondsSinceEpoch,
    's': size,
  };

  @override
  String toString() => 'PeerFile($path, $modified, $size)';
}

/// The notes on one side of a peer sync.
abstract interface class PeerStore {
  /// Every file, by path.
  Future<Map<String, PeerFile>> list();

  Future<Uint8List> read(String path);

  /// Writes [bytes] to [path], with [modified] as its last modified time.
  Future<void> write(String path, Uint8List bytes, DateTime modified);

  Future<void> delete(String path);
}

/// Whether [path] is a file in the notes folder that a peer may read or
/// write: `/` and then names, none of them `.` or `..`.
bool isSafePeerPath(String path) {
  if (!path.startsWith('/') || path.length > 4096) return false;
  if (path.contains('\\') || path.contains('\u0000')) return false;
  final names = path.substring(1).split('/');
  return names.every((name) => name.isNotEmpty && name != '.' && name != '..');
}

/// The files in a folder on this device.
class FolderStore implements PeerStore {
  new(this.root);

  /// The folder, without a trailing separator.
  final String root;

  /// The start of a file being written, which [list] leaves out.
  static const _writing = '.saberplus-writing-';

  File fileAt(String path) {
    if (!isSafePeerPath(path)) {
      throw ArgumentError.value(path, 'path', 'Not a path in the notes folder');
    }
    return File(root + path);
  }

  @override
  Future<Map<String, PeerFile>> list() async {
    final directory = Directory(root);
    if (!directory.existsSync()) return {};
    final files = <String, PeerFile>{};
    await for (final entity in directory.list(recursive: true)) {
      if (entity is! File) continue;
      if (entity.uri.pathSegments.last.startsWith(_writing)) continue;
      final path = entity.path
          .substring(root.length)
          .replaceAll(Platform.pathSeparator, '/');
      final stat = entity.statSync();
      files[path] = PeerFile(path, stat.modified, stat.size);
    }
    return files;
  }

  @override
  Future<Uint8List> read(String path) => fileAt(path).readAsBytes();

  /// Writes to a file beside [path] and then renames it, so a peer
  /// reading [path] at the same time gets the old file or the new one,
  /// not half of it.
  @override
  Future<void> write(String path, Uint8List bytes, DateTime modified) async {
    final file = fileAt(path);
    await file.parent.create(recursive: true);
    final id = Random().nextInt(1 << 32).toRadixString(36);
    final temp = File('${file.parent.path}/$_writing$id');
    try {
      await temp.writeAsBytes(bytes, flush: true);
      await temp.setLastModified(modified);
      await temp.rename(file.path);
    } catch (_) {
      if (temp.existsSync()) await temp.delete();
      rethrow;
    }
  }

  @override
  Future<void> delete(String path) async {
    final file = fileAt(path);
    if (file.existsSync()) await file.delete();
  }
}
