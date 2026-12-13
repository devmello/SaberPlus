import 'dart:convert';
import 'dart:typed_data';

import 'package:archive/archive.dart' show getCrc32;

/// Reads and writes uncompressed international text (`iTXt`) chunks in PNGs.
///
/// Equations store their LaTeX source in their fallback PNG with
/// [latexKeyword], so it survives when an older Saber version
/// re-saves the note without the `latex` key.
abstract final class PngTextChunk {
  /// The keyword of the chunk holding an equation's LaTeX source.
  static const latexKeyword = 'saber-latex';

  static const _signature = [137, 80, 78, 71, 13, 10, 26, 10];
  static const _iTXt = 'iTXt';
  static const _iEND = 'IEND';

  /// Returns a copy of [png] with an `iTXt` chunk ([keyword], [text]).
  /// Any existing `iTXt` chunk with the same keyword is replaced.
  ///
  /// Throws a [FormatException] if [png] isn't a well-formed PNG.
  static Uint8List write(Uint8List png, String keyword, String text) {
    assert(keyword.isNotEmpty && keyword.length <= 79);
    final chunks = _chunks(png);
    final out = BytesBuilder(copy: false)..add(_signature);
    for (final chunk in chunks) {
      if (chunk.type == _iEND) {
        out.add(_encodeChunk(_iTXt, _encodeITXt(keyword, text)));
      } else if (chunk.type == _iTXt && _keywordOf(chunk.data) == keyword) {
        continue;
      }
      out.add(Uint8List.sublistView(png, chunk.start, chunk.end));
    }
    return out.takeBytes();
  }

  /// Returns the text of the first `iTXt` chunk with [keyword] in [png],
  /// or null if there is none or [png] isn't a well-formed PNG.
  static String? read(Uint8List png, String keyword) {
    final List<_Chunk> chunks;
    try {
      chunks = _chunks(png);
    } on FormatException {
      return null;
    }
    for (final chunk in chunks) {
      if (chunk.type != _iTXt) continue;
      if (_keywordOf(chunk.data) != keyword) continue;
      return _decodeITXtText(chunk.data);
    }
    return null;
  }

  static List<_Chunk> _chunks(Uint8List png) {
    if (png.length < _signature.length) {
      throw const FormatException('Not a PNG: too short');
    }
    for (var i = 0; i < _signature.length; i++) {
      if (png[i] != _signature[i]) {
        throw const FormatException('Not a PNG: bad signature');
      }
    }

    final view = ByteData.sublistView(png);
    final chunks = <_Chunk>[];
    var offset = _signature.length;
    while (offset < png.length) {
      if (offset + 12 > png.length) {
        throw const FormatException('Truncated PNG chunk header');
      }
      final length = view.getUint32(offset);
      final end = offset + 12 + length;
      if (end > png.length) {
        throw const FormatException('Truncated PNG chunk');
      }
      final type = ascii.decode(png.sublist(offset + 4, offset + 8));
      chunks.add(
        _Chunk(
          type: type,
          start: offset,
          end: end,
          data: Uint8List.sublistView(png, offset + 8, offset + 8 + length),
        ),
      );
      offset = end;
      if (type == _iEND) break;
    }
    if (chunks.isEmpty || chunks.last.type != _iEND) {
      throw const FormatException('PNG has no IEND chunk');
    }
    return chunks;
  }

  static Uint8List _encodeChunk(String type, Uint8List data) {
    final typeBytes = ascii.encode(type);
    final out = ByteData(12 + data.length);
    out.setUint32(0, data.length);
    final bytes = out.buffer.asUint8List();
    bytes.setRange(4, 8, typeBytes);
    bytes.setRange(8, 8 + data.length, data);
    out.setUint32(8 + data.length, getCrc32([...typeBytes, ...data]));
    return bytes;
  }

  /// keyword \0 compression-flag(0) compression-method(0)
  /// language-tag \0 translated-keyword \0 text(UTF-8)
  static Uint8List _encodeITXt(String keyword, String text) =>
      Uint8List.fromList([
        ...latin1.encode(keyword),
        0,
        0,
        0,
        0,
        0,
        ...utf8.encode(text),
      ]);

  static String? _keywordOf(Uint8List data) {
    final end = data.indexOf(0);
    if (end <= 0) return null;
    return latin1.decode(data.sublist(0, end));
  }

  static String? _decodeITXtText(Uint8List data) {
    var i = data.indexOf(0); // end of keyword
    if (i < 0 || i + 2 >= data.length) return null;
    final compressed = data[i + 1] != 0;
    if (compressed) return null; // we never write compressed text
    i = data.indexOf(0, i + 3); // end of language tag
    if (i < 0) return null;
    i = data.indexOf(0, i + 1); // end of translated keyword
    if (i < 0) return null;
    try {
      return utf8.decode(data.sublist(i + 1));
    } on FormatException {
      return null;
    }
  }
}

class _Chunk {
  const new({
    required this.type,
    required this.start,
    required this.end,
    required this.data,
  });
  final String type;

  /// The offset of the chunk's length field in the PNG.
  final int start;

  /// The offset just after the chunk's CRC.
  final int end;
  final Uint8List data;
}
