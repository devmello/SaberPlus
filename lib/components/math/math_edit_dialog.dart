import 'dart:async';

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:saber/components/math/math_typesetter.dart';
import 'package:saber/components/theming/adaptive_alert_dialog.dart';
import 'package:saber/i18n/strings.g.dart';

/// Lets the user check and fix LaTeX before it's placed on the page,
/// with a live preview.
///
/// Pops with the LaTeX to use, or null if cancelled.
class MathEditDialog extends StatefulWidget {
  const new({
    super.key,
    required this.initialLatex,
    this.handwriting,
    this.onRetry,
    required this.confirmLabel,
  });

  final String initialLatex;

  /// The handwriting that was recognized, shown for comparison.
  final Uint8List? handwriting;

  /// Recognizes the handwriting again and returns the new LaTeX,
  /// or null if it failed (the callback reports the error itself).
  final Future<String?> Function()? onRetry;

  /// e.g. "Insert" or "Save".
  final String confirmLabel;

  static const previewDebounce = Duration(milliseconds: 150);

  @override
  State<MathEditDialog> createState() => _MathEditDialogState();
}

class _MathEditDialogState extends State<MathEditDialog> {
  late final controller = TextEditingController(text: widget.initialLatex);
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
    final latex = await widget.onRetry!();
    if (!mounted) return;
    setState(() => retrying = false);
    if (latex == null) return;
    controller.text = latex;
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
