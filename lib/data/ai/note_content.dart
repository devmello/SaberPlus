import 'package:saber/components/canvas/image/math_editor_image.dart';
import 'package:saber/data/editor/editor_core_info.dart';

/// The text on one page that the writing tools can work with.
class const PageContent({
  required final int pageIndex,
  final String typed = '',

  /// Recognized from the handwriting, so it may contain mistakes.
  final String handwriting = '',

  /// LaTeX of the page's equations.
  final List<String> equations = const [],

  /// Text found in the page's images (image key `ocr`).
  final List<String> imageText = const [],
}) {
  bool get isEmpty =>
      typed.isEmpty &&
      handwriting.isEmpty &&
      equations.isEmpty &&
      imageText.isEmpty;
}

/// The text of a note, or part of it, for the writing tools.
///
/// Besides the typed text and handwriting, this reads keys that other
/// features may save, without depending on them: an image's `ocr`
/// (text found in a photo or scan) and the note's `rec` (audio
/// recordings, each with a `tx` transcript). They're only read, never
/// written, and anything unexpected is ignored.
class const NoteContent({
  required final List<PageContent> pages,
  final List<String> transcripts = const [],
}) {
  /// The image key for text found in an image.
  static const ocrKey = 'ocr';

  /// The root key for audio recordings, and each recording's
  /// transcript key.
  static const recordingsKey = 'rec', transcriptKey = 'tx';

  bool get isEmpty =>
      pages.every((page) => page.isEmpty) && transcripts.isEmpty;

  /// Typed text and handwriting only, e.g. to translate.
  String get writtenText => [
    for (final page in pages) ...[
      if (page.typed.isNotEmpty) page.typed,
      if (page.handwriting.isNotEmpty) page.handwriting,
    ],
  ].join('\n\n');

  /// Everything, labelled, for the AI assistant.
  String toPrompt() {
    final buffer = StringBuffer();
    final nonEmpty = pages.where((page) => !page.isEmpty).toList();
    for (final page in nonEmpty) {
      if (nonEmpty.length > 1) buffer.writeln('# Page ${page.pageIndex + 1}');
      if (page.typed.isNotEmpty) {
        buffer
          ..writeln('[Typed text]')
          ..writeln(page.typed);
      }
      if (page.handwriting.isNotEmpty) {
        buffer
          ..writeln('[Handwriting, recognized automatically]')
          ..writeln(page.handwriting);
      }
      if (page.equations.isNotEmpty) {
        buffer.writeln('[Equations, LaTeX]');
        page.equations.forEach(buffer.writeln);
      }
      if (page.imageText.isNotEmpty) {
        buffer.writeln('[Text in images]');
        page.imageText.forEach(buffer.writeln);
      }
      buffer.writeln();
    }
    if (transcripts.isNotEmpty) {
      buffer.writeln('[Audio recording transcripts]');
      transcripts.forEach(buffer.writeln);
    }
    return buffer.toString().trim();
  }

  /// Reads the pages [pageIndices] (all if null) of [coreInfo].
  /// [handwriting] is the recognized handwriting of each page.
  factory read(
    EditorCoreInfo coreInfo, {
    Iterable<int>? pageIndices,
    Map<int, String> handwriting = const {},
    bool includeTranscripts = true,
  }) {
    // The saved form has everything, including keys this app version
    // doesn't know about.
    final (json, _) = coreInfo.toJson();
    return NoteContent.fromJson(
      json,
      typed: [
        for (final page in coreInfo.pages)
          page.quill.controller.document.toPlainText(),
      ],
      pageIndices: pageIndices,
      handwriting: handwriting,
      includeTranscripts: includeTranscripts,
    );
  }

  /// Reads a note's saved [json]. [typed] is each page's plain text.
  factory fromJson(
    Map<String, dynamic> json, {
    required List<String> typed,
    Iterable<int>? pageIndices,
    Map<int, String> handwriting = const {},
    bool includeTranscripts = true,
  }) {
    final pagesJson = json['z'] is List ? json['z'] as List : const [];
    final indices =
        pageIndices ?? List.generate(typed.length, (index) => index);
    return NoteContent(
      pages: [
        for (final index in indices)
          if (index >= 0 && index < typed.length)
            _readPage(
              index,
              typed: typed[index],
              handwriting: handwriting[index] ?? '',
              json: index < pagesJson.length ? pagesJson[index] : null,
            ),
      ],
      transcripts: includeTranscripts ? transcriptsOf(json) : const [],
    );
  }

  static PageContent _readPage(
    int pageIndex, {
    required String typed,
    required String handwriting,
    required Object? json,
  }) {
    final images = <Object?>[
      if (json case {'i': final List<dynamic> images}) ...images,
      if (json case {'b': final Object background}) background,
    ];
    return PageContent(
      pageIndex: pageIndex,
      typed: typed.trim(),
      handwriting: handwriting.trim(),
      equations: [
        for (final image in images) ?_string(image, MathEditorImage.latexKey),
      ],
      imageText: [for (final image in images) ?_string(image, ocrKey)],
    );
  }

  /// The transcripts of the note's audio recordings, if any.
  static List<String> transcriptsOf(Map<String, dynamic> json) => [
    if (json[recordingsKey] case final List<dynamic> recordings)
      for (final recording in recordings) ?_string(recording, transcriptKey),
  ];

  /// The trimmed, non-empty string at [key] of a map, or null.
  static String? _string(Object? map, String key) {
    if (map is! Map) return null;
    final value = map[key];
    if (value is! String) return null;
    final trimmed = value.trim();
    return trimmed.isEmpty ? null : trimmed;
  }
}
