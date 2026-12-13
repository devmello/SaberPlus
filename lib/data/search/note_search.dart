import 'dart:math';

import 'package:saber/data/search/search_index.dart';
import 'package:saber/data/search/search_text.dart';

/// A note that matches a search.
class SearchResult {
  new({
    required this.entry,
    required this.score,
    required this.kinds,
    required this.snippetField,
    required this.tokens,
  });

  final SearchEntry entry;

  /// Higher is better.
  final int score;

  /// What matched, in the order of [SearchFieldKind.values].
  final List<SearchFieldKind> kinds;

  /// The best match that isn't the title, to show as a snippet.
  final SearchField? snippetField;

  /// The normalized search words.
  final List<String> tokens;

  /// The note's name, with the matches highlighted.
  late final title = HighlightedText.of(entry.name, tokens, maxLength: null);

  /// Some text around the first match in [snippetField].
  late final HighlightedText? snippet = snippetField == null
      ? null
      : HighlightedText.of(snippetField!.text, tokens);
}

/// Text split into plain and highlighted parts.
class HighlightedText {
  const new(this.spans, {this.cutStart = false, this.cutEnd = false});

  /// The parts of the text, and whether each one is highlighted.
  final List<(String, bool)> spans;

  /// Whether text was left out before or after the [spans].
  final bool cutStart, cutEnd;

  /// How many characters to show before the first match.
  static const contextBefore = 40;

  /// [text] with the matches of [tokens] highlighted.
  ///
  /// If [maxLength] isn't null, only about that many characters are
  /// kept, starting a bit before the first match. Runs of white space
  /// become single spaces.
  factory of(String text, List<String> tokens, {int? maxLength = 160}) {
    final ranges = SearchText.matchRanges(text, tokens);
    var start = 0, end = text.length;
    if (maxLength != null && text.length > maxLength) {
      final firstMatch = ranges.isEmpty ? 0 : ranges.first.$1;
      start = max(0, firstMatch - contextBefore);
      if (start > 0) {
        // Don't start in the middle of a word.
        final space = text.indexOf(_whiteSpace, start);
        if (space >= 0 && space < firstMatch) start = space + 1;
      }
      end = min(text.length, start + maxLength);
      if (end < text.length) {
        final space = text.lastIndexOf(_whiteSpace, end);
        if (space > firstMatch) end = space;
      }
      // Don't cut an emoji or other surrogate pair in two.
      if (start > 0 && _isLowSurrogate(text.codeUnitAt(start))) start--;
      if (end < text.length && _isLowSurrogate(text.codeUnitAt(end))) end--;
    }

    final spans = <(String, bool)>[];
    void add(int from, int to, bool highlighted) {
      from = max(from, start);
      to = min(to, end);
      if (to <= from) return;
      spans.add((
        text.substring(from, to).replaceAll(_whiteSpace, ' '),
        highlighted,
      ));
    }

    var position = start;
    for (final (from, to) in ranges) {
      if (to <= start || from >= end) continue;
      add(position, from, false);
      add(from, to, true);
      position = max(position, to);
    }
    add(position, end, false);

    if (spans.isNotEmpty) {
      final (first, firstHighlighted) = spans.first;
      spans.first = (first.trimLeft(), firstHighlighted);
      final (last, lastHighlighted) = spans.last;
      spans.last = (last.trimRight(), lastHighlighted);
    }
    return HighlightedText(
      spans,
      cutStart: start > 0,
      cutEnd: end < text.length,
    );
  }

  static bool _isLowSurrogate(int codeUnit) =>
      codeUnit >= 0xDC00 && codeUnit <= 0xDFFF;

  static final _whiteSpace = RegExp(r'\s+');

  /// The text without highlights.
  String get plainText =>
      '${cutStart ? '…' : ''}'
      '${spans.map((span) => span.$1).join()}'
      '${cutEnd ? '…' : ''}';
}

/// Finds the notes that match a search query.
abstract final class NoteSearch {
  /// Bonus for a search word that is a whole word in the note.
  static const wholeWordBonus = 1;

  /// The notes in [entries] that contain every word of [query], at the
  /// start of a word (case and accents are ignored), best first.
  static List<SearchResult> run(Iterable<SearchEntry> entries, String query) {
    final tokens = SearchText.queryTokens(query);
    if (tokens.isEmpty) return const [];

    final results = <SearchResult>[];
    for (final entry in entries) {
      final result = _match(entry, tokens);
      if (result != null) results.add(result);
    }
    results.sort((a, b) {
      final byScore = b.score.compareTo(a.score);
      if (byScore != 0) return byScore;
      final byDate = b.entry.modified.compareTo(a.entry.modified);
      if (byDate != 0) return byDate;
      return a.entry.path.compareTo(b.entry.path);
    });
    return results;
  }

  static SearchResult? _match(SearchEntry entry, List<String> tokens) {
    final bestScores = List.filled(tokens.length, 0);
    final kinds = <SearchFieldKind>{};
    SearchField? snippetField;
    var snippetTokens = 0;

    for (final field in [entry.title, ...entry.fields]) {
      var matchedTokens = 0;
      for (final (i, token) in tokens.indexed) {
        final score = _scoreOf(field, token);
        if (score == 0) continue;
        matchedTokens++;
        bestScores[i] = max(bestScores[i], score);
      }
      if (matchedTokens == 0) continue;
      kinds.add(field.kind);
      if (field.kind != .title &&
          (matchedTokens > snippetTokens ||
              matchedTokens == snippetTokens &&
                  field.kind.weight > snippetField!.kind.weight)) {
        snippetField = field;
        snippetTokens = matchedTokens;
      }
    }

    if (bestScores.contains(0)) return null;
    return SearchResult(
      entry: entry,
      score: bestScores.reduce((a, b) => a + b),
      kinds: SearchFieldKind.values.where(kinds.contains).toList(),
      snippetField: snippetField,
      tokens: tokens,
    );
  }

  /// How well [token] matches [field], or 0 if it doesn't.
  static int _scoreOf(SearchField field, String token) {
    var score = 0;
    final text = field.normalized;
    for (final index in SearchText.wordPrefixMatches(text, token)) {
      score = field.kind.weight;
      if (SearchText.isWordEnd(text, index + token.length)) {
        return score + wholeWordBonus;
      }
    }
    return score;
  }
}
