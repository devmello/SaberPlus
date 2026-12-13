import 'dart:async';
import 'dart:io';
import 'dart:isolate';
import 'dart:math';

import 'package:collection/collection.dart';
import 'package:flutter/widgets.dart';
import 'package:logging/logging.dart';
import 'package:path_provider/path_provider.dart';
import 'package:saber/data/file_manager/file_manager.dart';
import 'package:saber/data/handwriting/handwriting_backend.dart';
import 'package:saber/data/handwriting/handwriting_languages.dart';
import 'package:saber/data/handwriting/handwriting_recognizer.dart';
import 'package:saber/data/prefs.dart';
import 'package:saber/data/search/note_extractor.dart';
import 'package:saber/data/search/note_search.dart';
import 'package:saber/data/search/search_index.dart';
import 'package:saber/pages/editor/editor.dart';

/// Whether handwriting can be searched.
enum HandwritingSearchState {
  /// Not known yet.
  checking,

  /// This device has no handwriting recognizer.
  unsupported,

  /// The language model isn't downloaded, so new handwriting isn't
  /// recognized. It's never downloaded automatically.
  modelMissing,

  /// Handwriting is recognized on this device.
  ready,
}

/// The size and date of a note file.
class const NoteFileInfo({
  required final String extension,
  required final int modified,
  required final int size,
});

/// Keeps a search index of all notes up to date, on this device only.
///
/// The index is stored in the app support directory: it isn't synced
/// and notes aren't changed. Notes are read in a background isolate,
/// one at a time, while the app is in the foreground. Handwriting is
/// recognized on the device, line by line, and lines that didn't change
/// aren't recognized again.
class SearchIndexer {
  new({
    @visibleForTesting this.indexDirectory,
    @visibleForTesting this.writeDelay = const Duration(seconds: 3),
    @visibleForTesting this.saveDelay = const Duration(seconds: 10),
    @visibleForTesting
    this.pauseBetweenNotes = const Duration(milliseconds: 100),
  });

  static final instance = SearchIndexer();

  static final log = Logger('SearchIndexer');

  /// Where the index is stored, or null for the app support directory.
  final String? indexDirectory;

  /// How long to wait after a note is written before indexing it,
  /// so a note being edited isn't indexed after every stroke.
  final Duration writeDelay;

  /// The longest unsaved changes are kept in memory only.
  final Duration saveDelay;

  /// A break between notes, to leave the device some breathing room.
  final Duration pauseBetweenNotes;

  /// How long to wait after the app starts before indexing.
  static const startDelay = Duration(seconds: 5);

  final _entries = <String, SearchEntry>{};

  /// Increases whenever search results may have changed.
  final revision = ValueNotifier(0);

  /// How many notes are waiting to be indexed.
  final pending = ValueNotifier(0);

  final handwriting = ValueNotifier(HandwritingSearchState.checking);

  /// The notes that match [query], best first.
  List<SearchResult> search(String query) =>
      NoteSearch.run(_entries.values, query);

  @visibleForTesting
  Iterable<SearchEntry> get entries => _entries.values;

  @visibleForTesting
  set entries(Iterable<SearchEntry> entries) {
    _entries
      ..clear()
      ..addEntries(entries.map((entry) => MapEntry(entry.path, entry)));
    revision.value++;
  }

  Future<void>? _loading;
  Future<void>? _refreshing;
  var _refreshAgain = false;
  Future<void> _working = Future.value();
  var _isWorking = false;
  Future<void> _saving = Future.value();
  Timer? _saveTimer, _writeTimer;
  StreamSubscription<FileOperation>? _fileSubscription;
  AppLifecycleListener? _lifecycleListener;
  Completer<void>? _resumed;
  var _disposed = false;

  final _queue = <String>{};
  final _written = <String>{};

  /// Starts indexing a few seconds after the app started.
  void startAfterLaunch() {
    unawaited(Future.delayed(startDelay, refresh));
  }

  /// Loads the index and starts listening for changed notes.
  Future<void> load() =>
      _loading ??= _load().onError((Object error, StackTrace stackTrace) {
        _loading = null; // try again next time
        Error.throwWithStackTrace(error, stackTrace);
      });

  /// Checks whether handwriting can be recognized,
  /// and indexes notes that changed.
  Future<void> refresh() {
    final refreshing = _refreshing;
    if (refreshing != null) {
      // Changes may have happened after the notes were listed.
      _refreshAgain = true;
      return refreshing;
    }
    return _refreshing = _refreshUntilDone().whenComplete(
      () => _refreshing = null,
    );
  }

  Future<void> _refreshUntilDone() async {
    do {
      _refreshAgain = false;
      try {
        await _refresh();
      } catch (e, st) {
        // No details in logs: they may contain note names.
        log.severe(
          'Failed to update the search index: ${e.runtimeType}',
          null,
          st,
        );
        return;
      }
    } while (_refreshAgain && !_disposed);
  }

  Future<void> _load() async {
    final entries = await _readIndex(await _indexFile());
    if (entries == null) log.warning('Rebuilding the unreadable search index');
    for (final entry in entries ?? const <SearchEntry>[]) {
      _entries[entry.path] = entry;
    }
    if (_disposed) return;
    _fileSubscription = FileManager.fileWriteStream.stream.listen(
      _onFileOperation,
    );
    stows.handwritingLanguage.addListener(_onLanguageChanged);
    _lifecycleListener = AppLifecycleListener(onStateChange: _onAppState);
    revision.value++;
  }

  Future<void> _refresh() async {
    await load();
    await _whileInBackground();
    await _checkHandwriting();
    if (_disposed) return;
    // Entries added or moved while listing are up to date.
    final known = _entries.keys.toSet();
    final files = await _listNotesInBackground(FileManager.documentsDirectory);
    // Keep the index while the notes folder is missing, e.g. on an SD card.
    if (files == null || _disposed) return;
    files.removeWhere((path, _) => Editor.isReservedPath(path));
    _update(files, checked: {...files.keys, ...known});
  }

  Future<void> _checkHandwriting() async {
    final recognizer = HandwritingBackend.current;
    if (!recognizer.isAvailable) {
      handwriting.value = .unsupported;
      return;
    }
    if (!stows.handwritingLanguage.loaded) {
      await stows.handwritingLanguage.waitUntilRead();
    }
    try {
      final downloaded = await recognizer
          .isModelDownloaded(HandwritingBackend.languageTag)
          .timeout(const Duration(seconds: 20));
      handwriting.value = downloaded ? .ready : .modelMissing;
    } on TimeoutException {
      log.warning('Checking the handwriting model timed out');
      handwriting.value = .modelMissing;
    } on HandwritingException catch (e) {
      log.warning('Failed to check the handwriting model', e);
      handwriting.value = e.kind == .unsupported || e.kind == .invalidLanguage
          ? .unsupported
          : .modelMissing;
    }
  }

  void _onLanguageChanged() => unawaited(refresh());

  void _onAppState(AppLifecycleState state) {
    if (state == .resumed) {
      _resumed?.complete();
      _resumed = null;
    } else if (state == .paused && _saveTimer != null) {
      // The app may be closed without coming back.
      unawaited(save());
    }
  }

  /// Waits while the app is in the background.
  Future<void> _whileInBackground() async {
    while (!_disposed) {
      final state = WidgetsBinding.instance.lifecycleState;
      if (state == null || state == .resumed || state == .inactive) return;
      await (_resumed ??= Completer()).future;
    }
  }

  void _onFileOperation(FileOperation operation) {
    var path = operation.filePath;
    if (FileManager.assetFileRegex.hasMatch(path)) return;
    if (!path.startsWith('/')) path = '/$path';
    if (Editor.isReservedPath(path)) return;
    _written.add(path);
    _writeTimer?.cancel();
    _writeTimer = Timer(writeDelay, _onWritesSettled);
  }

  void _onWritesSettled() {
    if (_disposed) return;
    final paths = _written.toList();
    _written.clear();
    final root = FileManager.documentsDirectory;
    final files = <String, NoteFileInfo>{};
    for (final path in paths) {
      final info = _statNote(root, path);
      if (info != null) {
        files[path] = info;
      } else if (FileManager.isDirectory(path) ||
          _entries.keys.any((entry) => entry.startsWith('$path/'))) {
        // A folder was added, moved or deleted outside of Saber.
        unawaited(refresh());
      }
    }
    _update(files, checked: paths);
  }

  /// Updates the index for the notes at [checked] paths, which are now
  /// [files] (paths that aren't in [files] don't exist anymore).
  void _update(
    Map<String, NoteFileInfo> files, {
    required Iterable<String> checked,
  }) {
    final removed = [
      for (final path in checked)
        if (!files.containsKey(path) && _entries.containsKey(path)) path,
    ];
    var changed = false;
    final toIndex = <String>[];
    for (final MapEntry(key: path, value: info) in files.entries) {
      final entry = _entries[path];
      if (entry == null) {
        // A moved or renamed note keeps its size and modified date.
        final from = removed.firstWhereOrNull((candidate) {
          final old = _entries[candidate]!;
          return old.modified == info.modified && old.size == info.size;
        });
        if (from != null) {
          removed.remove(from);
          _entries[path] = _entries.remove(from)!.movedTo(path);
          changed = true;
        }
      }
      if (_needsIndexing(_entries[path], info)) toIndex.add(path);
    }
    for (final path in removed) {
      _entries.remove(path);
      _queue.remove(path);
      changed = true;
    }
    if (changed) _changed();
    _enqueue(toIndex);
  }

  bool _needsIndexing(SearchEntry? entry, NoteFileInfo info) {
    if (entry == null) return true;
    if (entry.modified != info.modified || entry.size != info.size) {
      return true;
    }
    if (handwriting.value != .ready) return false;
    return entry.handwritingLanguage != HandwritingBackend.languageTag ||
        !entry.handwritingComplete;
  }

  void _enqueue(Iterable<String> paths) {
    _queue.addAll(paths);
    if (_queue.isEmpty) return;
    pending.value = _queue.length + (_isWorking ? 1 : 0);
    if (_isWorking) return;
    _isWorking = true;
    _working = _work();
  }

  /// Indexes the queued notes one at a time.
  Future<void> _work() async {
    try {
      while (_queue.isNotEmpty && !_disposed) {
        await _whileInBackground();
        if (_disposed || _queue.isEmpty) break;
        final path = _queue.first;
        _queue.remove(path);
        pending.value = _queue.length + 1;
        try {
          await _index(path);
        } catch (e, st) {
          // No note names in logs: they may be sent to Sentry if allowed.
          log.warning('Failed to index a note: ${e.runtimeType}', null, st);
        }
        pending.value = _queue.length;
        if (pauseBetweenNotes > .zero && _queue.isNotEmpty) {
          await Future.delayed(pauseBetweenNotes);
        }
      }
    } finally {
      _isWorking = false;
      pending.value = _queue.length;
    }
  }

  Future<void> _index(String path) async {
    final root = FileManager.documentsDirectory;
    final info = _statNote(root, path);
    if (info == null) {
      if (_entries.remove(path) != null) _changed();
      return;
    }
    final old = _entries[path];
    if (!_needsIndexing(old, info)) return;

    final recognizer = HandwritingBackend.current;
    final language = recognizer.isAvailable
        ? HandwritingBackend.languageTag
        : null;
    final canRecognize = handwriting.value == .ready;
    // Without a model, ink is still read to keep text recognized before.
    final withInk =
        language != null &&
        (canRecognize || old?.handwritingLanguage == language);

    final cache = withInk && old?.handwritingLanguage == language
        ? old!.handwritingCache
        : const <String, String>{};

    NoteContent content;
    try {
      content = await NoteExtractor.readInBackground(
        '$root$path${info.extension}',
        withInk: withInk,
        rightToLeft:
            language != null && HandwritingLanguages.isRightToLeft(language),
        knownHashes: cache.keys.toSet(),
      );
    } catch (e) {
      // Only the title can be found until the note changes.
      log.warning('Failed to read a note for search: ${e.runtimeType}');
      content = const NoteContent(fields: [], inkLines: [], pageCount: 1);
    }
    if (_disposed) return;

    var handwritingFields = const <SearchField>[];
    var complete = false;
    if (withInk) {
      (handwritingFields, complete) = await _recognize(
        content.inkLines,
        cache: cache,
        language: language,
        canRecognize: canRecognize,
      );
    }
    if (_disposed) return;
    // The note may have been moved or deleted meanwhile.
    if (_statNote(root, path) == null) return;

    _entries[path] = SearchEntry(
      path: path,
      modified: info.modified,
      size: info.size,
      pageCount: content.pageCount,
      fields: [...content.fields, ...handwritingFields],
      handwritingLanguage: withInk ? language : null,
      handwritingComplete: complete,
    );
    _changed();
  }

  /// Recognizes the [lines] that aren't in the [cache].
  /// Returns the text of each line, and whether all lines were recognized.
  Future<(List<SearchField>, bool)> _recognize(
    List<PendingInkLine> lines, {
    required Map<String, String> cache,
    required String language,
    required bool canRecognize,
  }) async {
    final recognizer = HandwritingBackend.current;
    final fields = <SearchField>[];
    var complete = true;
    var preContext = '';
    var page = -1;
    for (final line in lines) {
      if (_disposed) return (fields, false);
      if (line.page != page) {
        page = line.page;
        preContext = '';
      }

      var text = cache[line.hash];
      final ink = line.ink;
      if (text == null) {
        if (!canRecognize || ink == null) {
          complete = false;
          continue;
        }
        await _whileInBackground();
        try {
          final candidates = await recognizer.recognizeLine(
            ink,
            languageTag: language,
            preContext: preContext,
          );
          text = candidates.firstOrNull?.text.trim() ?? '';
        } on HandwritingException catch (e) {
          if (e.kind == .recognitionFailed) {
            // This may be temporary: try again next time.
            complete = false;
            continue;
          } else {
            log.warning('Handwriting recognition stopped', e);
            handwriting.value = e.kind == .modelMissing
                ? .modelMissing
                : .unsupported;
            canRecognize = false;
            complete = false;
            continue;
          }
        }
      }

      fields.add(SearchField(.handwriting, text, page: page, hash: line.hash));
      if (text.isNotEmpty) {
        preContext = '$preContext $text'.trim();
        preContext = preContext.substring(max(0, preContext.length - 20));
      }
    }
    return (fields, complete);
  }

  void _changed() {
    revision.value++;
    _saveTimer ??= Timer(saveDelay, () {
      _saveTimer = null;
      unawaited(save());
    });
  }

  /// Writes the index to disk.
  Future<void> save() {
    _saveTimer?.cancel();
    _saveTimer = null;
    return _saving = _saving.then((_) async {
      try {
        await _writeIndex(await _indexFile(), _entries.values.toList());
      } catch (e, st) {
        log.warning(
          'Failed to save the search index: ${e.runtimeType}',
          null,
          st,
        );
      }
    });
  }

  /// Completes when nothing is being indexed or saved.
  @visibleForTesting
  Future<void> whenIdle() async {
    while (_refreshing != null || _isWorking) {
      await _refreshing;
      await _working;
    }
    await _saving;
  }

  /// Indexes the notes written since the last call right away,
  /// instead of after [writeDelay].
  @visibleForTesting
  void flushWrites() {
    _writeTimer?.cancel();
    _onWritesSettled();
  }

  /// Stops indexing. Only for tests: [instance] lives as long as the app.
  @visibleForTesting
  Future<void> dispose() async {
    _disposed = true;
    _saveTimer?.cancel();
    _writeTimer?.cancel();
    await _fileSubscription?.cancel();
    _lifecycleListener?.dispose();
    stows.handwritingLanguage.removeListener(_onLanguageChanged);
    _resumed?.complete();
    await whenIdle();
  }

  Future<String> _indexFile() async {
    final directory =
        indexDirectory ??
        '${(await getApplicationSupportDirectory()).path}/search';
    return '$directory/index.json';
  }

  // These run in background isolates. They're static so that the
  // closures sent to the isolates can't capture this indexer.

  static Future<List<SearchEntry>?> _readIndex(String file) => Isolate.run(
    () => SearchIndexFile.read(file),
    debugName: 'SearchIndexFile.read',
  );

  static Future<void> _writeIndex(String file, List<SearchEntry> entries) =>
      Isolate.run(
        () => SearchIndexFile.write(file, entries),
        debugName: 'SearchIndexFile.write',
      );

  static Future<Map<String, NoteFileInfo>?> _listNotesInBackground(
    String root,
  ) => Isolate.run(() => _listNotes(root), debugName: 'SearchIndexer.list');

  /// The note at [path] (without extension) under [root], or null.
  static NoteFileInfo? _statNote(String root, String path) {
    for (final extension in const [Editor.extension, Editor.extensionOldJson]) {
      final stat = File('$root$path$extension').statSync();
      if (stat.type == .file) {
        return NoteFileInfo(
          extension: extension,
          modified: stat.modified.millisecondsSinceEpoch,
          size: stat.size,
        );
      }
    }
    return null;
  }

  /// All notes under [root], by path without extension,
  /// or null if [root] doesn't exist. Runs in a background isolate.
  static Map<String, NoteFileInfo>? _listNotes(String root) {
    final directory = Directory(root);
    if (!directory.existsSync()) return null;
    var normalizedRoot = root.replaceAll('\\', '/');
    if (normalizedRoot.endsWith('/')) {
      normalizedRoot = normalizedRoot.substring(0, normalizedRoot.length - 1);
    }
    final notes = <String, NoteFileInfo>{};
    for (final entity in directory.listSync(
      recursive: true,
      followLinks: false,
    )) {
      if (entity is! File) continue;
      final filePath = entity.path.replaceAll('\\', '/');
      if (!filePath.startsWith(normalizedRoot)) continue;
      final relative = filePath.substring(normalizedRoot.length);
      final String extension;
      if (relative.endsWith(Editor.extension)) {
        extension = Editor.extension;
      } else if (relative.endsWith(Editor.extensionOldJson)) {
        extension = Editor.extensionOldJson;
      } else {
        continue;
      }
      final path = relative.substring(0, relative.length - extension.length);
      // The new format wins if a note exists in both formats.
      if (notes[path]?.extension == Editor.extension) continue;
      final stat = entity.statSync();
      notes[path] = NoteFileInfo(
        extension: extension,
        modified: stat.modified.millisecondsSinceEpoch,
        size: stat.size,
      );
    }
    return notes;
  }
}
