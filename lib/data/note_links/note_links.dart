import 'package:path/path.dart' as p;

/// Links from typed text to other notes.
///
/// A link is a normal Quill link (in the page's `q` delta) whose URL is
/// `saber://note/<path>`, where `<path>` is the note's path as Saber uses
/// it (e.g. `/Folder/My note`, without extension), URL-encoded as one
/// component: `saber://note/%2FFolder%2FMy%20note`.
abstract final class NoteLinks {
  static const prefix = 'saber://note/';

  /// The link to the note at [path].
  static String linkTo(String path) => '$prefix${Uri.encodeComponent(path)}';

  /// Whether [url] is a link to a note.
  static bool isNoteLink(String url) =>
      url.trim().toLowerCase().startsWith(prefix);

  /// The note path that [url] links to,
  /// or null if it's not a (valid) link to a note.
  static String? pathOf(String url) {
    url = url.trim();
    if (!isNoteLink(url)) return null;
    final String path;
    try {
      path = Uri.decodeComponent(url.substring(prefix.length));
    } catch (_) {
      return null; // invalid percent-encoding
    }
    if (path.isEmpty || path == '/') return null;
    // Also accept links whose path doesn't start with a slash
    return path.startsWith('/') ? path : '/$path';
  }

  /// The name of the note at [path], e.g. `My note` for `/Folder/My note`.
  static String nameOf(String path) => p.posix.basename(path);
}
