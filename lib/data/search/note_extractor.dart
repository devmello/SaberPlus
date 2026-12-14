import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:math';
import 'dart:ui' show Size;

import 'package:bson/bson.dart';
import 'package:saber/components/canvas/_stroke.dart';
import 'package:saber/components/canvas/image/graph_editor_image.dart';
import 'package:saber/components/canvas/image/math_editor_image.dart';
import 'package:saber/data/editor/page.dart';
import 'package:saber/data/handwriting/handwriting_recognizer.dart';
import 'package:saber/data/handwriting/ink_conversion.dart';
import 'package:saber/data/math/math_lines.dart';
import 'package:saber/data/search/search_index.dart';
import 'package:saber/data/tools/stroke_properties.dart';
import 'package:sbn/has_size.dart';

/// A line of handwriting that still has to be recognized.
class const PendingInkLine({
  required final int page,

  /// See [SearchField.hash].
  required final String hash,

  /// The ink, or null if [hash] was one of the known hashes.
  required final InkLine? ink,
});

/// What [NoteExtractor] found in a note.
class const NoteContent({
  required final List<SearchField> fields,
  required final List<PendingInkLine> inkLines,
  required final int pageCount,
});

/// Reads the searchable parts of a note file, without loading the note
/// into the editor.
///
/// Keys added by other features are read if present, and never written:
/// root `tags` (list of strings), root `rec` (list of maps with a `tx`
/// transcript) and image `ocr` (text recognized in a photo).
abstract final class NoteExtractor {
  /// Strokes on one line that are further apart than this many line
  /// heights are recognized separately, e.g. two columns of notes.
  static const maxGapInLine = 3.0;

  /// Reads the note at [filePath] (an absolute `.sbn2` or `.sbn` path)
  /// in a background isolate.
  ///
  /// With [withInk], the handwriting is split into lines, ready for a
  /// recognizer that reads [rightToLeft] or not. Lines whose hash is in
  /// [knownHashes] come without their ink.
  static Future<NoteContent> readInBackground(
    String filePath, {
    required bool withInk,
    required bool rightToLeft,
    Set<String> knownHashes = const {},
  }) => Isolate.run(() {
    StrokeOptionsExtension.setDefaults();
    return readFile(
      filePath,
      withInk: withInk,
      rightToLeft: rightToLeft,
      knownHashes: knownHashes,
    );
  }, debugName: 'NoteExtractor');

  /// Like [readInBackground], but on the current isolate.
  static NoteContent readFile(
    String filePath, {
    required bool withInk,
    required bool rightToLeft,
    Set<String> knownHashes = const {},
  }) {
    final bytes = File(filePath).readAsBytesSync();
    final Object? json = filePath.endsWith('.sbn')
        ? jsonDecode(utf8.decode(bytes))
        : BsonCodec.deserialize(BsonBinary.from(bytes));
    return fromJson(
      json,
      withInk: withInk,
      rightToLeft: rightToLeft,
      knownHashes: knownHashes,
    );
  }

  /// Extracts the searchable parts of a decoded note.
  static NoteContent fromJson(
    Object? json, {
    required bool withInk,
    required bool rightToLeft,
    Set<String> knownHashes = const {},
  }) {
    // The oldest format is just a list of strokes.
    if (json is List) json = <String, Object?>{'s': json};
    if (json is! Map) throw const FormatException('Not a note');

    final fileVersion = _int(json['v']) ?? 0;
    final fields = <SearchField>[];
    final strokesByPage = <int, List<Stroke>>{};

    for (final tag in _list(json['tags'])) {
      if (tag is String && tag.trim().isNotEmpty) {
        fields.add(SearchField(.tag, tag.trim()));
      }
    }
    for (final recording in _list(json['rec'])) {
      if (recording is Map) _addText(fields, .recording, recording['tx'], -1);
    }

    final pages = _list(json['z']);
    for (final (index, page) in pages.indexed) {
      if (page is! Map) continue; // very old notes: [width, height]
      _addText(fields, .text, _quillText(page['q']), index);
      _addMathLines(fields, page[MathNoteLines.key], index);
      for (final image in _list(page['i'])) {
        _addImage(fields, image, index);
      }
      _addImage(fields, page['b'], index);
      if (withInk) {
        final size = Size(
          _double(page['w']) ?? EditorPage.defaultWidth,
          _double(page['h']) ?? EditorPage.defaultHeight,
        );
        for (final stroke in _list(page['s'])) {
          final parsed = _parseStroke(stroke, index, size, fileVersion);
          if (parsed != null)
            strokesByPage.putIfAbsent(index, () => []).add(parsed);
        }
      }
    }

    // Notes before version 8 kept strokes and images outside the pages.
    for (final image in _list(json['i'])) {
      if (image is Map) _addImage(fields, image, _int(image['i']) ?? 0);
    }
    if (withInk) {
      for (final stroke in _list(json['s'])) {
        if (stroke is! Map) continue;
        final index = _int(stroke['i']) ?? 0;
        final parsed = _parseStroke(
          stroke,
          index,
          EditorPage.defaultSize,
          fileVersion,
        );
        if (parsed != null)
          strokesByPage.putIfAbsent(index, () => []).add(parsed);
      }
    }

    final inkLines = <PendingInkLine>[];
    for (final page in strokesByPage.keys.toList()..sort()) {
      final converted = InkConversion.convert(
        strokesByPage[page]!,
        rightToLeft: rightToLeft,
      );
      for (final line in converted.lines) {
        for (final ink in splitLine(line.ink)) {
          final hash = hashOf(ink);
          inkLines.add(
            PendingInkLine(
              page: page,
              hash: hash,
              ink: knownHashes.contains(hash) ? null : ink,
            ),
          );
        }
      }
    }

    return NoteContent(
      fields: fields,
      inkLines: inkLines,
      pageCount: max(pages.length, 1),
    );
  }

  /// The plain text of a Quill document, saved as a list of operations.
  static String _quillText(Object? delta) {
    final buffer = StringBuffer();
    for (final operation in _list(delta)) {
      if (operation is! Map) continue;
      final insert = operation['insert'];
      if (insert is String) buffer.write(insert);
    }
    return buffer.toString();
  }

  static void _addImage(List<SearchField> fields, Object? image, int page) {
    if (image is! Map) return;
    _addText(fields, .math, image[MathEditorImage.latexKey], page);
    final graph = image[GraphEditorImage.graphKey];
    if (graph is Map) {
      final functions = _list(graph['f']).whereType<String>();
      _addText(fields, .graph, functions.join(';  '), page);
    }
    _addText(fields, .photoText, image['ocr'], page);
  }

  /// The calculations and definitions that Answers read (see
  /// [MathNoteLines]), with the answers it wrote.
  static void _addMathLines(List<SearchField> fields, Object? json, int page) {
    if (json is! Map) return;
    for (final line in _list(json['l'])) {
      if (line is! Map) continue;
      final latex = line['t'];
      if (latex is! String) continue;
      final answer = line['r'];
      _addText(
        fields,
        .math,
        answer is String ? '$latex $answer' : latex,
        page,
      );
    }
  }

  static void _addText(
    List<SearchField> fields,
    SearchFieldKind kind,
    Object? text,
    int page,
  ) {
    if (text is! String) return;
    final trimmed = text.trim();
    if (trimmed.isEmpty) return;
    fields.add(SearchField(kind, trimmed, page: page));
  }

  static Stroke? _parseStroke(
    Object? json,
    int pageIndex,
    Size pageSize,
    int fileVersion,
  ) {
    if (json is! Map<String, dynamic>) return null;
    // Circles and rectangles aren't writing.
    if (json['shape'] != null) return null;
    try {
      return Stroke.fromJson(
        json,
        fileVersion: fileVersion,
        pageIndex: pageIndex,
        page: HasSize(pageSize),
      );
    } catch (_) {
      return null;
    }
  }

  /// Splits [line] where its strokes are more than [maxGapInLine] line
  /// heights apart, keeping the writing order.
  static List<InkLine> splitLine(InkLine line) {
    final strokes = line.strokes;
    if (strokes.length < 2) return [line];

    final lefts = <double>[], rights = <double>[];
    for (final stroke in strokes) {
      var left = double.infinity, right = double.negativeInfinity;
      for (final point in stroke.points) {
        left = min(left, point.x);
        right = max(right, point.x);
      }
      lefts.add(left);
      rights.add(right);
    }

    final maxGap = maxGapInLine * line.writingArea.height;
    final order = List.generate(strokes.length, (i) => i)
      ..sort((a, b) => lefts[a].compareTo(lefts[b]));
    final segmentOf = List.filled(strokes.length, 0);
    var segment = 0;
    var right = rights[order.first];
    for (final i in order.skip(1)) {
      if (lefts[i] > right + maxGap) segment++;
      segmentOf[i] = segment;
      right = max(right, rights[i]);
    }
    if (segment == 0) return [line];

    // Segments in the order they were written in.
    final segments = <int, List<InkStroke>>{};
    for (final (i, stroke) in strokes.indexed) {
      segments.putIfAbsent(segmentOf[i], () => []).add(stroke);
    }
    return [
      for (final segmentStrokes in segments.values)
        _shiftToLeft(segmentStrokes, line.writingArea.height),
    ];
  }

  static InkLine _shiftToLeft(List<InkStroke> strokes, double height) {
    var left = double.infinity, right = double.negativeInfinity;
    for (final stroke in strokes) {
      for (final point in stroke.points) {
        left = min(left, point.x);
        right = max(right, point.x);
      }
    }
    return InkLine(
      strokes: [
        for (final stroke in strokes)
          InkStroke([
            for (final point in stroke.points)
              InkPoint(point.x - left, point.y, point.t),
          ]),
      ],
      writingArea: Size(max(right - left, 1), height),
    );
  }

  /// A hash of the shape of [line]'s ink. It doesn't change if the line
  /// is moved, so moved handwriting isn't recognized again.
  static String hashOf(InkLine line) {
    // 64-bit FNV-1a over 32-bit values.
    var hash = -3750763034362895579;
    void add(int value) {
      hash = (hash ^ (value & 0xFFFFFFFF)) * 1099511628211;
    }

    add(line.strokes.length);
    for (final stroke in line.strokes) {
      add(stroke.points.length);
      for (final point in stroke.points) {
        add((point.x * 2).round());
        add((point.y * 2).round());
      }
    }
    return (hash & 0x3FFFFFFFFFFFFFFF).toRadixString(36);
  }

  static List<Object?> _list(Object? json) =>
      json is List ? json : const <Object?>[];

  static int? _int(Object? json) => switch (json) {
    final int value => value,
    final num value => value.toInt(),
    _ => null,
  };

  static double? _double(Object? json) => json is num ? json.toDouble() : null;
}
