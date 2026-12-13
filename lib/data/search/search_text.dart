/// Text helpers for note search: case- and accent-insensitive
/// word-prefix matching.
///
/// Text is normalized by lowercasing it and removing accents from Latin,
/// Greek and Cyrillic letters. Dart has no Unicode normalization, so
/// accents are removed with a table of common letters, plus any
/// combining accents (U+0300 to U+036F).
abstract final class SearchText {
  /// Lowercased and without accents, e.g. `Ça Été` becomes `ca ete`.
  static String normalize(String text) => _normalize(text, null);

  /// Like [normalize], but also returns where each character of the
  /// result came from in [text], to highlight matches in the original.
  static NormalizedText normalizeWithMap(String text) {
    final sourceIndex = <int>[];
    final normalized = _normalize(text, sourceIndex);
    sourceIndex.add(text.length);
    return NormalizedText(normalized, sourceIndex);
  }

  /// The normalized words of a search [query], without duplicates.
  static List<String> queryTokens(String query) => [
    ...{
      for (final match in _wordRegExp.allMatches(normalize(query))) match[0]!,
    },
  ];

  /// The indices in the normalized [text] where the normalized [token]
  /// starts a word.
  static Iterable<int> wordPrefixMatches(String text, String token) sync* {
    if (token.isEmpty) return;
    var index = text.indexOf(token);
    while (index >= 0) {
      if (isWordStart(text, index)) yield index;
      index = text.indexOf(token, index + 1);
    }
  }

  /// Whether the normalized [text] has a word starting with [token].
  static bool containsWordPrefix(String text, String token) =>
      wordPrefixMatches(text, token).isNotEmpty;

  /// Whether a word starts at [index] in [text].
  ///
  /// Words are runs of letters and digits; a switch between letters and
  /// digits also starts a word, so `x` is found in `2x`. Scripts written
  /// without spaces, like Chinese and Thai, can match anywhere.
  static bool isWordStart(String text, int index) {
    if (index <= 0) return true;
    final previous = text.codeUnitAt(index - 1);
    final current = text.codeUnitAt(index);
    if (!isWordChar(previous)) return true;
    if (_isUnspaced(current) || _isUnspaced(previous)) return true;
    return _isDigit(previous) != _isDigit(current);
  }

  /// Whether [index] is just after the end of a word in [text].
  static bool isWordEnd(String text, int index) {
    if (index >= text.length) return true;
    final next = text.codeUnitAt(index);
    if (!isWordChar(next)) return true;
    if (_isUnspaced(next)) return true;
    return _isDigit(text.codeUnitAt(index - 1)) != _isDigit(next);
  }

  /// Whether the UTF-16 code unit [unit] is part of a word:
  /// a letter, digit or combining mark.
  static bool isWordChar(int unit) {
    if (unit < 0x80) {
      return _isDigit(unit) ||
          (unit >= 0x61 && unit <= 0x7A) ||
          (unit >= 0x41 && unit <= 0x5A);
    }
    // Characters outside the BMP: mostly CJK and emoji.
    if (unit >= 0xD800 && unit <= 0xDFFF) return true;
    return _wordCharCache[unit] ??= _wordCharRegExp.hasMatch(
      String.fromCharCode(unit),
    );
  }

  /// The ranges of [text] (not normalized) that match [tokens]
  /// as word prefixes, sorted and merged.
  static List<(int, int)> matchRanges(String text, List<String> tokens) {
    if (tokens.isEmpty || text.isEmpty) return const [];
    final normalized = normalizeWithMap(text);
    final ranges = <(int, int)>[];
    for (final token in tokens) {
      for (final start in wordPrefixMatches(normalized.text, token)) {
        ranges.add(normalized.sourceRange(start, start + token.length));
      }
    }
    if (ranges.isEmpty) return const [];
    ranges.sort((a, b) => a.$1.compareTo(b.$1));
    final merged = <(int, int)>[ranges.first];
    for (final range in ranges.skip(1)) {
      final last = merged.last;
      if (range.$1 <= last.$2) {
        if (range.$2 > last.$2) merged.last = (last.$1, range.$2);
      } else {
        merged.add(range);
      }
    }
    return merged;
  }

  static bool _isDigit(int unit) => unit >= 0x30 && unit <= 0x39;

  /// Scripts that don't put spaces between words.
  static bool _isUnspaced(int unit) =>
      (unit >= 0x0E00 && unit <= 0x0EFF) || // Thai, Lao
      (unit >= 0x1000 && unit <= 0x109F) || // Myanmar
      (unit >= 0x1780 && unit <= 0x17FF) || // Khmer
      (unit >= 0x3040 && unit <= 0x30FF) || // Hiragana, Katakana
      (unit >= 0x3400 && unit <= 0x4DBF) || // CJK extension A
      (unit >= 0x4E00 && unit <= 0x9FFF) || // CJK
      (unit >= 0xF900 && unit <= 0xFAFF) || // CJK compatibility
      (unit >= 0xD800 && unit <= 0xDFFF); // outside the BMP

  static final _wordRegExp = RegExp(r'[\p{L}\p{N}\p{M}]+', unicode: true);
  static final _wordCharRegExp = RegExp(r'[\p{L}\p{N}\p{M}]', unicode: true);
  static final _wordCharCache = <int, bool>{};

  static String _normalize(String text, List<int>? sourceIndex) {
    final buffer = StringBuffer();
    var i = 0;
    while (i < text.length) {
      final unit = text.codeUnitAt(i);
      if (unit < 0x80) {
        buffer.writeCharCode(unit >= 0x41 && unit <= 0x5A ? unit + 32 : unit);
        sourceIndex?.add(i);
        i++;
        continue;
      }

      var rune = unit, width = 1;
      if (unit >= 0xD800 && unit <= 0xDBFF && i + 1 < text.length) {
        final low = text.codeUnitAt(i + 1);
        if (low >= 0xDC00 && low <= 0xDFFF) {
          rune = 0x10000 + ((unit - 0xD800) << 10) + (low - 0xDC00);
          width = 2;
        }
      }
      final folded = _foldCache[rune] ??= _fold(rune);
      buffer.write(folded);
      if (sourceIndex != null) {
        for (var k = 0; k < folded.length; k++) {
          sourceIndex.add(i);
        }
      }
      i += width;
    }
    return buffer.toString();
  }

  static final _foldCache = <int, String>{};

  static String _fold(int rune) {
    final lower = String.fromCharCode(rune).toLowerCase();
    final buffer = StringBuffer();
    for (final r in lower.runes) {
      if (r >= 0x0300 && r <= 0x036F) continue; // combining accent
      final folded = _foldMap[r];
      if (folded != null) {
        buffer.write(folded);
      } else {
        buffer.writeCharCode(r);
      }
    }
    return buffer.toString();
  }

  static final _foldMap = <int, String>{
    for (final MapEntry(key: letters, value: folded) in _folds.entries)
      for (final rune in letters.runes) rune: folded,
  };

  /// Lowercase letters with accents, and what they become.
  static const _folds = <String, String>{
    'àáâãäåāăą': 'a',
    'çćĉċč': 'c',
    'ďđð': 'd',
    'èéêëēĕėęě': 'e',
    'ĝğġģ': 'g',
    'ĥħ': 'h',
    'ìíîïĩīĭįı': 'i',
    'ĵ': 'j',
    'ķ': 'k',
    'ĺļľŀł': 'l',
    'ñńņň': 'n',
    'òóôõöøōŏő': 'o',
    'ŕŗř': 'r',
    'śŝşšș': 's',
    'ţťŧț': 't',
    'ùúûüũūŭůűų': 'u',
    'ŵ': 'w',
    'ýÿŷ': 'y',
    'źżž': 'z',
    'ß': 'ss',
    'æ': 'ae',
    'œ': 'oe',
    'þ': 'th',
    'ά': 'α',
    'έ': 'ε',
    'ή': 'η',
    'ίϊΐ': 'ι',
    'ό': 'ο',
    'ύϋΰ': 'υ',
    'ώ': 'ω',
    'ς': 'σ',
    'ё': 'е',
  };
}

/// Normalized text, see [SearchText.normalizeWithMap].
class NormalizedText {
  const new(this.text, this.sourceIndex);

  final String text;

  /// For each character of [text], its index in the original text,
  /// followed by the original length.
  final List<int> sourceIndex;

  /// The original range for the range [start] to [end] of [text].
  ///
  /// A range that ends inside an expanded letter, like the first `s`
  /// of `ß`, covers the whole letter.
  (int, int) sourceRange(int start, int end) {
    if (end <= start) return (sourceIndex[start], sourceIndex[start]);
    final last = sourceIndex[end - 1];
    var i = end;
    // The last entry is the original length, so this stops there.
    while (sourceIndex[i] <= last) i++;
    return (sourceIndex[start], sourceIndex[i]);
  }
}
