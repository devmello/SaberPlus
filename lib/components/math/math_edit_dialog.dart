import 'dart:async';
import 'dart:math';

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:saber/components/math/math_typesetter.dart';
import 'package:saber/components/theming/adaptive_alert_dialog.dart';
import 'package:saber/data/math/latex_completions.dart';
import 'package:saber/data/math/math_recognizer.dart';
import 'package:saber/i18n/strings.g.dart';

/// Lets the user check and fix LaTeX before it's placed on the page,
/// with a live preview.
///
/// Pops with the LaTeX to use, or null if cancelled.
class MathEditDialog extends StatefulWidget {
  const new({
    super.key,
    required this.initialLatex,
    this.tokens = const [],
    this.handwriting,
    this.onRetry,
    required this.confirmLabel,
  });

  final String initialLatex;

  /// The recognizer's tokens in [initialLatex]: uncertain ones are
  /// underlined, with their alternatives offered as one-tap fixes.
  final List<MathToken> tokens;

  /// The handwriting that was recognized, shown for comparison.
  final Uint8List? handwriting;

  /// Recognizes the handwriting again, or returns null if it failed
  /// (the callback reports the error itself).
  final Future<MathRecognition?> Function()? onRetry;

  /// e.g. "Insert" or "Save".
  final String confirmLabel;

  static const previewDebounce = Duration(milliseconds: 150);

  @override
  State<MathEditDialog> createState() => _MathEditDialogState();
}

class _MathEditDialogState extends State<MathEditDialog> {
  late final controller = UncertainLatexController(
    text: widget.initialLatex,
    flags: UncertainLatexController.uncertain(widget.tokens),
  );
  final focusNode = FocusNode();
  late var previewLatex = widget.initialLatex.trim();
  late String? error = _validate(previewLatex);
  Timer? debounce;
  var retrying = false;

  static String? _validate(String latex) =>
      latex.isEmpty ? null : MathTypesetter.validate(latex);

  bool get canConfirm => previewLatex.isNotEmpty && error == null && !retrying;

  void onChanged(String text) {
    debounce?.cancel();
    debounce = Timer(MathEditDialog.previewDebounce, updatePreview);
  }

  void updatePreview() {
    if (!mounted) return;
    final latex = controller.text.trim();
    setState(() {
      previewLatex = latex;
      error = _validate(latex);
    });
  }

  Future<void> retry() async {
    setState(() => retrying = true);
    final recognition = await widget.onRetry!();
    if (!mounted) return;
    setState(() => retrying = false);
    if (recognition == null) return;
    controller.reset(
      recognition.latex,
      UncertainLatexController.uncertain(recognition.tokens),
    );
    debounce?.cancel();
    updatePreview();
  }

  void complete(String template) {
    final completed = LatexCompletions.apply(
      controller.text,
      controller.selection.baseOffset,
      template,
    );
    controller.value = TextEditingValue(
      text: completed.text,
      selection: .collapsed(offset: completed.cursor),
    );
    focusNode.requestFocus();
    onChanged(completed.text);
  }

  void fix(MathToken flag, String alternative) {
    controller.fix(flag, alternative);
    debounce?.cancel();
    updatePreview();
  }

  void copy() {
    Clipboard.setData(ClipboardData(text: controller.text.trim()));
    ScaffoldMessenger.maybeOf(context)
        ?.showSnackBar(SnackBar(content: Text(t.math.editor.copied)));
  }

  void confirm() {
    debounce?.cancel();
    updatePreview();
    if (!canConfirm) return;
    Navigator.of(context).pop(previewLatex);
  }

  @override
  void dispose() {
    debounce?.cancel();
    controller.dispose();
    focusNode.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = ColorScheme.of(context);
    final textTheme = TextTheme.of(context);

    final Widget preview;
    if (retrying) {
      preview = const CircularProgressIndicator.adaptive();
    } else if (previewLatex.isEmpty) {
      preview = Text(t.math.editor.empty, style: textTheme.bodyMedium);
    } else if (error != null) {
      preview = Text(
        '${t.math.editor.invalid}\n$error',
        style: textTheme.bodySmall?.copyWith(color: colorScheme.error),
        textAlign: .center,
      );
    } else {
      preview = FittedBox(
        fit: .scaleDown,
        child: MathTypesetter(
          latex: previewLatex,
          color: colorScheme.onSurface,
          fontSize: 28,
        ),
      );
    }

    return AdaptiveAlertDialog(
      title: Text(t.math.editor.title),
      content: SizedBox(
        width: 480,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: .min,
            crossAxisAlignment: .stretch,
            children: [
              if (widget.handwriting != null) ...[
                Text(t.math.editor.handwriting, style: textTheme.labelMedium),
                const SizedBox(height: 4),
                ConstrainedBox(
                  constraints: const BoxConstraints(maxHeight: 96),
                  child: Image.memory(
                    widget.handwriting!,
                    fit: .contain,
                    semanticLabel: t.math.editor.handwriting,
                  ),
                ),
                const SizedBox(height: 12),
              ],
              TextField(
                controller: controller,
                focusNode: focusNode,
                onChanged: onChanged,
                onSubmitted: (_) => confirm(),
                enabled: !retrying,
                autofocus: widget.initialLatex.isEmpty,
                minLines: 1,
                maxLines: 5,
                autocorrect: false,
                enableSuggestions: false,
                keyboardType: .multiline,
                style: const TextStyle(fontFamily: 'FiraMono', fontSize: 14),
                decoration: InputDecoration(
                  labelText: t.math.editor.latex,
                  border: const OutlineInputBorder(),
                ),
              ),
              ListenableBuilder(
                listenable: controller,
                builder: (context, _) {
                  final selection = controller.selection;
                  final suggestions = selection.isCollapsed && !retrying
                      ? LatexCompletions.suggest(
                          controller.text,
                          selection.baseOffset,
                        )
                      : const <String>[];
                  return suggestions.isEmpty
                      ? const SizedBox.shrink()
                      : _Suggestions(
                          suggestions: suggestions,
                          onSelected: complete,
                        );
                },
              ),
              ListenableBuilder(
                listenable: controller,
                builder: (context, _) => controller.flags.isEmpty
                    ? const SizedBox.shrink()
                    : _Fixes(controller: controller, onFix: fix),
              ),
              const SizedBox(height: 12),
              Text(t.math.editor.preview, style: textTheme.labelMedium),
              const SizedBox(height: 4),
              Container(
                constraints: const BoxConstraints(minHeight: 72),
                padding: const .all(8),
                decoration: BoxDecoration(
                  border: Border.all(color: colorScheme.outlineVariant),
                  borderRadius: const .all(.circular(8)),
                ),
                alignment: .center,
                child: preview,
              ),
            ],
          ),
        ),
      ),
      actions: [
        if (widget.onRetry != null)
          CupertinoDialogAction(
            onPressed: retrying ? null : retry,
            child: Text(t.math.actions.retry),
          ),
        CupertinoDialogAction(
          onPressed: copy,
          child: Text(t.math.actions.copyLatex),
        ),
        CupertinoDialogAction(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(t.common.cancel),
        ),
        CupertinoDialogAction(
          isDefaultAction: true,
          onPressed: canConfirm ? confirm : null,
          child: Text(widget.confirmLabel),
        ),
      ],
    );
  }
}

/// Completions for the LaTeX command being typed (see [LatexCompletions]).
class _Suggestions extends StatefulWidget {
  const new({required this.suggestions, required this.onSelected});

  final List<String> suggestions;
  final ValueChanged<String> onSelected;

  @override
  State<_Suggestions> createState() => _SuggestionsState();
}

class _SuggestionsState extends State<_Suggestions> {
  @override
  void initState() {
    super.initState();
    // With the keyboard open the dialog is short: scroll the
    // suggestions into view below the text field.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      Scrollable.ensureVisible(
        context,
        alignmentPolicy: .keepVisibleAtEnd,
        duration: const Duration(milliseconds: 100),
      );
    });
  }

  @override
  Widget build(BuildContext context) {
    // Taps here count as taps in the text field, so it keeps focus.
    return TextFieldTapRegion(
      child: Padding(
        padding: const .only(top: 8),
        child: SingleChildScrollView(
          scrollDirection: .horizontal,
          child: Row(
            spacing: 4,
            children: [
              for (final template in widget.suggestions)
                ActionChip(
                  label: Text(
                    LatexCompletions.labelOf(template),
                    style: _Fixes._mono,
                  ),
                  onPressed: () => widget.onSelected(template),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

/// One-tap fixes for the symbols the recognizer wasn't sure about.
class _Fixes extends StatelessWidget {
  const new({required this.controller, required this.onFix});

  final UncertainLatexController controller;
  final void Function(MathToken flag, String alternative) onFix;

  static const _mono = TextStyle(fontFamily: 'FiraMono', fontSize: 14);

  @override
  Widget build(BuildContext context) {
    final text = controller.text;
    return Padding(
      padding: const .only(top: 8),
      child: Column(
        crossAxisAlignment: .stretch,
        children: [
          Text(t.math.editor.check, style: TextTheme.of(context).labelMedium),
          const SizedBox(height: 4),
          Wrap(
            spacing: 16,
            runSpacing: 4,
            children: [
              for (final flag in controller.flags)
                Row(
                  mainAxisSize: .min,
                  spacing: 4,
                  children: [
                    Text(
                      '${text.substring(flag.start, flag.end)} →',
                      style: _mono,
                    ),
                    for (final alternative in flag.alternatives.take(3))
                      ActionChip(
                        label: Text(alternative.latex, style: _mono),
                        tooltip: '${(alternative.confidence * 100).round()}%',
                        onPressed: () => onFix(flag, alternative.latex),
                      ),
                  ],
                ),
            ],
          ),
        ],
      ),
    );
  }
}

/// A LaTeX field that underlines the symbols the recognizer wasn't sure
/// about ([flags]) and keeps them in place while the text is edited.
class UncertainLatexController extends TextEditingController {
  new({super.text, this.flags = const []});

  /// Symbols less likely than this are flagged.
  static const flagBelow = 0.8;

  /// The tokens worth flagging: unsure, with something to offer instead.
  static List<MathToken> uncertain(List<MathToken> tokens) => [
    for (final token in tokens)
      if (token.confidence < flagBelow && token.alternatives.isNotEmpty) token,
  ];

  List<MathToken> flags;

  @override
  set value(TextEditingValue newValue) {
    if (newValue.text != text) flags = remap(flags, text, newValue.text);
    super.value = newValue;
  }

  void reset(String text, List<MathToken> flags) {
    this.flags = const [];
    value = TextEditingValue(
      text: text,
      selection: .collapsed(offset: text.length),
    );
    this.flags = flags;
    notifyListeners();
  }

  /// Replaces [flag]'s symbol with [alternative], adding a space where a
  /// command would otherwise run into a letter (`a\times b`).
  void fix(MathToken flag, String alternative) {
    final before = text.substring(0, flag.start);
    final after = text.substring(flag.end);
    var replacement = alternative;
    if (_endsWithCommand.hasMatch(before) &&
        _startsWithLetter.hasMatch(replacement)) {
      replacement = ' $replacement';
    }
    if (_endsWithCommand.hasMatch(replacement) &&
        _startsWithLetter.hasMatch(after)) {
      replacement = '$replacement ';
    }
    value = TextEditingValue(
      text: before + replacement + after,
      selection: .collapsed(offset: before.length + replacement.length),
    );
  }

  static final _endsWithCommand = RegExp(r'\\[a-zA-Z]+$');
  static final _startsWithLetter = RegExp('^[a-zA-Z]');

  /// Moves [tokens] from [before] to [after], dropping any that the
  /// edit touched.
  @visibleForTesting
  static List<MathToken> remap(
    List<MathToken> tokens,
    String before,
    String after,
  ) {
    final shortest = min(before.length, after.length);
    var prefix = 0;
    while (prefix < shortest &&
        before.codeUnitAt(prefix) == after.codeUnitAt(prefix)) {
      prefix++;
    }
    var suffix = 0;
    while (suffix < shortest - prefix &&
        before.codeUnitAt(before.length - 1 - suffix) ==
            after.codeUnitAt(after.length - 1 - suffix)) {
      suffix++;
    }
    final changedEnd = before.length - suffix;
    final delta = after.length - before.length;
    return [
      for (final token in tokens)
        if (token.end <= prefix)
          token
        else if (token.start >= changedEnd)
          token.shifted(delta),
    ];
  }

  @override
  TextSpan buildTextSpan({
    required BuildContext context,
    TextStyle? style,
    required bool withComposing,
  }) {
    final visible = [
      for (final flag in flags)
        if (flag.end <= text.length) flag,
    ]..sort((a, b) => a.start.compareTo(b.start));
    if (visible.isEmpty || (withComposing && value.isComposingRangeValid)) {
      return super.buildTextSpan(
        context: context,
        style: style,
        withComposing: withComposing,
      );
    }
    final colorScheme = ColorScheme.of(context);
    final flagged = TextStyle(
      decoration: TextDecoration.underline,
      decorationStyle: TextDecorationStyle.wavy,
      decorationColor: colorScheme.error,
      backgroundColor: colorScheme.errorContainer,
    );
    final children = <TextSpan>[];
    var i = 0;
    for (final flag in visible) {
      if (flag.start < i) continue;
      if (flag.start > i)
        children.add(TextSpan(text: text.substring(i, flag.start)));
      children.add(
        TextSpan(text: text.substring(flag.start, flag.end), style: flagged),
      );
      i = flag.end;
    }
    if (i < text.length) children.add(TextSpan(text: text.substring(i)));
    return TextSpan(style: style, children: children);
  }
}
