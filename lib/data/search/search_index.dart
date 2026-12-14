import 'dart:convert';
import 'dart:io';

import 'package:saber/data/search/search_text.dart';

/// Where a piece of searchable text comes from.
enum SearchFieldKind(
  /// The code used in the index file.
  final String code,

  /// How much a match counts when ranking results.
  final int weight,
) {
  /// The note's file name.
  title('n', 10),

  /// A tag (root key `tags`).
  tag('k', 8),

  /// Typed text.
  text('t', 4),

  /// Text recognized in handwriting, on this device.
  handwriting('h', 3),

  /// The LaTeX of an equation (`MathEditorImage`).
  math('m', 3),

  /// The functions of a graph (`GraphEditorImage`).
  graph('g', 3),

  /// Text recognized in a photo or scan (image key `ocr`).
  photoText('o', 3),

  /// The transcript of a recording (root key `rec`).
  recording('r', 3);

  static SearchFieldKind? fromCode(Object? code) {
    for (final kind in values) {
      if (kind.code == code) return kind;
    }
    return null;
  }
}

/// A piece of searchable text in a note.
class SearchField {
  new(this.kind, this.text, {this.page = -1, this.hash})
    : normalized = SearchText.normalize(text);

  final SearchFieldKind kind;

  /// The page the text is on, or -1 if it isn't on a page.
  final int page;

  final String text;

  /// For [SearchFieldKind.handwriting]: identifies the ink of the line,
  /// so it isn't recognized again if it doesn't change.
  final String? hash;

  /// [text], see [SearchText.normalize].
  final String normalized;

  List<Object> toJson() => [kind.code, page, text, ?hash];

  static SearchField? fromJson(Object? json) {
    if (json is! List || json.length < 3) return null;
    final kind = SearchFieldKind.fromCode(json[0]);
    final page = json[1], text = json[2];
    if (kind == null || page is! int || text is! String) return null;
    final hash = json.length > 3 ? json[3] : null;
    return SearchField(
      kind,
      text,
      page: page,
      hash: hash is String ? hash : null,
    );
  }
}

/// Everything that can be searched in one note.
class SearchEntry {
  new({
    required this.path,
    required this.modified,
    required this.size,
    required this.fields,
    this.pageCount = 1,
    this.handwritingLanguage,
    this.handwritingComplete = false,
  }) : title = SearchField(.title, path.substring(path.lastIndexOf('/') + 1));

  /// The note's path without the extension, e.g. `/folder/note`.
  final String path;

  /// When the note file was last modified, in milliseconds since epoch.
  final int modified;

  /// The size of the note file in bytes.
  final int size;

  final int pageCount;

  /// Everything except the [title].
  final List<SearchField> fields;

  /// The language of the handwriting fields, or null if the
  /// handwriting wasn't recognized.
  final String? handwritingLanguage;

  /// Whether all the handwriting was recognized.
  final bool handwritingComplete;

  final SearchField title;

  String get name => title.text;

  /// The folder of the note, e.g. `/folder`, or an empty string.
  String get folder => path.substring(0, path.lastIndexOf('/'));

  /// The recognized text of each line of handwriting, by ink hash.
  Map<String, String> get handwritingCache => {
    for (final field in fields)
      if (field.kind == .handwriting && field.hash != null)
        field.hash!: field.text,
  };

  /// This entry for the same note at [newPath].
  SearchEntry movedTo(String newPath) => SearchEntry(
    path: newPath,
    modified: modified,
    size: size,
    fields: fields,
    pageCount: pageCount,
    handwritingLanguage: handwritingLanguage,
    handwritingComplete: handwritingComplete,
  );

  Map<String, Object> toJson() => {
    'p': path,
    'm': modified,
    'z': size,
    'pc': pageCount,
    'l': ?handwritingLanguage,
    if (handwritingComplete) 'c': true,
    'f': [for (final field in fields) field.toJson()],
  };

  static SearchEntry? fromJson(Object? json) {
    if (json is! Map) return null;
    final path = json['p'], modified = json['m'], size = json['z'];
    final fields = json['f'];
    if (path is! String || !path.startsWith('/')) return null;
    if (modified is! int || size is! int || fields is! List) return null;
    final language = json['l'];
    final pageCount = json['pc'];
    return SearchEntry(
      path: path,
      modified: modified,
      size: size,
      pageCount: pageCount is int ? pageCount : 1,
      fields: [for (final field in fields) ?SearchField.fromJson(field)],
      handwritingLanguage: language is String ? language : null,
      handwritingComplete: json['c'] == true,
    );
  }
}

/// Reads and writes the search index file.
///
/// The index only lives on this device, in the app support directory:
/// it isn't synced and never changes the notes. If it can't be read,
/// it's rebuilt from the notes.
abstract final class SearchIndexFile {
  /// Increase this when the index format or what's indexed changes,
  /// so old indexes are rebuilt.
  static const version = 2;

  /// Reads the index at [path], or returns an empty list if there's none.
  ///
  /// Returns null if the index is from another [version] or unreadable,
  /// after deleting it.
  /// Runs in a background isolate.
  static List<SearchEntry>? read(String path) {
    final file = File(path);
    if (!file.existsSync()) return const [];
    try {
      final json = jsonDecode(file.readAsStringSync());
      if (json is! Map || json['v'] != version) {
        throw const FormatException('Unknown index version');
      }
      return [
        for (final entry in json['n'] as List) ?SearchEntry.fromJson(entry),
      ];
    } catch (_) {
      file.deleteSync();
      return null;
    }
  }

  /// Writes [entries] to [path], replacing the old index in one step
  /// so that a crash can't leave half an index behind.
  /// Runs in a background isolate.
  static void write(String path, List<SearchEntry> entries) {
    final file = File(path);
    file.parent.createSync(recursive: true);
    final temp = File('$path.tmp');
    temp.writeAsStringSync(
      jsonEncode({
        'v': version,
        'n': [for (final entry in entries) entry.toJson()],
      }),
      flush: true,
    );
    temp.renameSync(path);
  }
}
