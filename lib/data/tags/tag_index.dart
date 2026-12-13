import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:logging/logging.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:saber/data/file_manager/file_manager.dart';
import 'package:saber/data/tags/note_tags.dart';
import 'package:saber/pages/editor/editor.dart';

/// Knows the tags of notes without opening them, for the home pages.
///
/// Tags are read in the background ([NoteTags.readFromFile] only reads
/// the file's root keys) and kept in a small cache on this device
/// (`<app support dir>/tags/index.json`, never synced), keyed by the
/// note's path, modified time and size. A note is only read again
/// when it changes.
class TagIndex extends ChangeNotifier {
  @visibleForTesting
  new({this._cacheFile, this.useCacheFile = true});

  static final instance = TagIndex();

  static final log = Logger('TagIndex');

  /// Whether to load and save the cache file.
  /// If false, tags are only kept in memory.
  final bool useCacheFile;
  File? _cacheFile;

  /// Note path (without extension) -> what we know about the note
  final _entries = <String, _Entry>{};

  /// Notes to (re)check, and whether to read them even if unchanged
  final _pending = <String, bool>{};
  Future<void>? _worker;
  Future<void>? _loading;
  StreamSubscription<FileOperation>? _fileWriteSubscription;
  Timer? _saveTimer;
  var _scannedAll = false;

  /// The tags of the note at [path], or an empty list if it has none
  /// or they haven't been read yet (see [request]).
  List<String> tagsOf(String path) => _entries[path]?.tags ?? const [];

  /// All tags of the notes we know about, sorted.
  /// Call [scanAllNotes] first to know about every note.
  List<String> get allTags => tagsAmong(_entries.keys);

  /// The tags used by any of [paths], sorted.
  List<String> tagsAmong(Iterable<String> paths) {
    final tags = <String>[];
    for (final path in paths) {
      for (final tag in tagsOf(path)) {
        if (!NoteTags.containsTag(tags, tag)) tags.add(tag);
      }
    }
    return tags..sort(NoteTags.compare);
  }

  /// The notes in [paths] tagged with [tag] (ignoring case).
  List<String> filter(List<String> paths, String? tag) {
    if (tag == null) return paths;
    return [
      for (final path in paths)
        if (NoteTags.containsTag(tagsOf(path), tag)) path,
    ];
  }

  /// Makes sure the tags of [path] are known, reading the note
  /// in the background if it's new or changed.
  void request(String path) => requestAll([path]);

  /// Like [request], for many notes at once.
  void requestAll(Iterable<String> paths, {bool force = false}) {
    _listenToFileWrites();
    for (final path in paths) {
      if (!path.startsWith('/')) continue;
      if (FileManager.assetFileRegex.hasMatch(path)) continue;
      _pending[path] = force || (_pending[path] ?? false);
    }
    if (_pending.isNotEmpty) _worker ??= _work();
  }

  /// Completes when all requested notes have been checked.
  @visibleForTesting
  Future<void> get idle async {
    while (_worker != null) {
      await _worker;
    }
  }

  /// Finds every note (once per app run) so that [allTags] is complete,
  /// e.g. to suggest existing tags.
  Future<void> scanAllNotes() async {
    if (_scannedAll) return idle;
    _scannedAll = true;
    final paths = await FileManager.getAllFiles();
    await _load();
    final existing = paths.toSet();
    final before = _entries.length;
    _entries.removeWhere((path, _) => !existing.contains(path));
    if (_entries.length != before) _changed();
    requestAll(paths);
    return idle;
  }

  /// Updates the tags of [path] right away, e.g. when they're
  /// changed in the editor, before the note is saved.
  void setTags(String path, List<String> tags) {
    _listenToFileWrites();
    // An unknown modified time, so the note is read again once saved
    _entries[path] = _Entry(modified: -1, size: -1, tags: tags);
    _changed();
  }

  void _listenToFileWrites() {
    _fileWriteSubscription ??= FileManager.fileWriteStream.stream.listen((
      event,
    ) {
      switch (event.type) {
        case .write:
          requestAll([event.filePath], force: true);
        case .delete:
          if (_entries.remove(event.filePath) != null) _changed();
      }
    });
  }

  Future<void> _work() async {
    try {
      await _load();
      while (_pending.isNotEmpty) {
        final batch = Map.of(_pending);
        _pending.clear();
        var changed = false, checked = 0;
        for (final MapEntry(key: path, value: force) in batch.entries) {
          if (await _check(path, force: force)) changed = true;
          if (++checked % 100 == 0) {
            // Let the UI breathe while checking many notes
            if (changed) _changed();
            changed = false;
            await Future<void>.delayed(Duration.zero);
          }
        }
        if (changed) _changed();
      }
    } catch (e, st) {
      log.warning('Failed to read tags: $e', e, st);
    } finally {
      _worker = null;
    }
  }

  /// Reads the tags of [path] if it changed.
  /// Returns whether its tags changed.
  Future<bool> _check(String path, {required bool force}) async {
    final file = FileManager.getFile('$path${Editor.extension}');
    final stat = file.statSync();
    if (stat.type == .notFound) {
      // Deleted, or an old .sbn note (which can't have tags)
      return _entries.remove(path)?.tags.isNotEmpty ?? false;
    }

    final modified = stat.modified.millisecondsSinceEpoch;
    final old = _entries[path];
    if (!force &&
        old != null &&
        old.modified == modified &&
        old.size == stat.size) {
      return false;
    }

    final tags = await NoteTags.readFromFile(file);
    _entries[path] = _Entry(modified: modified, size: stat.size, tags: tags);
    return old == null ? tags.isNotEmpty : !_sameTags(old.tags, tags);
  }

  static bool _sameTags(List<String> a, List<String> b) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }

  void _changed() {
    notifyListeners();
    _scheduleSave();
  }

  @override
  void dispose() {
    _fileWriteSubscription?.cancel();
    _saveTimer?.cancel();
    super.dispose();
  }

  Future<void> _load() => _loading ??= () async {
    if (!useCacheFile) return;
    try {
      _cacheFile ??= File(
        p.join(
          (await getApplicationSupportDirectory()).path,
          'tags',
          'index.json',
        ),
      );
    } catch (e) {
      log.info('No cache directory for tags, keeping them in memory: $e');
      return;
    }

    final String json;
    try {
      json = await _cacheFile!.readAsString();
    } on FileSystemException {
      return; // no cache yet
    }
    try {
      final notes = (jsonDecode(json) as Map)['notes'] as Map;
      for (final MapEntry(:key, :value) in notes.entries) {
        if (key is! String || value is! Map) continue;
        // Entries set or read since the app started are newer
        _entries.putIfAbsent(
          key,
          () => _Entry(
            modified: value['m'] as int,
            size: value['s'] as int,
            tags: NoteTags.fromJson(value['t']),
          ),
        );
      }
    } catch (e) {
      log.warning('Ignoring corrupt tag cache: $e');
    }
  }();

  void _scheduleSave() {
    if (!useCacheFile || _cacheFile == null) return;
    _saveTimer?.cancel();
    _saveTimer = Timer(const Duration(seconds: 2), _save);
  }

  /// Saves the cache file now instead of after a delay.
  @visibleForTesting
  Future<void> saveNow() {
    _saveTimer?.cancel();
    return _save();
  }

  Future<void> _save() async {
    final file = _cacheFile;
    if (file == null) return;
    final json = jsonEncode({
      'v': 1,
      'notes': {
        for (final MapEntry(:key, :value) in _entries.entries)
          if (value.modified >= 0)
            key: {
              'm': value.modified,
              's': value.size,
              if (value.tags.isNotEmpty) 't': value.tags,
            },
      },
    });
    try {
      await file.parent.create(recursive: true);
      final temp = File('${file.path}.tmp');
      await temp.writeAsString(json, flush: true);
      await temp.rename(file.path);
    } catch (e) {
      log.warning('Could not save the tag cache: $e');
    }
  }
}

class const _Entry({
  required final int modified,
  required final int size,
  required final List<String> tags,
});
