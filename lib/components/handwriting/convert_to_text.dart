import 'dart:math';

import 'package:collection/collection.dart';
import 'package:logging/logging.dart';
import 'package:material_ui/material_ui.dart';
import 'package:saber/components/handwriting/handwriting_dialogs.dart';
import 'package:saber/data/editor/editor_core_info.dart';
import 'package:saber/data/editor/editor_history.dart';
import 'package:saber/data/handwriting/handwriting_backend.dart';
import 'package:saber/data/handwriting/handwriting_languages.dart';
import 'package:saber/data/handwriting/handwriting_recognizer.dart';
import 'package:saber/data/handwriting/ink_conversion.dart';
import 'package:saber/data/handwriting/text_placement.dart';
import 'package:saber/data/prefs.dart';
import 'package:saber/data/tools/select.dart';
import 'package:saber/i18n/strings.g.dart';

/// The "Convert to text" action in the selection bar.
///
/// Recognizes the selected handwriting, lets the user check the text,
/// and inserts it into the page's text at the height of the handwriting.
abstract final class HandwritingConversion {
  static final log = Logger('HandwritingConversion');

  /// The most alternative readings to offer.
  static const maxAlternatives = 5;

  /// ML Kit uses at most 20 characters of context.
  static const maxPreContextLength = 20;

  /// Whether the action should be shown.
  static bool get isAvailable => HandwritingBackend.isAvailable;

  /// Converts the current selection.
  ///
  /// [onChanged] is called after the note changed, to redraw and autosave.
  static Future<void> convertSelection({
    required BuildContext context,
    required EditorCoreInfo coreInfo,
    required EditorHistory history,
    required VoidCallback onChanged,
  }) async {
    final select = Select.currentSelect;
    if (!select.doneSelecting) return;
    final pageIndex = select.selectResult.pageIndex;
    if (pageIndex < 0 || pageIndex >= coreInfo.pages.length) return;

    final messenger = ScaffoldMessenger.of(context);
    void showMessage(String message) {
      messenger.showSnackBar(SnackBar(content: Text(message)));
    }

    final recognizer = HandwritingBackend.current;
    if (!recognizer.isAvailable) return showMessage(t.handwriting.unsupported);

    final languageTag = HandwritingBackend.languageTag;
    final ink = InkConversion.convert(
      List.of(select.selectResult.strokes),
      rightToLeft: HandwritingLanguages.isRightToLeft(languageTag),
    );
    if (ink.isEmpty) return showMessage(t.handwriting.noHandwriting);

    if (!await _ensureModel(context, recognizer, languageTag)) return;
    if (!context.mounted) return;

    final outcome = await runWithProgress(
      context,
      message: t.handwriting.recognizing,
      task: (_) => _recognize(recognizer, ink, languageTag),
    );
    if (!context.mounted) return;
    final List<List<String>> readings;
    switch (outcome) {
      case TaskSucceeded(:final value):
        readings = value;
      case TaskFailed(:final error):
        log.warning('Recognition failed', error);
        return showMessage(_messageFor(error, t.handwriting.recognitionFailed));
      case TaskCancelled():
        return;
    }

    final text = readings.map((line) => line.firstOrNull ?? '').join('\n');
    if (text.trim().isEmpty)
      return showMessage(t.handwriting.nothingRecognized);

    final choice = await showConversionResultDialog(
      context,
      text: text,
      alternatives: readings.length == 1 ? readings.single : const [],
      removeHandwriting: stows.handwritingReplaceStrokes.value,
    );
    if (choice == null) return;
    final lines = choice.text.trimRight().split('\n');
    if (lines.every((line) => line.trim().isEmpty)) return;

    final page = coreInfo.pages[pageIndex];
    if (choice.removeHandwriting) {
      // Record this before the text change, so that the first undo removes
      // the text and the second brings the handwriting back.
      final strokes = ink.strokes;
      for (final stroke in strokes) {
        page.strokes.remove(stroke);
      }
      history.recordChange(HistoricDelete(strokes: strokes, images: const []));
    }

    final controller = page.quill.controller;
    final edit = TextPlacement.plan(
      plainText: controller.document.toPlainText(),
      targetLine: TextPlacement.lineIndexAt(
        ink.lines.first.bounds.center.dy,
        lineHeight: coreInfo.lineHeight,
      ),
      lines: lines,
    );
    // The editor's Quill listener records this in the undo history.
    // ignoreFocus stops Quill from opening the keyboard.
    controller.replaceText(
      edit.index,
      edit.length,
      edit.text,
      null,
      ignoreFocus: true,
    );

    select.unselect();
    onChanged();
  }

  /// Makes sure the model for [languageTag] is downloaded,
  /// asking the user first. Returns false if it isn't.
  static Future<bool> _ensureModel(
    BuildContext context,
    HandwritingRecognizer recognizer,
    String languageTag,
  ) async {
    final messenger = ScaffoldMessenger.of(context);
    final bool isDownloaded;
    try {
      isDownloaded = await recognizer.isModelDownloaded(languageTag);
    } catch (e, st) {
      log.warning('Failed to check model for $languageTag', e, st);
      messenger.showSnackBar(
        SnackBar(
          content: Text(
            _messageFor(e, t.handwriting.settings.modelCheckFailed),
          ),
        ),
      );
      return false;
    }
    if (isDownloaded) return true;
    if (!context.mounted) return false;

    final languageName = HandwritingLanguages.nameOf(languageTag);
    final confirmed = await showModelDownloadPrompt(
      context,
      languageName: languageName,
      sizeMb: recognizer.approximateModelSizeMb,
    );
    if (!confirmed) return false;

    while (true) {
      if (!context.mounted) return false;
      final outcome = await runWithProgress(
        context,
        message: t.handwriting.download.inProgress(language: languageName),
        task: (onProgress) =>
            recognizer.downloadModel(languageTag, onProgress: onProgress),
        cancellable: true,
      );
      switch (outcome) {
        case TaskSucceeded():
          return true;
        case TaskCancelled():
          return false;
        case TaskFailed(:final error):
          log.warning('Failed to download model for $languageTag', error);
          if (!context.mounted) return false;
          final retry = await showRetryDialog(
            context,
            _messageFor(error, t.handwriting.download.failed),
          );
          if (!retry) return false;
      }
    }
  }

  /// Recognizes each line, and returns its readings, best first.
  static Future<List<List<String>>> _recognize(
    HandwritingRecognizer recognizer,
    ConvertedInk ink,
    String languageTag,
  ) async {
    final readings = <List<String>>[];
    var preContext = '';
    for (final line in ink.lines) {
      final candidates = await recognizer.recognizeLine(
        line.ink,
        languageTag: languageTag,
        preContext: preContext,
      );
      final texts = candidates
          .map((candidate) => candidate.text.trim())
          .where((text) => text.isNotEmpty)
          .toSet()
          .take(maxAlternatives)
          .toList();
      readings.add(texts);

      final best = texts.firstOrNull;
      if (best != null) {
        preContext = '$preContext $best'.trim();
        preContext = preContext.substring(
          max(0, preContext.length - maxPreContextLength),
        );
      }
    }
    return readings;
  }

  static String _messageFor(Object error, String fallback) {
    if (error is! HandwritingException) return fallback;
    return switch (error.kind) {
      .unsupported => t.handwriting.unsupported,
      .invalidLanguage => t.handwriting.invalidLanguage,
      .modelMissing || .downloadFailed || .recognitionFailed => fallback,
    };
  }
}
