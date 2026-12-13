import 'dart:math';

import 'package:collection/collection.dart';
import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter_quill/flutter_quill.dart'
    show Document, QuillController;
import 'package:flutter_quill/quill_delta.dart';
import 'package:go_router/go_router.dart';
import 'package:logging/logging.dart';
import 'package:material_ui/material_ui.dart';
import 'package:saber/components/ai/writing_tools_sheets.dart';
import 'package:saber/components/canvas/_asset_cache.dart';
import 'package:saber/components/canvas/_stroke.dart';
import 'package:saber/components/canvas/image/editor_image.dart';
import 'package:saber/components/handwriting/convert_to_text.dart';
import 'package:saber/components/handwriting/handwriting_dialogs.dart';
import 'package:saber/components/theming/adaptive_alert_dialog.dart';
import 'package:saber/data/ai/ai_client.dart';
import 'package:saber/data/ai/ai_prefs.dart';
import 'package:saber/data/ai/markdown_to_delta.dart';
import 'package:saber/data/ai/note_content.dart';
import 'package:saber/data/ai/offline_translator.dart';
import 'package:saber/data/ai/spell_check.dart';
import 'package:saber/data/ai/translation_languages.dart';
import 'package:saber/data/ai/writing_prompts.dart';
import 'package:saber/data/editor/editor_history.dart';
import 'package:saber/data/editor/page.dart';
import 'package:saber/data/handwriting/handwriting_backend.dart';
import 'package:saber/data/handwriting/handwriting_languages.dart';
import 'package:saber/data/handwriting/ink_conversion.dart';
import 'package:saber/data/handwriting/text_placement.dart';
import 'package:saber/data/routes.dart';
import 'package:saber/data/tools/_tool.dart';
import 'package:saber/data/tools/select.dart';
import 'package:saber/i18n/strings.g.dart';
import 'package:saber/pages/editor/editor.dart';
import 'package:saber/pages/home/home.dart';

enum WritingTool { summarize, format, translate, spellCheck }

/// What a writing tool works on.
sealed class WritingTarget {
  const new();
}

/// The note: Summarize and Translate read every page, Format and
/// Check spelling work on the page at [pageIndex].
class const NoteTarget(final int pageIndex) extends WritingTarget;

/// Typed text selected on a page, from [start] to [end].
class const TypedTarget({
  required final int pageIndex,
  required final int start,
  required final int end,
}) extends WritingTarget;

/// Handwriting and images selected with the select tool.
class const InkTarget({
  required final int pageIndex,
  required final List<Stroke> strokes,
  required final List<EditorImage> images,
  required final Rect bounds,
}) extends WritingTarget;

/// Summarize, format, translate and spell check a note.
///
/// Summarize and Format need an AI assistant (see [AiStows]). Translate
/// works on the device without one (Android), and Check spelling uses
/// the platform's spell checker. Nothing is sent anywhere unless an
/// AI assistant is chosen in the settings and the user uses a tool.
abstract final class WritingTools {
  static final log = Logger('WritingTools');

  /// The selected text if there is any, otherwise the current page.
  static WritingTarget targetFor(EditorState editor) {
    final quill = editor.quillFocus.value;
    // Leaving text editing collapses the selection, but check anyway.
    if (quill != null && editor.currentTool == Tool.textEditing) {
      final pageIndex = editor.coreInfo.pages.indexWhere(
        (page) => page.quill == quill,
      );
      final selection = quill.controller.selection;
      if (pageIndex >= 0 && selection.isValid && !selection.isCollapsed) {
        return TypedTarget(
          pageIndex: pageIndex,
          start: selection.start,
          end: selection.end,
        );
      }
    }
    return NoteTarget(editor.currentPageIndex);
  }

  /// The select tool's selection, or null if nothing is selected.
  static InkTarget? inkTarget() {
    final select = Select.currentSelect;
    if (!select.doneSelecting || select.selectResult.isEmpty) return null;
    return InkTarget(
      pageIndex: select.selectResult.pageIndex,
      strokes: List.of(select.selectResult.strokes),
      images: List.of(select.selectResult.images),
      bounds: select.selectResult.path.getBounds(),
    );
  }

  static String nameOf(WritingTool tool) => switch (tool) {
    .summarize => t.ai.summarize,
    .format => t.ai.format,
    .translate => t.ai.translate,
    .spellCheck => t.ai.spellCheck,
  };

  static IconData iconOf(WritingTool tool) => switch (tool) {
    .summarize => Icons.short_text,
    .format => Icons.format_align_left,
    .translate => Icons.translate,
    .spellCheck => Icons.spellcheck,
  };

  /// Runs [tool] on [target].
  static Future<void> run(
    EditorState editor,
    WritingTool tool,
    WritingTarget target, {
    AiClient? client,
  }) async {
    client ??= await aiStows.createClient();
    try {
      switch (tool) {
        case .summarize:
          await _summarize(editor, target, client);
        case .format:
          await _format(editor, target, client);
        case .translate:
          await _translate(editor, target, client);
        case .spellCheck:
          await _spellCheck(editor, target, client);
      }
    } finally {
      client?.close();
    }
  }

  /// Shows the tools that work on the select tool's selection.
  static Future<void> showSelectionMenu(EditorState editor) async {
    final target = inkTarget();
    if (target == null) return;
    final tool = await showModalBottomSheet<WritingTool>(
      context: editor.context,
      showDragHandle: true,
      constraints: const BoxConstraints(maxWidth: 500),
      builder: (context) => SafeArea(
        child: Column(
          mainAxisSize: .min,
          children: [
            Text(t.ai.selectionTools, style: TextTheme.of(context).titleMedium),
            const SizedBox(height: 8),
            for (final tool in const [
              WritingTool.summarize,
              WritingTool.translate,
              WritingTool.spellCheck,
            ])
              ListTile(
                leading: Icon(iconOf(tool)),
                title: Text(nameOf(tool)),
                onTap: () => Navigator.pop(context, tool),
              ),
          ],
        ),
      ),
    );
    if (tool == null || !editor.mounted) return;
    await run(editor, tool, target);
  }

  // ---------------------------------------------------------------------
  // The tools

  static Future<void> _summarize(
    EditorState editor,
    WritingTarget target,
    AiClient? client,
  ) async {
    final context = editor.context;
    if (client == null) {
      if (context.mounted) await _showSetup(context, WritingTool.summarize);
      return;
    }
    final content = await _readContent(editor, target, allPages: true);
    if (content == null || !context.mounted) return;
    final text = content.toPrompt();
    if (text.isEmpty) return _showMessage(context, _emptyMessage(target));

    final prompt = WritingPrompts.summarize(
      text,
      maxChars: client.maxInputChars,
    );
    final reply = await _ask(context, client, prompt, t.ai.working.summarize);
    if (reply == null || !context.mounted) return;
    await WritingToolsSheets.showResult(
      context,
      title: t.ai.result.summary,
      markdown: reply,
      notice: prompt.truncated
          ? t.ai.result.truncated(count: client.maxInputChars)
          : null,
      insertLabel: _insertLabel(editor, target),
      onInsert: editor.coreInfo.readOnly
          ? null
          : () => insertResult(editor, target, reply),
    );
  }

  static Future<void> _format(
    EditorState editor,
    WritingTarget target,
    AiClient? client,
  ) async {
    final context = editor.context;
    if (editor.coreInfo.readOnly) return;
    final (int pageIndex, int start, int end) = switch (target) {
      NoteTarget(:final pageIndex) => (
        pageIndex,
        0,
        // Everything but the document's final newline.
        editor.coreInfo.pages[pageIndex].quill.controller.document.length - 1,
      ),
      TypedTarget(:final pageIndex, :final start, :final end) => (
        pageIndex,
        start,
        end,
      ),
      InkTarget() => (-1, 0, 0), // Format is only for typed text
    };
    if (pageIndex < 0) return;
    final controller = editor.coreInfo.pages[pageIndex].quill.controller;
    final plainText = controller.document.toPlainText();
    final original = plainText.substring(start, min(end, plainText.length));
    if (original.trim().isEmpty) {
      return _showMessage(context, t.ai.empty.typed);
    }

    if (client == null) {
      if (context.mounted) await _showSetup(context, WritingTool.format);
      return;
    }
    final prompt = WritingPrompts.format(
      original,
      maxChars: client.maxInputChars,
    );
    if (prompt == null) return _showMessage(context, t.ai.formatTooLong);
    final reply = await _ask(context, client, prompt, t.ai.working.format);
    if (reply == null || !context.mounted) return;

    var delta = MarkdownToDelta.convert(reply);
    if (!original.endsWith('\n')) delta = _withoutFinalNewline(delta);
    final apply = await WritingToolsSheets.showFormatPreview(
      context,
      delta: MarkdownToDelta.convert(reply),
    );
    if (!apply) return;
    if (!replaceTypedText(
      editor,
      pageIndex: pageIndex,
      start: start,
      original: original,
      replacement: delta,
    )) {
      if (context.mounted) _showMessage(context, t.ai.spelling.changed);
    }
  }

  static Future<void> _translate(
    EditorState editor,
    WritingTarget target,
    AiClient? client,
  ) async {
    final context = editor.context;
    final offline = OfflineTranslation.current;
    if (client == null && !offline.isAvailable) {
      if (context.mounted) await _showSetup(context, WritingTool.translate);
      return;
    }
    if (!context.mounted) return;

    final content = await _readContent(
      editor,
      target,
      allPages: true,
      includeExtras: false,
    );
    if (content == null || !context.mounted) return;
    final text = content.writtenText;
    if (text.trim().isEmpty) {
      return _showMessage(context, _emptyMessage(target));
    }

    if (!aiStows.translateTo.loaded) await aiStows.translateTo.waitUntilRead();
    if (!context.mounted) return;
    final appLanguage = TranslationLanguages.forLocaleTag(
      LocaleSettings.currentLocale.languageTag,
    );
    final choice = await WritingToolsSheets.showTranslateDialog(
      context,
      offline: client == null,
      from: TranslationLanguages.forLocaleTag(HandwritingBackend.languageTag),
      to: TranslationLanguages.byCode(aiStows.translateTo.value) ?? appLanguage,
    );
    if (choice == null || !context.mounted) return;
    aiStows.translateTo.value = choice.to.code;

    final String? translation;
    String? notice;
    if (client != null) {
      final prompt = WritingPrompts.translate(
        text,
        language: choice.to.englishName,
        maxChars: client.maxInputChars,
      );
      translation = await _ask(context, client, prompt, t.ai.working.translate);
      if (prompt.truncated) {
        notice = t.ai.result.truncated(count: client.maxInputChars);
      }
    } else {
      translation = await _translateOffline(
        context,
        offline,
        text,
        from: choice.from!,
        to: choice.to,
      );
    }
    if (translation == null || !context.mounted) return;
    final result = translation;
    await WritingToolsSheets.showResult(
      context,
      title: t.ai.result.translation,
      markdown: result,
      notice: notice,
      insertLabel: _insertLabel(editor, target),
      onInsert: editor.coreInfo.readOnly
          ? null
          : () => insertResult(editor, target, result),
    );
  }

  static Future<void> _spellCheck(
    EditorState editor,
    WritingTarget target,
    AiClient? client,
  ) async {
    final context = editor.context;
    if (client == null && !SpellCheck.isPlatformAvailable) {
      if (context.mounted) await _showSetup(context, WritingTool.spellCheck);
      return;
    }

    // The typed text, and where it starts in its page's document.
    var typed = '';
    var typedStart = 0;
    var pageIndex = -1;
    Map<int, String>? handwriting = const {};
    switch (target) {
      case NoteTarget():
        pageIndex = target.pageIndex;
        typed = editor.coreInfo.pages[pageIndex].quill.controller.document
            .toPlainText();
        handwriting = await _recognize(context, {
          pageIndex: editor.coreInfo.pages[pageIndex].strokes,
        });
      case TypedTarget():
        pageIndex = target.pageIndex;
        final plainText = editor
            .coreInfo
            .pages[pageIndex]
            .quill
            .controller
            .document
            .toPlainText();
        typed = plainText.substring(
          target.start,
          min(target.end, plainText.length),
        );
        typedStart = target.start;
      case InkTarget():
        pageIndex = target.pageIndex;
        handwriting = await _recognize(context, {pageIndex: target.strokes});
    }
    if (handwriting == null || !context.mounted) return;
    final written = handwriting[pageIndex] ?? '';
    if (typed.trim().isEmpty && written.trim().isEmpty) {
      return _showMessage(context, _emptyMessage(target));
    }

    final List<SpellingIssue> typedIssues, handwritingIssues;
    if (client != null) {
      const separator = '\n\n[Handwriting, recognized automatically]\n';
      final prompt = WritingPrompts.spellCheck(
        written.isEmpty ? typed : '$typed$separator$written',
        maxChars: client.maxInputChars,
      );
      final reply = await _ask(
        context,
        client,
        prompt,
        t.ai.working.spellCheck,
      );
      if (reply == null || !context.mounted) return;
      final List<AiCorrection> corrections;
      try {
        corrections = WritingPrompts.parseCorrections(reply);
      } on AiException catch (e) {
        log.info('Unexpected spell check reply: $e');
        if (context.mounted) await _showError(context, e, client.serviceName);
        return;
      }
      typedIssues = SpellCheck.locate(typed, corrections);
      handwritingIssues = SpellCheck.locate(written, corrections);
    } else {
      final locale = _localeOf(HandwritingBackend.languageTag);
      final outcome = await runWithProgress(
        context,
        message: t.ai.working.spellCheck,
        task: (_) async => (
          await SpellCheck.withPlatform(typed, locale),
          await SpellCheck.withPlatform(written, locale),
        ),
      );
      if (!context.mounted) return;
      final (typedResult, writtenResult) = switch (outcome) {
        TaskSucceeded(:final value) => value,
        _ => (null, null),
      };
      if ((typed.trim().isNotEmpty && typedResult == null) ||
          (written.trim().isNotEmpty && writtenResult == null)) {
        return _showSetup(context, WritingTool.spellCheck);
      }
      typedIssues = typedResult ?? const [];
      handwritingIssues = writtenResult ?? const [];
    }
    if (!context.mounted) return;

    if (typedIssues.isEmpty && handwritingIssues.isEmpty) {
      return _showMessage(context, t.ai.spelling.none);
    }
    final fixer = _TypedFixer(editor, pageIndex: pageIndex);
    await WritingToolsSheets.showSpelling(
      context,
      typed: [
        for (final issue in typedIssues)
          SpellingIssue(
            start: typedStart + issue.start,
            end: typedStart + issue.end,
            word: issue.word,
            suggestions: issue.suggestions,
          ),
      ],
      handwriting: handwritingIssues,
      onFix: editor.coreInfo.readOnly ? null : fixer.fix,
    );
  }

  // ---------------------------------------------------------------------
  // Reading the note

  /// Reads what [target] contains. Handwriting is recognized first, if
  /// this device can. If [allPages], a [NoteTarget] reads the whole note,
  /// otherwise its page. [includeExtras] adds equations, text in images
  /// and transcripts.
  ///
  /// Returns null if the user cancelled.
  static Future<NoteContent?> _readContent(
    EditorState editor,
    WritingTarget target, {
    required bool allPages,
    bool includeExtras = true,
  }) async {
    final coreInfo = editor.coreInfo;
    switch (target) {
      case TypedTarget(:final pageIndex, :final start, :final end):
        final text = coreInfo.pages[pageIndex].quill.controller.document
            .toPlainText();
        return NoteContent(
          pages: [
            PageContent(
              pageIndex: pageIndex,
              typed: text.substring(start, min(end, text.length)).trim(),
            ),
          ],
        );
      case InkTarget(:final pageIndex, :final strokes, :final images):
        final handwriting = await _recognize(editor.context, {
          pageIndex: strokes,
        });
        if (handwriting == null) return null;
        final assets = OrderedAssetCache();
        final page = NoteContent.fromJson(
          {
            'z': [
              {
                'i': [for (final image in images) image.toJson(assets)],
              },
            ],
          },
          typed: const [''],
          handwriting: {0: handwriting[pageIndex] ?? ''},
          includeTranscripts: false,
        ).pages.single;
        return NoteContent(
          pages: [
            PageContent(
              pageIndex: pageIndex,
              handwriting: page.handwriting,
              equations: includeExtras ? page.equations : const [],
              imageText: includeExtras ? page.imageText : const [],
            ),
          ],
        );
      case NoteTarget(:final pageIndex):
        final pageIndices = allPages
            ? List.generate(coreInfo.pages.length, (index) => index)
            : [pageIndex];
        final handwriting = await _recognize(editor.context, {
          for (final index in pageIndices) index: coreInfo.pages[index].strokes,
        });
        if (handwriting == null) return null;
        final content = NoteContent.read(
          coreInfo,
          pageIndices: pageIndices,
          handwriting: handwriting,
          includeTranscripts: includeExtras,
        );
        if (includeExtras) return content;
        return NoteContent(
          pages: [
            for (final page in content.pages)
              PageContent(
                pageIndex: page.pageIndex,
                typed: page.typed,
                handwriting: page.handwriting,
              ),
          ],
        );
    }
  }

  /// Recognizes the handwriting on each page, if this device can.
  ///
  /// Asks to download the language model if needed; without it, the
  /// handwriting is left out. Returns null if the user cancelled.
  static Future<Map<int, String>?> _recognize(
    BuildContext context,
    Map<int, List<Stroke>> strokesByPage,
  ) async {
    if (!HandwritingConversion.isAvailable) return const {};
    final languageTag = HandwritingBackend.languageTag;
    final rightToLeft = HandwritingLanguages.isRightToLeft(languageTag);
    final inks = <int, ConvertedInk>{
      for (final MapEntry(key: pageIndex, value: strokes)
          in strokesByPage.entries)
        if (strokes.isNotEmpty)
          pageIndex: InkConversion.convert(
            List.of(strokes),
            rightToLeft: rightToLeft,
          ),
    }..removeWhere((_, ink) => ink.isEmpty);
    if (inks.isEmpty) return const {};

    final recognizer = HandwritingBackend.current;
    if (!await HandwritingConversion.ensureModel(
      context,
      recognizer,
      languageTag,
    )) {
      return const {};
    }
    if (!context.mounted) return null;

    final outcome = await runWithProgress(
      context,
      message: t.handwriting.recognizing,
      cancellable: true,
      task: (onProgress) async {
        final texts = <int, String>{};
        var done = 0;
        for (final MapEntry(key: pageIndex, value: ink) in inks.entries) {
          final readings = await HandwritingConversion.recognize(
            recognizer,
            ink,
            languageTag,
          );
          texts[pageIndex] = readings
              .map((line) => line.firstOrNull ?? '')
              .where((line) => line.isNotEmpty)
              .join('\n');
          onProgress(++done / inks.length);
        }
        return texts;
      },
    );
    switch (outcome) {
      case TaskSucceeded(:final value):
        return value;
      case TaskCancelled():
        return null;
      case TaskFailed(:final error):
        log.warning('Handwriting recognition failed', error);
        if (context.mounted) {
          _showMessage(context, t.handwriting.recognitionFailed);
        }
        return const {};
    }
  }

  // ---------------------------------------------------------------------
  // Changing the note

  static String _insertLabel(EditorState editor, WritingTarget target) =>
      target is NoteTarget && !editor.coreInfo.isInfinite
      ? t.ai.result.insertOnNewPage
      : t.ai.result.insert;

  /// Inserts [markdown] as typed text: on a new page after the current
  /// one (on an infinite canvas: at the top), after the selected text, or
  /// below the selected handwriting. Each is one undo step.
  static void insertResult(
    EditorState editor,
    WritingTarget target,
    String markdown,
  ) {
    final coreInfo = editor.coreInfo;
    if (coreInfo.readOnly || !editor.mounted) return;
    switch (target) {
      case NoteTarget(:final pageIndex) when !coreInfo.isInfinite:
        final page = EditorPage(
          size: coreInfo.pages[pageIndex].size,
          quill: QuillStruct(
            controller: QuillController(
              document: Document.fromDelta(MarkdownToDelta.convert(markdown)),
              selection: const TextSelection.collapsed(offset: 0),
            ),
            focusNode: FocusNode(debugLabel: 'Quill Focus Node'),
          ),
        );
        final change = HistoricPageInsert(pageIndex: pageIndex + 1, page: page);
        editor.history.recordChange(change);
        // Applying a change is the same as undoing its reverse.
        editor.undo(change.reverse());
        editor.listenToQuillChanges(page.quill, pageIndex + 1);
      case NoteTarget():
        final controller = coreInfo.pages.first.quill.controller;
        final delta = MarkdownToDelta.convert(markdown);
        // Keep a blank line between it and the text that was there.
        if (controller.document.toPlainText().trim().isNotEmpty) {
          delta.insert('\n');
        }
        controller.replaceText(0, 0, delta, null, ignoreFocus: true);
      case TypedTarget(:final pageIndex, :final end):
        final controller = coreInfo.pages[pageIndex].quill.controller;
        final plainText = controller.document.toPlainText();
        final index = min(end, plainText.length - 1);
        final atLineStart = index == 0 || plainText[index - 1] == '\n';
        final delta = Delta();
        if (!atLineStart) delta.insert('\n');
        for (final op in MarkdownToDelta.convert(markdown).toList()) {
          delta.push(op);
        }
        controller.replaceText(index, 0, delta, null, ignoreFocus: true);
      case InkTarget(:final pageIndex, :final bounds):
        final controller = coreInfo.pages[pageIndex].quill.controller;
        final lines = MarkdownToDelta.plainText(markdown).split('\n');
        final edit = TextPlacement.plan(
          plainText: controller.document.toPlainText(),
          targetLine:
              TextPlacement.lineIndexAt(
                bounds.bottom,
                lineHeight: coreInfo.lineHeight,
              ) +
              1,
          lines: lines,
        );
        controller.replaceText(
          edit.index,
          edit.length,
          edit.text,
          null,
          ignoreFocus: true,
        );
        Select.currentSelect.unselect();
    }
    editor.autosaveAfterDelay();
  }

  /// Replaces [original], which starts at [start] in the page's text,
  /// with [replacement]: one undo step.
  ///
  /// Returns false, changing nothing, if the text there isn't [original]
  /// anymore.
  static bool replaceTypedText(
    EditorState editor, {
    required int pageIndex,
    required int start,
    required String original,
    required Object replacement,
  }) {
    if (editor.coreInfo.readOnly) return false;
    if (pageIndex < 0 || pageIndex >= editor.coreInfo.pages.length) {
      return false;
    }
    final controller = editor.coreInfo.pages[pageIndex].quill.controller;
    final plainText = controller.document.toPlainText();
    final end = start + original.length;
    if (start < 0 || end > plainText.length) return false;
    if (plainText.substring(start, end) != original) return false;
    // The editor's Quill listener records this in the undo history.
    controller.replaceText(
      start,
      original.length,
      replacement,
      null,
      ignoreFocus: true,
    );
    editor.autosaveAfterDelay();
    return true;
  }

  /// [delta] without its last newline, for text that doesn't end a line.
  /// A newline with formatting (a heading or list item) is kept.
  static Delta _withoutFinalNewline(Delta delta) {
    final ops = delta.toList();
    if (ops.isEmpty) return delta;
    final last = ops.last;
    final data = last.data;
    if (data is! String || !data.endsWith('\n') || last.attributes != null) {
      return delta;
    }
    final result = Delta();
    for (final op in ops.take(ops.length - 1)) {
      result.push(op);
    }
    if (data.length > 1) {
      result.insert(data.substring(0, data.length - 1));
    }
    return result;
  }

  // ---------------------------------------------------------------------
  // Talking to the AI assistant

  /// Sends [prompt] while showing [message]. On failure, explains what
  /// went wrong and offers to try again.
  ///
  /// Returns null if the user cancelled or gave up.
  static Future<String?> _ask(
    BuildContext context,
    AiClient client,
    AiPrompt prompt,
    String message,
  ) async {
    while (true) {
      if (!context.mounted) return null;
      final outcome = await runWithProgress(
        context,
        message: message,
        cancellable: true,
        task: (_) => client.complete(
          system: prompt.system,
          prompt: prompt.prompt,
          jsonSchema: prompt.jsonSchema,
        ),
      );
      switch (outcome) {
        case TaskSucceeded(:final value):
          return value;
        case TaskCancelled():
          return null;
        case TaskFailed(:final error):
          log.info('AI request failed: $error');
          if (!context.mounted) return null;
          if (await _showError(context, error, client.serviceName)) continue;
          return null;
      }
    }
  }

  /// A message for [error], and whether trying again might help.
  static (String, bool) errorMessage(Object error, String service) {
    final strings = t.ai.errors;
    return switch (error) {
      AiNotConfigured() => (strings.notConfigured, false),
      AiUnauthorized() => (strings.unauthorized(service: service), false),
      AiNotFound() => (strings.notFound(service: service), false),
      AiRateLimited() => (strings.rateLimited(service: service), true),
      AiUnreachable() => (strings.unreachable(service: service), true),
      AiTimeout() => (strings.timeout(service: service), true),
      AiTooLong() => (strings.tooLong(service: service), false),
      AiRefused() => (strings.refused(service: service), false),
      AiUnavailable() => (strings.unavailable(service: service), true),
      AiServerError(:final message) => (
        strings.server(service: service, message: message),
        true,
      ),
      AiBadResponse() => (strings.badResponse(service: service), true),
      _ => (strings.badResponse(service: service), true),
    };
  }

  /// Explains [error]. Returns true if the user wants to try again.
  static Future<bool> _showError(
    BuildContext context,
    Object error,
    String service,
  ) async {
    final (message, canRetry) = errorMessage(error, service);
    final settingsHelp =
        error is AiNotConfigured ||
        error is AiUnauthorized ||
        error is AiNotFound;
    final action = await showDialog<_ErrorAction>(
      context: context,
      builder: (context) => AdaptiveAlertDialog(
        title: Text(t.ai.errors.title),
        content: Text(message),
        actions: [
          CupertinoDialogAction(
            onPressed: () => Navigator.pop(context, _ErrorAction.close),
            child: Text(t.common.cancel),
          ),
          if (settingsHelp)
            CupertinoDialogAction(
              onPressed: () =>
                  Navigator.pop(context, _ErrorAction.openSettings),
              child: Text(t.ai.setup.openSettings),
            ),
          if (canRetry)
            CupertinoDialogAction(
              isDefaultAction: true,
              onPressed: () => Navigator.pop(context, _ErrorAction.retry),
              child: Text(t.ai.errors.retry),
            ),
        ],
      ),
    );
    if (action == .openSettings && context.mounted) _openSettings(context);
    return action == .retry;
  }

  /// Says that [tool] needs an AI assistant, with a way to the settings.
  static Future<void> _showSetup(BuildContext context, WritingTool tool) async {
    final strings = t.ai.setup;
    final openSettings = await showDialog<bool>(
      context: context,
      builder: (context) => AdaptiveAlertDialog(
        title: Text(strings.title),
        content: Text(
          tool == .spellCheck
              ? t.ai.spelling.unavailable
              : strings.body(tool: nameOf(tool)),
        ),
        actions: [
          CupertinoDialogAction(
            onPressed: () => Navigator.pop(context, false),
            child: Text(t.common.cancel),
          ),
          CupertinoDialogAction(
            isDefaultAction: true,
            onPressed: () => Navigator.pop(context, true),
            child: Text(strings.openSettings),
          ),
        ],
      ),
    );
    if ((openSettings ?? false) && context.mounted) _openSettings(context);
  }

  static void _openSettings(BuildContext context) =>
      context.push('${RoutePaths.prefixOfHome}/${HomePage.settingsSubpage}');

  // ---------------------------------------------------------------------
  // Offline translation

  /// Translates with [translator], downloading the language models first
  /// if the user agrees. Returns null if cancelled or failed.
  static Future<String?> _translateOffline(
    BuildContext context,
    OfflineTranslator translator,
    String text, {
    required TranslationLanguage from,
    required TranslationLanguage to,
  }) async {
    if (from.code == to.code) return text;
    final List<TranslationLanguage> missing;
    try {
      missing = [
        for (final language in {from, to})
          if (!await translator.isModelDownloaded(language.code)) language,
      ];
    } on OfflineTranslationException catch (e) {
      log.warning('Failed to check translation models', e);
      if (context.mounted) _showMessage(context, t.ai.errors.translationFailed);
      return null;
    }
    if (!context.mounted) return null;

    if (missing.isNotEmpty) {
      final confirmed = await WritingToolsSheets.confirmModelDownload(
        context,
        languages: missing,
        sizeMb: translator.approximateModelSizeMb,
      );
      if (!confirmed || !context.mounted) return null;
      final download = await runWithProgress(
        context,
        message: t.ai.offlineModels.downloading,
        cancellable: true,
        task: (onProgress) async {
          for (final language in missing) {
            await translator.downloadModel(language.code);
          }
        },
      );
      if (!context.mounted) return null;
      switch (download) {
        case TaskSucceeded():
          break;
        case TaskCancelled():
          return null;
        case TaskFailed(:final error):
          log.warning('Failed to download translation models', error);
          _showMessage(context, t.ai.offlineModels.failed);
          return null;
      }
    }

    final outcome = await runWithProgress(
      context,
      message: t.ai.working.translate,
      cancellable: true,
      task: (_) => translator.translate(text, from: from.code, to: to.code),
    );
    switch (outcome) {
      case TaskSucceeded(:final value):
        return value;
      case TaskCancelled():
        return null;
      case TaskFailed(:final error):
        log.warning('Offline translation failed', error);
        if (context.mounted) {
          _showMessage(context, t.ai.errors.translationFailed);
        }
        return null;
    }
  }

  // ---------------------------------------------------------------------
  // Helpers

  static String _emptyMessage(WritingTarget target) => switch (target) {
    NoteTarget() => t.ai.empty.note,
    TypedTarget() || InkTarget() => t.ai.empty.selection,
  };

  static void _showMessage(BuildContext context, String message) =>
      ScaffoldMessenger.maybeOf(context)
          ?.showSnackBar(SnackBar(content: Text(message)));

  /// A [Locale] for a tag like `en-US` or `zh-Hani-CN`.
  static Locale _localeOf(String tag) {
    final parts = tag.split('-');
    String? script, country;
    for (final part in parts.skip(1)) {
      if (part.length == 4) {
        script = part;
      } else {
        country = part;
      }
    }
    return Locale.fromSubtags(
      languageCode: parts.first,
      scriptCode: script,
      countryCode: country,
    );
  }
}

enum _ErrorAction { close, openSettings, retry }

/// Applies spelling fixes to a page's text, keeping track of how earlier
/// fixes moved the text after them.
class _TypedFixer {
  new(this.editor, {required this.pageIndex});

  final EditorState editor;
  final int pageIndex;

  /// Each applied fix: where it was, and how much longer the text got.
  final _edits = <(int, int)>[];

  bool fix(SpellingIssue issue, String replacement) {
    var start = issue.start;
    for (final (position, lengthChange) in _edits) {
      if (position < issue.start) start += lengthChange;
    }
    final applied = WritingTools.replaceTypedText(
      editor,
      pageIndex: pageIndex,
      start: start,
      original: issue.word,
      replacement: replacement,
    );
    if (applied) {
      _edits.add((issue.start, replacement.length - issue.word.length));
    }
    return applied;
  }
}

/// The writing tools menu in the editor's app bar.
class WritingToolsButton extends StatefulWidget {
  const new({super.key, required this.editor});

  final EditorState editor;

  @override
  State<WritingToolsButton> createState() => _WritingToolsButtonState();
}

class _WritingToolsButtonState extends State<WritingToolsButton> {
  /// What the tools work on, decided when the menu opens,
  /// before opening it can change the text selection.
  WritingTarget? _target;

  @override
  Widget build(BuildContext context) {
    final readOnly = widget.editor.coreInfo.readOnly;
    return PopupMenuButton<WritingTool>(
      icon: const Icon(Icons.auto_awesome),
      tooltip: t.ai.tools,
      onOpened: () => _target = WritingTools.targetFor(widget.editor),
      onSelected: (tool) {
        final target = _target ?? WritingTools.targetFor(widget.editor);
        WritingTools.run(widget.editor, tool, target);
      },
      itemBuilder: (context) => [
        for (final tool in WritingTool.values)
          PopupMenuItem(
            value: tool,
            enabled: !(readOnly && tool == .format),
            child: ListTile(
              leading: Icon(WritingTools.iconOf(tool)),
              title: Text(WritingTools.nameOf(tool)),
              contentPadding: .zero,
            ),
          ),
      ],
    );
  }
}
