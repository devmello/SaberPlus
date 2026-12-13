import 'dart:ui' show Locale, PlatformDispatcher;

import 'package:flutter/services.dart';
import 'package:saber/data/ai/writing_prompts.dart';

/// A word in a text that looks misspelled.
class const SpellingIssue({
  /// Where the word is in the text, in UTF-16 code units.
  required final int start,
  required final int end,
  required final String word,

  /// Replacements, best first. May be empty.
  required final List<String> suggestions,
});

/// Finds spelling mistakes with the platform's spell checker, or places
/// the corrections suggested by the AI assistant.
///
/// flutter_quill doesn't spell check, so this uses Flutter's
/// [DefaultSpellCheckService] directly: the same on-device service that
/// Flutter's own text fields use (Android and iOS).
abstract final class SpellCheck {
  /// Whether this platform has a spell checker Flutter can use.
  static bool get isPlatformAvailable =>
      PlatformDispatcher.instance.nativeSpellCheckServiceDefined;

  /// Checks [text] with the platform's spell checker, one line at a time.
  ///
  /// Returns null if the spell checker didn't answer, e.g. because none
  /// is enabled in the device's settings.
  static Future<List<SpellingIssue>?> withPlatform(
    String text,
    Locale locale, {
    SpellCheckService? service,
  }) async {
    service ??= DefaultSpellCheckService();
    final issues = <SpellingIssue>[];
    var lineStart = 0;
    var answered = false;
    for (final line in text.split('\n')) {
      if (line.trim().isNotEmpty) {
        final spans = await service.fetchSpellCheckSuggestions(locale, line);
        if (spans == null) {
          // The first request failing means there's no spell checker.
          if (!answered) return null;
        } else {
          answered = true;
          for (final span in spans) {
            final start = span.range.start, end = span.range.end;
            if (start < 0 || end > line.length || start >= end) continue;
            issues.add(
              SpellingIssue(
                start: lineStart + start,
                end: lineStart + end,
                word: line.substring(start, end),
                suggestions: span.suggestions,
              ),
            );
          }
        }
      }
      lineStart += line.length + 1;
    }
    return issues;
  }

  static final _letterOrDigit = RegExp(r'[\p{L}\p{N}]', unicode: true);

  /// Finds where each of [corrections] is in [text]: every whole-word
  /// occurrence of its original word. Sorted by position.
  static List<SpellingIssue> locate(
    String text,
    List<AiCorrection> corrections,
  ) {
    final issues = <SpellingIssue>[];
    for (final correction in corrections) {
      final word = correction.original;
      var start = text.indexOf(word);
      while (start >= 0) {
        final end = start + word.length;
        final wholeWord =
            (start == 0 || !_isWordChar(text, start - 1)) &&
            (end == text.length || !_isWordChar(text, end));
        final overlaps = issues.any(
          (issue) => start < issue.end && end > issue.start,
        );
        if (wholeWord && !overlaps) {
          issues.add(
            SpellingIssue(
              start: start,
              end: end,
              word: word,
              suggestions: correction.suggestions,
            ),
          );
        }
        start = text.indexOf(word, end);
      }
    }
    issues.sort((a, b) => a.start.compareTo(b.start));
    return issues;
  }

  static bool _isWordChar(String text, int index) =>
      _letterOrDigit.hasMatch(text[index]);
}
