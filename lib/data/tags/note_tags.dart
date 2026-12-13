import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:bson/bson.dart';
import 'package:logging/logging.dart';

/// Tags on a note, saved in the note file as the root key [key]
/// (a list of strings, left out when there are no tags).
///
/// Older versions of Saber ignore the key when they open a note,
/// and drop it if they save the note again.
abstract final class NoteTags {
  static final log = Logger('NoteTags');

  /// The root key of the note file. Other features (e.g. search)
  /// read this key, so keep it and its shape (`List<String>`).
  static const key = 'tags';

  /// Longer tags are cut to this many characters.
  static const maxLength = 40;

  /// Cleans up a tag typed by the user: trims it, removes leading `#`s
  /// and collapses whitespace. Returns null if nothing is left.
  static String? normalize(String tag) {
    var normalized = tag.trim().replaceAll(RegExp(r'\s+'), ' ');
    normalized = normalized.replaceFirst(RegExp(r'^#+\s*'), '');
    if (normalized.length > maxLength) {
      normalized = normalized.substring(0, maxLength).trimRight();
    }
    return normalized.isEmpty ? null : normalized;
  }

  /// Whether [tags] contains [tag], ignoring case.
  static bool containsTag(Iterable<String> tags, String tag) {
    final lower = tag.toLowerCase();
    return tags.any((t) => t.toLowerCase() == lower);
  }

  /// Returns [tags] with [tag] added at the end, unless it's empty
  /// or already there (ignoring case).
  static List<String> add(List<String> tags, String tag) {
    final normalized = normalize(tag);
    if (normalized == null || containsTag(tags, normalized)) return tags;
    return [...tags, normalized];
  }

  /// Returns [tags] without [tag] (ignoring case).
  static List<String> remove(List<String> tags, String tag) {
    final lower = tag.toLowerCase();
    return [
      for (final t in tags)
        if (t.toLowerCase() != lower) t,
    ];
  }

  /// Reads the value of [key] from a note's json,
  /// skipping anything that isn't a usable tag.
  static List<String> fromJson(Object? json) {
    if (json is! List) return const [];
    var tags = <String>[];
    for (final tag in json) {
      if (tag is String) tags = add(tags, tag);
    }
    return tags;
  }

  /// The value to save under [key], or null to leave the key out.
  static List<String>? toJson(List<String> tags) =>
      tags.isEmpty ? null : List.of(tags);

  /// Sorts tags alphabetically, ignoring case.
  static int compare(String a, String b) {
    final result = a.toLowerCase().compareTo(b.toLowerCase());
    return result != 0 ? result : a.compareTo(b);
  }

  /// Reads the tags of a `.sbn2` (BSON) note file without parsing
  /// the rest of it: only the root keys are read, and big values
  /// like the pages are skipped over.
  ///
  /// Returns an empty list if the file has no tags or can't be read.
  static Future<List<String>> readFromFile(File file) async {
    RandomAccessFile? raf;
    try {
      raf = await file.open();
      return await _readTags(raf);
    } catch (e) {
      log.fine('Could not read tags from ${file.path}: $e');
      return const [];
    } finally {
      await raf?.close();
    }
  }

  static Future<List<String>> _readTags(RandomAccessFile raf) async {
    final length = await raf.length();
    if (length < 5) return const [];

    final documentSize = _int32(await raf.read(4), 0);
    // The document ends with a 0 byte
    final end = min(documentSize, length) - 1;

    var position = 4;
    while (position < end) {
      await raf.setPosition(position);
      var head = await raf.read(64);
      if (head.isEmpty || head[0] == 0) break;
      var keyEnd = head.indexOf(0, 1);
      if (keyEnd < 0) {
        // An unusually long key
        await raf.setPosition(position);
        head = await raf.read(1024);
        keyEnd = head.indexOf(0, 1);
        if (keyEnd < 0) return const [];
      }

      final type = head[0];
      final elementKey = utf8.decode(head.sublist(1, keyEnd));
      final valueStart = position + keyEnd + 1;

      Future<int> valueInt32() async {
        if (keyEnd + 5 <= head.length) return _int32(head, keyEnd + 1);
        await raf.setPosition(valueStart);
        return _int32(await raf.read(4), 0);
      }

      final int valueSize;
      switch (type) {
        case 0x01: // double
        case 0x09: // UTC datetime
        case 0x11: // timestamp
        case 0x12: // int64
          valueSize = 8;
        case 0x02: // string
        case 0x0D: // JavaScript code
        case 0x0E: // symbol
          valueSize = 4 + await valueInt32();
        case 0x03: // document
        case 0x04: // array
        case 0x0F: // code with scope
          valueSize = await valueInt32();
        case 0x05: // binary
          valueSize = 5 + await valueInt32();
        case 0x06: // undefined
        case 0x0A: // null
        case 0x7F: // max key
        case 0xFF: // min key
          valueSize = 0;
        case 0x07: // ObjectId
          valueSize = 12;
        case 0x08: // bool
          valueSize = 1;
        case 0x10: // int32
          valueSize = 4;
        case 0x13: // decimal128
          valueSize = 16;
        case 0x0C: // DBPointer
          valueSize = 4 + await valueInt32() + 12;
        default:
          // e.g. a regex, which Saber never writes
          return const [];
      }
      if (valueSize < 0) return const [];

      if (elementKey == key) {
        if (type != 0x04) return const [];
        await raf.setPosition(valueStart);
        final bytes = await raf.read(valueSize);
        if (bytes.length != valueSize) return const [];
        final array = BsonCodec.deserialize(BsonBinary.from(bytes));
        return fromJson(array.values.toList());
      }

      position = valueStart + valueSize;
    }
    return const [];
  }

  static int _int32(Uint8List bytes, int offset) {
    if (bytes.length < offset + 4) throw const FormatException('Truncated');
    return ByteData.sublistView(bytes, offset, offset + 4).getInt32(0, .little);
  }
}
