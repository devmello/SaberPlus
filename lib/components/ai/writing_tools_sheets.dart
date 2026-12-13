import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_quill/flutter_quill.dart';
import 'package:flutter_quill/quill_delta.dart';
import 'package:material_ui/material_ui.dart';
import 'package:saber/components/theming/adaptive_alert_dialog.dart';
import 'package:saber/data/ai/markdown_to_delta.dart';
import 'package:saber/data/ai/spell_check.dart';
import 'package:saber/data/ai/translation_languages.dart';
import 'package:saber/i18n/strings.g.dart';

/// The bottom sheets and dialogs of the writing tools.
abstract final class WritingToolsSheets {
  static Future<T?> _showSheet<T>(
    BuildContext context,
    WidgetBuilder builder,
  ) => showModalBottomSheet<T>(
    context: context,
    builder: builder,
    isScrollControlled: true,
    showDragHandle: true,
    constraints: const BoxConstraints(maxWidth: 600),
  );

  /// Shows a summary or translation, with Copy and (if [onInsert] isn't
  /// null) Insert.
  static Future<void> showResult(
    BuildContext context, {
    required String title,
    required String markdown,
    String? notice,
    String? insertLabel,
    VoidCallback? onInsert,
  }) => _showSheet<void>(
    context,
    (context) => _SheetScaffold(
      title: title,
      notice: notice,
      body: _DeltaPreview(MarkdownToDelta.convert(markdown)),
      actions: [
        TextButton.icon(
          onPressed: () async {
            await Clipboard.setData(ClipboardData(text: markdown.trim()));
            if (!context.mounted) return;
            ScaffoldMessenger.maybeOf(context)
                ?.showSnackBar(SnackBar(content: Text(t.ai.result.copied)));
          },
          icon: const Icon(Icons.copy),
          label: Text(t.ai.result.copy),
        ),
        if (onInsert != null)
          FilledButton.icon(
            onPressed: () {
              Navigator.pop(context);
              onInsert();
            },
            icon: const Icon(Icons.add),
            label: Text(insertLabel ?? t.ai.result.insert),
          ),
      ],
    ),
  );

  /// Shows the formatted text. Returns true if the user chose to apply it.
  static Future<bool> showFormatPreview(
    BuildContext context, {
    required Delta delta,
  }) async {
    final apply = await _showSheet<bool>(
      context,
      (context) => _SheetScaffold(
        title: t.ai.result.formatted,
        notice: t.ai.result.formatHint,
        body: _DeltaPreview(delta),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: Text(t.common.cancel),
          ),
          FilledButton.icon(
            onPressed: () => Navigator.pop(context, true),
            icon: const Icon(Icons.check),
            label: Text(t.ai.result.apply),
          ),
        ],
      ),
    );
    return apply ?? false;
  }

  /// Lists spelling mistakes. Typed ones can be fixed with [onFix], which
  /// returns whether the fix was applied. Handwriting is only shown.
  static Future<void> showSpelling(
    BuildContext context, {
    required List<SpellingIssue> typed,
    required List<SpellingIssue> handwriting,
    required bool Function(SpellingIssue issue, String replacement)? onFix,
  }) => _showSheet<void>(
    context,
    (context) =>
        _SpellingSheet(typed: typed, handwriting: handwriting, onFix: onFix),
  );

  /// Asks which language to translate into, and from (offline only,
  /// since ML Kit needs to know).
  static Future<TranslationChoice?> showTranslateDialog(
    BuildContext context, {
    required bool offline,
    required TranslationLanguage from,
    required TranslationLanguage to,
  }) => showDialog<TranslationChoice>(
    context: context,
    builder: (context) =>
        _TranslateDialog(offline: offline, from: from, to: to),
  );

  /// Asks whether to download the offline translation models for
  /// [languages].
  static Future<bool> confirmModelDownload(
    BuildContext context, {
    required List<TranslationLanguage> languages,
    required int sizeMb,
  }) async {
    final strings = t.ai.offlineModels;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AdaptiveAlertDialog(
        title: Text(strings.title),
        content: Text(
          strings.body(
            languages: languages.map((l) => l.nativeName).join(', '),
            size: sizeMb,
          ),
        ),
        actions: [
          CupertinoDialogAction(
            onPressed: () => Navigator.pop(context, false),
            child: Text(t.common.cancel),
          ),
          CupertinoDialogAction(
            isDefaultAction: true,
            onPressed: () => Navigator.pop(context, true),
            child: Text(strings.download),
          ),
        ],
      ),
    );
    return confirmed ?? false;
  }
}

/// The languages chosen in the translate dialog.
/// [from] is only set when translating offline.
class const TranslationChoice({
  required final TranslationLanguage? from,
  required final TranslationLanguage to,
});

class _SheetScaffold extends StatelessWidget {
  const new({
    required this.title,
    required this.body,
    required this.actions,
    this.notice,
  });

  final String title;
  final String? notice;
  final Widget body;
  final List<Widget> actions;

  @override
  Widget build(BuildContext context) {
    final textTheme = TextTheme.of(context);
    return SafeArea(
      child: Padding(
        padding: const .fromLTRB(24, 0, 24, 16),
        child: Column(
          mainAxisSize: .min,
          crossAxisAlignment: .stretch,
          children: [
            Text(title, style: textTheme.titleLarge),
            if (notice != null) ...[
              const SizedBox(height: 8),
              Text(notice!, style: textTheme.bodySmall),
            ],
            const SizedBox(height: 12),
            ConstrainedBox(
              constraints: BoxConstraints(
                maxHeight: MediaQuery.sizeOf(context).height * 0.6,
              ),
              child: SingleChildScrollView(child: body),
            ),
            const SizedBox(height: 16),
            Wrap(alignment: .end, spacing: 8, runSpacing: 8, children: actions),
          ],
        ),
      ),
    );
  }
}

/// Shows rich text as it will look in the note.
class _DeltaPreview extends StatefulWidget {
  const new(this.delta);

  final Delta delta;

  @override
  State<_DeltaPreview> createState() => _DeltaPreviewState();
}

class _DeltaPreviewState extends State<_DeltaPreview> {
  late final _controller = QuillController(
    document: Document.fromDelta(widget.delta),
    selection: const TextSelection.collapsed(offset: 0),
    readOnly: true,
  );
  final _focusNode = FocusNode(debugLabel: 'WritingToolsPreview');
  final _scrollController = ScrollController();

  @override
  void dispose() {
    _controller.dispose();
    _focusNode.dispose();
    _scrollController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return QuillEditor(
      controller: _controller,
      focusNode: _focusNode,
      scrollController: _scrollController,
      config: const QuillEditorConfig(
        scrollable: false,
        showCursor: false,
        enableInteractiveSelection: true,
      ),
    );
  }
}

class _SpellingSheet extends StatefulWidget {
  const new({
    required this.typed,
    required this.handwriting,
    required this.onFix,
  });

  final List<SpellingIssue> typed;
  final List<SpellingIssue> handwriting;
  final bool Function(SpellingIssue issue, String replacement)? onFix;

  @override
  State<_SpellingSheet> createState() => _SpellingSheetState();
}

class _SpellingSheetState extends State<_SpellingSheet> {
  /// The typed issues that were fixed, with their replacement.
  final _fixed = <SpellingIssue, String>{};

  void _fix(SpellingIssue issue, String replacement) {
    final onFix = widget.onFix;
    if (onFix == null) return;
    if (onFix(issue, replacement)) {
      setState(() => _fixed[issue] = replacement);
    } else {
      ScaffoldMessenger.maybeOf(context)
          ?.showSnackBar(SnackBar(content: Text(t.ai.spelling.changed)));
    }
  }

  @override
  Widget build(BuildContext context) {
    final strings = t.ai.spelling;
    final textTheme = TextTheme.of(context);
    final colorScheme = ColorScheme.of(context);
    final showHeadings =
        widget.typed.isNotEmpty && widget.handwriting.isNotEmpty;

    Widget issueTile(SpellingIssue issue, {required bool fixable}) {
      final fixedWith = _fixed[issue];
      return Padding(
        padding: const .symmetric(vertical: 6),
        child: Row(
          crossAxisAlignment: .start,
          children: [
            SizedBox(
              width: 140,
              child: Padding(
                padding: const .only(top: 8),
                child: Text(
                  issue.word,
                  style: TextStyle(
                    decoration: TextDecoration.underline,
                    decorationStyle: TextDecorationStyle.wavy,
                    decorationColor: colorScheme.error,
                  ),
                ),
              ),
            ),
            Expanded(
              child: fixedWith != null
                  ? Padding(
                      padding: const .only(top: 8),
                      child: Text('${strings.fixed}: $fixedWith'),
                    )
                  : issue.suggestions.isEmpty
                  ? Padding(
                      padding: const .only(top: 8),
                      child: Text(
                        strings.noSuggestions,
                        style: textTheme.bodySmall,
                      ),
                    )
                  : Wrap(
                      spacing: 8,
                      runSpacing: 4,
                      children: [
                        for (final suggestion in issue.suggestions.take(4))
                          if (fixable && widget.onFix != null)
                            ActionChip(
                              label: Text(suggestion),
                              onPressed: () => _fix(issue, suggestion),
                            )
                          else
                            Chip(label: Text(suggestion)),
                      ],
                    ),
            ),
          ],
        ),
      );
    }

    return _SheetScaffold(
      title: strings.title,
      notice: widget.handwriting.isNotEmpty ? strings.handwritingHint : null,
      body: Column(
        crossAxisAlignment: .stretch,
        children: [
          if (widget.typed.isNotEmpty) ...[
            if (showHeadings) Text(strings.typed, style: textTheme.titleSmall),
            for (final issue in widget.typed) issueTile(issue, fixable: true),
          ],
          if (widget.handwriting.isNotEmpty) ...[
            if (showHeadings) ...[
              const SizedBox(height: 12),
              Text(strings.handwriting, style: textTheme.titleSmall),
            ],
            for (final issue in widget.handwriting)
              issueTile(issue, fixable: false),
          ],
        ],
      ),
      actions: [
        FilledButton(
          onPressed: () => Navigator.pop(context),
          child: Text(t.common.done),
        ),
      ],
    );
  }
}

class _TranslateDialog extends StatefulWidget {
  const new({required this.offline, required this.from, required this.to});

  final bool offline;
  final TranslationLanguage from;
  final TranslationLanguage to;

  @override
  State<_TranslateDialog> createState() => _TranslateDialogState();
}

class _TranslateDialogState extends State<_TranslateDialog> {
  late var _from = widget.from;
  late var _to = widget.to;

  Widget _picker({
    required String label,
    required TranslationLanguage value,
    required ValueChanged<TranslationLanguage> onChanged,
  }) => DropdownButtonFormField<String>(
    initialValue: value.code,
    isExpanded: true,
    decoration: InputDecoration(labelText: label),
    items: [
      for (final language in TranslationLanguages.all)
        DropdownMenuItem(
          value: language.code,
          child: Text(language.nativeName),
        ),
    ],
    onChanged: (code) {
      if (code == null) return;
      onChanged(TranslationLanguages.byCode(code)!);
    },
  );

  @override
  Widget build(BuildContext context) {
    final strings = t.ai.translateDialog;
    return AdaptiveAlertDialog(
      title: Text(strings.title),
      content: SizedBox(
        width: 320,
        child: Column(
          mainAxisSize: .min,
          crossAxisAlignment: .stretch,
          children: [
            if (widget.offline) ...[
              _picker(
                label: strings.from,
                value: _from,
                onChanged: (language) => setState(() => _from = language),
              ),
              const SizedBox(height: 8),
            ],
            _picker(
              label: strings.to,
              value: _to,
              onChanged: (language) => setState(() => _to = language),
            ),
            if (widget.offline) ...[
              const SizedBox(height: 12),
              Text(strings.offline, style: TextTheme.of(context).bodySmall),
            ],
          ],
        ),
      ),
      actions: [
        CupertinoDialogAction(
          onPressed: () => Navigator.pop(context),
          child: Text(t.common.cancel),
        ),
        CupertinoDialogAction(
          isDefaultAction: true,
          onPressed: () => Navigator.pop(
            context,
            TranslationChoice(from: widget.offline ? _from : null, to: _to),
          ),
          child: Text(strings.translate),
        ),
      ],
    );
  }
}
