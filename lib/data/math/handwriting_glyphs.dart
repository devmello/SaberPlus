import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:logging/logging.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:perfect_freehand/perfect_freehand.dart';
import 'package:saber/components/canvas/_stroke.dart';

/// Writes answers like `48` or `x = -2, 2` as pen strokes in the user's
/// handwriting.
///
/// Until the user's own characters are known, built-in glyphs drawn like
/// a pen would are used. [learn] keeps the last few samples of each of
/// [characters] from lines a recognizer has read, and [write] prefers
/// them.
class HandwritingGlyphs {
  new _(this._file, this._samples);

  /// Only the built-in glyphs; learns into memory without saving.
  factory builtIn() => HandwritingGlyphs._(null, {});

  static final log = Logger('HandwritingGlyphs');

  /// Loads learned samples from [file] (default:
  /// `<app support dir>/math/glyphs.json`, via path_provider's
  /// getApplicationSupportDirectory). A missing or corrupt file means
  /// "no samples". [learn] saves back to the same file.
  static Future<HandwritingGlyphs> load([File? file]) async {
    file ??= File(
      p.join(
        (await getApplicationSupportDirectory()).path,
        'math',
        'glyphs.json',
      ),
    );
    final String json;
    try {
      json = await file.readAsString();
    } on PathNotFoundException {
      return HandwritingGlyphs._(file, {});
    } on FileSystemException catch (e) {
      log.warning('Could not read handwriting samples: $e');
      return HandwritingGlyphs._(file, {});
    }
    final samples = _decode(json);
    if (samples == null) log.warning('Ignoring corrupt ${file.path}');
    return HandwritingGlyphs._(file, samples ?? {});
  }

  /// The characters [write] can draw (and spaces): digits, `-`, `.`,
  /// `=`, `,` and lowercase letters, for solutions like `x = 2`.
  static const characters = '0123456789-.=,abcdefghijklmnopqrstuvwxyz';

  static const _digits = '0123456789';

  /// Samples kept per character; newer ones replace older ones.
  static const _maxSamples = 5;

  /// The space after each character, in digit heights.
  static const _spacing = 0.15;

  /// A space between words, in digit heights (plus [_spacing]).
  static const _space = _Glyph.space(0.2);

  /// Where [learn] saves, or null to keep samples in memory only.
  final File? _file;

  /// Learned samples by character, oldest first.
  final Map<String, List<_Glyph>> _samples;

  /// The last save; the next one waits for it, so saves don't share
  /// the temporary file.
  Future<void> _saving = Future.value();

  /// Learns the user's [characters] from [strokes], which a
  /// recognizer read as [latex]. Returns how many glyph samples were
  /// stored (0 if the line couldn't be segmented).
  ///
  /// Only a plain row of single characters (digits, letters, `+ - = . × ÷`
  /// and brackets) can be segmented: strokes are grouped by overlapping
  /// x-ranges, one group per character.
  Future<int> learn(List<Stroke> strokes, String latex) async {
    final split = _split(strokes, latex);
    if (split == null) return 0;
    final (symbols, clusters) = split;

    final digitBounds = [
      for (var i = 0; i < symbols.length; i++)
        if (_digits.contains(symbols[i])) _bounds(clusters[i]),
    ];
    if (digitBounds.isEmpty) return 0;
    final height = _median([for (final b in digitBounds) b.height]);
    final baseline = _median([for (final b in digitBounds) b.bottom]);
    if (height <= 0) return 0;

    var stored = 0;
    for (var i = 0; i < symbols.length; i++) {
      if (!characters.contains(symbols[i])) continue;
      final left = _bounds(clusters[i]).left;
      final glyph = _Glyph([
        for (final stroke in clusters[i])
          [
            for (final point in stroke)
              Offset(
                _round((point.dx - left) / height),
                _round((point.dy - baseline) / height + 1),
              ),
          ],
      ]);
      final samples = _samples[symbols[i]] ??= [];
      samples.add(glyph);
      if (samples.length > _maxSamples) {
        samples.removeRange(0, samples.length - _maxSamples);
      }
      stored++;
    }
    if (stored > 0) await _save();
    return stored;
  }

  /// The median height of the digits in [strokes], which a recognizer
  /// read as [latex], or null if the line can't be split into its
  /// characters (see [learn]) or has no digits.
  static double? digitHeightOf(List<Stroke> strokes, String latex) {
    final split = _split(strokes, latex);
    if (split == null) return null;
    final (symbols, clusters) = split;
    final heights = [
      for (var i = 0; i < symbols.length; i++)
        if (_digits.contains(symbols[i])) _bounds(clusters[i]).height,
    ];
    if (heights.isEmpty) return null;
    final height = _median(heights);
    return height > 0 ? height : null;
  }

  /// Strokes that write [text] (only [characters] and spaces; anything
  /// else throws ArgumentError): starting at [origin] = left end of the baseline,
  /// digits [height] tall, copying color, toolId, options.size,
  /// pressureEnabled, pageIndex and page from [style].
  ///
  /// A character that repeats uses its learned samples in turn.
  List<Stroke> write(
    String text, {
    required Offset origin,
    required double height,
    required Stroke style,
  }) {
    final strokes = <Stroke>[];
    final pressure = _typicalPressure(style);
    var x = origin.dx;
    for (final glyph in _glyphsOf(text)) {
      for (final points in glyph.strokes) {
        final stroke = Stroke(
          color: style.color,
          pressureEnabled: style.pressureEnabled,
          options: _copyOptions(style.options),
          pageIndex: style.pageIndex,
          page: style.page,
          toolId: style.toolId,
        );
        for (final point in points) {
          stroke.addPoint(
            Offset(x + point.dx * height, origin.dy + (point.dy - 1) * height),
            pressure,
          );
        }
        strokes.add(stroke);
      }
      x += (glyph.width + _spacing) * height;
    }
    return strokes;
  }

  /// The median pen pressure of [style], so answers are as thick as the
  /// ink, or null if it has none (then pressure is simulated).
  static double? _typicalPressure(Stroke style) {
    // ignore: invalid_use_of_protected_member, invalid_use_of_visible_for_testing_member
    final pressures = style.points.map((p) => p.pressure).nonNulls.toList()
      ..sort();
    if (pressures.isEmpty) return null;
    return pressures[pressures.length ~/ 2];
  }

  /// The width [write] would use for [text] at [height].
  ///
  /// That's from the origin to the right edge of the last character.
  double widthOf(String text, double height) {
    final glyphs = _glyphsOf(text);
    if (glyphs.isEmpty) return 0;
    final widths = glyphs.fold(0.0, (sum, glyph) => sum + glyph.width);
    return (widths + _spacing * (glyphs.length - 1)) * height;
  }

  /// The glyph for each character of [text].
  List<_Glyph> _glyphsOf(String text) {
    final seen = <String, int>{};
    return [
      for (final char in text.split(''))
        _glyphOf(char, seen.update(char, (n) => n + 1, ifAbsent: () => 0)),
    ];
  }

  /// The glyph for the [occurrence]th [char] in a text: newest sample
  /// first, then older ones, else the built-in glyph. A learned digit
  /// is fitted to the digit height, so one written bigger or lower than
  /// the rest of its line doesn't come out that way in every answer.
  _Glyph _glyphOf(String char, int occurrence) {
    if (char == ' ') return _space;
    if (char.length != 1 || !characters.contains(char)) {
      throw ArgumentError.value(
        char,
        'text',
        'Only $characters and spaces can be written',
      );
    }
    final samples = _samples[char];
    if (samples == null || samples.isEmpty) return _builtIn[char]!;
    final sample = samples[samples.length - 1 - occurrence % samples.length];
    return _digits.contains(char) ? sample.fitted() : sample;
  }

  /// A copy of [options] for a finished stroke, not sharing anything.
  static StrokeOptions _copyOptions(StrokeOptions options) => options.copyWith(
    isComplete: true,
    start: options.start.copyWith(customTaper: options.start.customTaper),
    end: options.end.copyWith(customTaper: options.end.customTaper),
  );

  Future<void> _save() {
    final file = _file;
    if (file == null) return Future.value();
    final json = jsonEncode({
      'version': 1,
      'glyphs': {
        for (final MapEntry(:key, :value) in _samples.entries)
          key: [for (final glyph in value) glyph.toJson()],
      },
    });
    return _saving = _saving.then((_) => _write(file, json));
  }

  static Future<void> _write(File file, String json) async {
    final temp = File('${file.path}.tmp');
    try {
      await file.parent.create(recursive: true);
      await temp.writeAsString(json, flush: true);
      await temp.rename(file.path);
    } on FileSystemException catch (e) {
      log.warning('Could not save handwriting samples: $e');
    }
  }

  /// The samples in a saved file, or null if it's corrupt.
  static Map<String, List<_Glyph>>? _decode(String json) {
    final Object? decoded;
    try {
      decoded = jsonDecode(json);
    } on FormatException {
      return null;
    }
    if (decoded case {
      'version': 1,
      'glyphs': final Map<String, Object?> glyphs,
    }) {
      final samples = <String, List<_Glyph>>{};
      for (final MapEntry(:key, :value) in glyphs.entries) {
        if (key.length != 1 || !characters.contains(key)) return null;
        if (value is! List) return null;
        final list = <_Glyph>[];
        for (final sample in value) {
          final glyph = _Glyph.fromJson(sample);
          if (glyph == null) return null;
          list.add(glyph);
        }
        samples[key] = list.length > _maxSamples
            ? list.sublist(list.length - _maxSamples)
            : list;
      }
      return samples;
    }
    return null;
  }

  static final _command = RegExp(r'\\([a-zA-Z]+|.)');
  static final _whitespace = RegExp(r'\s');
  static final _plain = RegExp(r'^[0-9a-zA-Z+\-=.×÷()]+$');

  /// [strokes] grouped into one cluster per character of [latex], or
  /// null if they can't be (see [learn]).
  static (List<String>, List<List<List<Offset>>>)? _split(
    List<Stroke> strokes,
    String latex,
  ) {
    final symbols = _symbolsOf(latex);
    if (symbols == null) return null;
    final clusters = _cluster([
      for (final stroke in strokes) _pointsOf(stroke),
    ]);
    if (clusters.length != symbols.length) return null;
    return (symbols, clusters);
  }

  /// The characters of [latex] if it's a plain row of single characters,
  /// with `\times` and `\cdot` as `×` and `\div` as `÷`; otherwise null.
  static List<String>? _symbolsOf(String latex) {
    var plain = true;
    final symbols = latex
        .replaceAllMapped(_command, (match) {
          final symbol = switch (match[1]) {
            'times' || 'cdot' => '×',
            'div' => '÷',
            _ => null,
          };
          if (symbol == null) plain = false;
          return symbol ?? '';
        })
        .replaceAll(_whitespace, '');
    if (!plain || !_plain.hasMatch(symbols)) return null;
    return symbols.split('');
  }

  /// Groups strokes into characters: sorted by left edge, a stroke joins
  /// the previous group if their x-ranges overlap (within a tenth of the
  /// median stroke height), which keeps `+`, `=`, `4` and `×` together.
  static List<List<List<Offset>>> _cluster(List<List<Offset>> strokes) {
    final items = [
      for (final points in strokes)
        if (points.isNotEmpty) (points: points, bounds: _bounds([points])),
    ]..sort((a, b) => a.bounds.left.compareTo(b.bounds.left));
    if (items.isEmpty) return const [];
    final tolerance =
        0.1 * _median([for (final item in items) item.bounds.height]);

    final clusters = <List<List<Offset>>>[];
    var right = double.negativeInfinity;
    for (final item in items) {
      if (item.bounds.left > right + tolerance) clusters.add([]);
      clusters.last.add(item.points);
      right = max(right, item.bounds.right);
    }
    return clusters;
  }

  /// The pen positions of [stroke].
  static List<Offset> _pointsOf(Stroke stroke) => [
    // ignore: invalid_use_of_protected_member, invalid_use_of_visible_for_testing_member
    for (final point in stroke.points) Offset(point.dx, point.dy),
  ];

  static Rect _bounds(Iterable<List<Offset>> strokes) {
    var left = double.infinity, top = double.infinity;
    var right = double.negativeInfinity, bottom = double.negativeInfinity;
    for (final stroke in strokes) {
      for (final point in stroke) {
        left = min(left, point.dx);
        top = min(top, point.dy);
        right = max(right, point.dx);
        bottom = max(bottom, point.dy);
      }
    }
    return Rect.fromLTRB(left, top, right, bottom);
  }

  static double _median(List<double> values) {
    final sorted = [...values]..sort();
    final mid = sorted.length ~/ 2;
    return sorted.length.isOdd
        ? sorted[mid]
        : (sorted[mid - 1] + sorted[mid]) / 2;
  }

  static double _round(double value) => (value * 1000).roundToDouble() / 1000;

  /// How far the built-in glyphs lean right, per digit height.
  static const _slant = 0.1;

  /// The distance between points of the built-in glyphs.
  static const _pointSpacing = 0.05;

  /// The built-in glyphs as pen paths, upright in a box where the digit
  /// height is 1, y = 0 is the top and y = 1 the baseline.
  ///
  /// Each stroke is a list of x, y pairs that a smooth curve passes
  /// through. A repeated point is a sharp corner.
  static const _builtInPaths = <String, List<List<double>>>{
    '0': [
      [
        0.34, 0.03, 0.15, 0.07, 0.04, 0.3, 0.03, 0.62, 0.13, 0.9, //
        0.3, 0.99, 0.47, 0.9, 0.55, 0.62, 0.52, 0.27, 0.43, 0.07,
        0.29, 0.02, 0.22, 0.05,
      ],
    ],
    '1': [
      [0.04, 0.2, 0.13, 0.1, 0.21, 0.0, 0.21, 0.0, 0.2, 0.5, 0.19, 1.0],
    ],
    '2': [
      [
        0.03, 0.25, 0.12, 0.08, 0.29, 0.0, 0.45, 0.05, 0.52, 0.22, //
        0.46, 0.44, 0.26, 0.7, 0.03, 0.98, 0.03, 0.98, 0.3, 0.96,
        0.57, 0.97,
      ],
    ],
    '3': [
      [
        0.05, 0.12, 0.21, 0.01, 0.4, 0.02, 0.5, 0.16, 0.45, 0.33, //
        0.23, 0.46, 0.23, 0.46, 0.45, 0.53, 0.55, 0.72, 0.48, 0.91,
        0.28, 0.99, 0.04, 0.91,
      ],
    ],
    '4': [
      [0.39, 0.0, 0.19, 0.35, 0.02, 0.66, 0.02, 0.66, 0.3, 0.655, 0.58, 0.64],
      [0.46, 0.12, 0.445, 0.56, 0.43, 1.0],
    ],
    '5': [
      [
        0.11, 0.02, 0.08, 0.45, 0.08, 0.45, 0.26, 0.38, 0.45, 0.43, //
        0.55, 0.63, 0.5, 0.86, 0.3, 0.98, 0.04, 0.92,
      ],
      [0.12, 0.02, 0.33, 0.015, 0.52, 0.0],
    ],
    '6': [
      [
        0.47, 0.02, 0.27, 0.12, 0.1, 0.38, 0.04, 0.68, 0.13, 0.92, //
        0.31, 0.99, 0.49, 0.9, 0.54, 0.7, 0.44, 0.54, 0.26, 0.5,
        0.08, 0.62,
      ],
    ],
    '7': [
      [0.02, 0.04, 0.28, 0.02, 0.56, 0.02, 0.56, 0.02, 0.38, 0.45, 0.22, 1.0],
    ],
    '8': [
      [
        0.47, 0.13, 0.33, 0.01, 0.13, 0.05, 0.08, 0.24, 0.27, 0.43, //
        0.49, 0.6, 0.53, 0.82, 0.33, 0.99, 0.09, 0.91, 0.06, 0.71,
        0.24, 0.5, 0.43, 0.35, 0.5, 0.16, 0.41, 0.04,
      ],
    ],
    '9': [
      [
        0.5, 0.17, 0.38, 0.02, 0.17, 0.03, 0.05, 0.19, 0.1, 0.39, //
        0.3, 0.46, 0.47, 0.37, 0.53, 0.12, 0.53, 0.12, 0.5, 0.56,
        0.45, 1.0,
      ],
    ],
    '-': [
      [0.02, 0.56, 0.22, 0.545, 0.44, 0.55],
    ],
    '.': [
      [0.03, 0.97, 0.045, 0.99],
    ],
    '=': [
      [0.02, 0.44, 0.25, 0.435, 0.48, 0.44],
      [0.02, 0.7, 0.25, 0.695, 0.48, 0.7],
    ],
    ',': [
      [0.09, 0.9, 0.09, 1.0, 0.03, 1.13],
    ],
    // Lowercase letters: x-height from 0.45 to the baseline, ascenders
    // from 0, descenders to about 1.35.
    'a': [
      [
        0.42, 0.55, 0.3, 0.45, 0.14, 0.5, 0.05, 0.72, 0.12, 0.95, //
        0.27, 0.99, 0.39, 0.85, 0.43, 0.47, 0.43, 0.47, 0.43, 0.8,
        0.47, 0.98, 0.52, 0.97,
      ],
    ],
    'b': [
      [
        0.08, 0.0, 0.07, 0.5, 0.06, 1.0, 0.06, 1.0, 0.08, 0.72, //
        0.25, 0.48, 0.43, 0.56, 0.47, 0.78, 0.37, 0.97, 0.18, 0.99,
        0.07, 0.9,
      ],
    ],
    'c': [
      [
        0.42, 0.52, 0.28, 0.45, 0.1, 0.52, 0.03, 0.75, 0.12, 0.95, //
        0.3, 1.0, 0.44, 0.92,
      ],
    ],
    'd': [
      [
        0.42, 0.55, 0.3, 0.45, 0.14, 0.5, 0.05, 0.72, 0.12, 0.95, //
        0.27, 0.99, 0.39, 0.85, 0.43, 0.5, 0.45, 0.0, 0.45, 0.0,
        0.44, 0.5, 0.45, 1.0,
      ],
    ],
    'e': [
      [
        0.06, 0.74, 0.25, 0.73, 0.43, 0.68, 0.38, 0.5, 0.22, 0.45, //
        0.07, 0.56, 0.04, 0.78, 0.15, 0.96, 0.32, 1.0, 0.45, 0.92,
      ],
    ],
    'f': [
      [0.42, 0.08, 0.32, 0.0, 0.2, 0.06, 0.16, 0.3, 0.15, 0.7, 0.14, 1.0],
      [0.02, 0.47, 0.18, 0.465, 0.36, 0.46],
    ],
    'g': [
      [
        0.42, 0.55, 0.3, 0.45, 0.14, 0.5, 0.05, 0.68, 0.12, 0.86, //
        0.27, 0.9, 0.39, 0.8, 0.43, 0.47, 0.43, 0.47, 0.42, 0.9,
        0.4, 1.2, 0.27, 1.33, 0.12, 1.3, 0.04, 1.2,
      ],
    ],
    'h': [
      [
        0.07, 0.0, 0.07, 0.5, 0.06, 1.0, 0.06, 1.0, 0.1, 0.65, //
        0.25, 0.47, 0.4, 0.52, 0.44, 0.75, 0.44, 1.0,
      ],
    ],
    'i': [
      [0.1, 0.47, 0.1, 0.75, 0.1, 1.0],
      [0.1, 0.22, 0.11, 0.24],
    ],
    'j': [
      [0.25, 0.47, 0.25, 0.8, 0.24, 1.15, 0.15, 1.32, 0.03, 1.25],
      [0.26, 0.22, 0.27, 0.24],
    ],
    'k': [
      [0.07, 0.0, 0.07, 0.5, 0.06, 1.0],
      [0.4, 0.47, 0.22, 0.65, 0.08, 0.75, 0.08, 0.75, 0.25, 0.85, 0.44, 1.0],
    ],
    'l': [
      [0.1, 0.0, 0.1, 0.5, 0.11, 0.92, 0.18, 1.0],
    ],
    'm': [
      [
        0.05, 0.47, 0.05, 0.75, 0.05, 1.0, 0.05, 1.0, 0.08, 0.65, //
        0.2, 0.46, 0.31, 0.52, 0.34, 0.75, 0.34, 1.0, 0.34, 1.0,
        0.37, 0.65, 0.49, 0.46, 0.6, 0.52, 0.63, 0.75, 0.63, 1.0,
      ],
    ],
    'n': [
      [
        0.05, 0.47, 0.05, 0.75, 0.05, 1.0, 0.05, 1.0, 0.08, 0.65, //
        0.22, 0.46, 0.38, 0.52, 0.42, 0.75, 0.42, 1.0,
      ],
    ],
    'o': [
      [
        0.3, 0.46, 0.12, 0.5, 0.04, 0.72, 0.12, 0.95, 0.28, 1.0, //
        0.42, 0.92, 0.46, 0.7, 0.38, 0.5, 0.24, 0.45, 0.18, 0.48,
      ],
    ],
    'p': [
      [
        0.06, 0.47, 0.06, 0.9, 0.05, 1.35, 0.05, 1.35, 0.06, 0.9, //
        0.1, 0.6, 0.25, 0.46, 0.42, 0.52, 0.46, 0.74, 0.36, 0.96,
        0.18, 0.99, 0.07, 0.9,
      ],
    ],
    'q': [
      [
        0.42, 0.55, 0.3, 0.45, 0.14, 0.5, 0.05, 0.72, 0.12, 0.95, //
        0.27, 0.99, 0.39, 0.85, 0.43, 0.47, 0.43, 0.47, 0.42, 0.9,
        0.42, 1.35, 0.42, 1.35, 0.5, 1.25,
      ],
    ],
    'r': [
      [
        0.06, 0.47, 0.06, 0.75, 0.05, 1.0, 0.05, 1.0, 0.08, 0.7, //
        0.18, 0.52, 0.3, 0.46, 0.4, 0.49,
      ],
    ],
    's': [
      [
        0.4, 0.5, 0.28, 0.45, 0.12, 0.48, 0.08, 0.6, 0.2, 0.7, //
        0.36, 0.78, 0.42, 0.9, 0.3, 1.0, 0.14, 0.99, 0.03, 0.93,
      ],
    ],
    't': [
      [0.18, 0.15, 0.18, 0.6, 0.19, 0.92, 0.27, 1.0, 0.36, 0.96],
      [0.03, 0.47, 0.2, 0.465, 0.38, 0.46],
    ],
    'u': [
      [
        0.05, 0.47, 0.05, 0.8, 0.12, 0.98, 0.25, 1.0, 0.36, 0.9, //
        0.41, 0.7, 0.41, 0.47, 0.41, 0.47, 0.41, 0.8, 0.43, 1.0,
      ],
    ],
    'v': [
      [0.03, 0.47, 0.13, 0.73, 0.22, 1.0, 0.22, 1.0, 0.32, 0.73, 0.43, 0.47],
    ],
    'w': [
      [
        0.02, 0.47, 0.1, 0.73, 0.17, 1.0, 0.17, 1.0, 0.25, 0.73, //
        0.32, 0.5, 0.32, 0.5, 0.39, 0.73, 0.47, 1.0, 0.47, 1.0,
        0.55, 0.73, 0.63, 0.47,
      ],
    ],
    'x': [
      [0.03, 0.47, 0.22, 0.73, 0.42, 1.0],
      [0.42, 0.47, 0.22, 0.73, 0.03, 1.0],
    ],
    'y': [
      [0.04, 0.47, 0.14, 0.72, 0.24, 0.97],
      [0.44, 0.47, 0.32, 0.82, 0.2, 1.15, 0.1, 1.33, 0.02, 1.3],
    ],
    'z': [
      [
        0.04, 0.48, 0.22, 0.47, 0.42, 0.47, 0.42, 0.47, 0.22, 0.73, //
        0.03, 1.0, 0.03, 1.0, 0.24, 0.99, 0.45, 0.98,
      ],
    ],
  };

  static final _builtIn = {
    for (final MapEntry(:key, :value) in _builtInPaths.entries)
      key: _drawGlyph(value),
  };

  /// A built-in glyph from its paths, slanted and starting at x = 0.
  static _Glyph _drawGlyph(List<List<double>> paths) {
    final strokes = [
      for (final path in paths)
        [
          for (final point in _drawPath(path))
            Offset(point.dx + _slant * (1 - point.dy), point.dy),
        ],
    ];
    final left = _bounds(strokes).left;
    return _Glyph([
      for (final stroke in strokes)
        [for (final point in stroke) point - Offset(left, 0)],
    ]);
  }

  /// Points along [path] (see [_builtInPaths]), [_pointSpacing] apart.
  static List<Offset> _drawPath(List<double> path) {
    final points = [
      for (var i = 0; i + 1 < path.length; i += 2) Offset(path[i], path[i + 1]),
    ];
    final result = <Offset>[];
    var start = 0;
    for (var i = 1; i <= points.length; i++) {
      if (i < points.length && points[i] != points[i - 1]) continue;
      final piece = _resample(_curve(points.sublist(start, i)));
      result.addAll(result.isEmpty ? piece : piece.skip(1));
      start = i;
    }
    return result;
  }

  /// Dense points on a centripetal Catmull–Rom curve through [points].
  static List<Offset> _curve(List<Offset> points) {
    if (points.length < 2) return points;
    const steps = 16;
    double knot(Offset a, Offset b) => max(sqrt((b - a).distance), 1e-4);
    Offset mix(Offset a, Offset b, double ta, double tb, double t) =>
        (a * (tb - t) + b * (t - ta)) / (tb - ta);

    final result = [points.first];
    for (var i = 0; i + 1 < points.length; i++) {
      final p1 = points[i], p2 = points[i + 1];
      final p0 = i > 0 ? points[i - 1] : p1 * 2 - p2;
      final p3 = i + 2 < points.length ? points[i + 2] : p2 * 2 - p1;
      const t0 = 0.0;
      final t1 = t0 + knot(p0, p1);
      final t2 = t1 + knot(p1, p2);
      final t3 = t2 + knot(p2, p3);
      for (var s = 1; s <= steps; s++) {
        final t = t1 + (t2 - t1) * s / steps;
        final a1 = mix(p0, p1, t0, t1, t);
        final a2 = mix(p1, p2, t1, t2, t);
        final a3 = mix(p2, p3, t2, t3, t);
        final b1 = mix(a1, a2, t0, t2, t);
        final b2 = mix(a2, a3, t1, t3, t);
        result.add(mix(b1, b2, t1, t2, t));
      }
    }
    return result;
  }

  /// Points evenly spaced along [points], about [_pointSpacing] apart,
  /// keeping both ends.
  static List<Offset> _resample(List<Offset> points) {
    var length = 0.0;
    for (var i = 1; i < points.length; i++) {
      length += (points[i] - points[i - 1]).distance;
    }
    final segments = max(1, (length / _pointSpacing).round());
    final step = length / segments;
    final result = [points.first];
    var walked = 0.0;
    for (var i = 1; i < points.length && result.length < segments; i++) {
      final segment = (points[i] - points[i - 1]).distance;
      if (segment == 0) continue;
      while (result.length < segments &&
          walked + segment >= step * result.length) {
        final t = (step * result.length - walked) / segment;
        result.add(Offset.lerp(points[i - 1], points[i], t)!);
      }
      walked += segment;
    }
    return result..add(points.last);
  }
}

/// One way of writing a character: strokes in a box where the digit
/// height is 1, y = 1 is the baseline and the leftmost point is at x = 0.
class _Glyph {
  new(this.strokes)
    : width = strokes.fold(
        0.0,
        (width, stroke) => stroke.fold(width, (w, point) => max(w, point.dx)),
      );

  /// Nothing, [width] wide.
  const new space(this.width) : strokes = const [];

  /// A glyph saved with [toJson], or null if [json] isn't one.
  static _Glyph? fromJson(Object? json) {
    if (json is! List || json.isEmpty) return null;
    final strokes = <List<Offset>>[];
    for (final stroke in json) {
      if (stroke is! List || stroke.isEmpty) return null;
      final points = <Offset>[];
      for (final point in stroke) {
        if (point case [final num x, final num y]) {
          points.add(Offset(x.toDouble(), y.toDouble()));
        } else {
          return null;
        }
      }
      strokes.add(points);
    }
    return _Glyph(strokes);
  }

  final List<List<Offset>> strokes;

  /// This glyph scaled to be 1 tall, from y = 0 down to the baseline at
  /// y = 1, with its left edge at x = 0.
  _Glyph fitted() {
    final bounds = HandwritingGlyphs._bounds(strokes);
    if (!(bounds.height > 0)) return this;
    return _Glyph([
      for (final stroke in strokes)
        [
          for (final point in stroke)
            Offset(
              (point.dx - bounds.left) / bounds.height,
              (point.dy - bounds.top) / bounds.height,
            ),
        ],
    ]);
  }

  /// The distance from the leftmost to the rightmost point.
  final double width;

  List<List<List<double>>> toJson() => [
    for (final stroke in strokes)
      [
        for (final point in stroke) [point.dx, point.dy],
      ],
  ];
}
