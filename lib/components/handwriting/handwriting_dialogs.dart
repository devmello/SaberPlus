import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:saber/components/theming/adaptive_alert_dialog.dart';
import 'package:saber/i18n/strings.g.dart';

/// How a task run by [runWithProgress] ended.
sealed class TaskOutcome<T> {
  const new();
}

class const TaskSucceeded<T>(final T value) extends TaskOutcome<T>;

class const TaskFailed<T>(final Object error) extends TaskOutcome<T>;

class const TaskCancelled<T>() extends TaskOutcome<T>;

/// What the user chose in [showConversionResultDialog].
class const ConversionChoice({
  required final String text,
  required final bool removeHandwriting,
});

/// Asks whether to download the language model.
Future<bool> showModelDownloadPrompt(
  BuildContext context, {
  required String languageName,
  required int? sizeMb,
}) async {
  final strings = t.handwriting.download;
  final confirmed = await showDialog<bool>(
    context: context,
    builder: (context) => AdaptiveAlertDialog(
      title: Text(strings.title),
      content: Text(
        sizeMb == null
            ? strings.bodyUnknownSize(language: languageName)
            : strings.body(language: languageName, size: sizeMb),
      ),
      actions: [
        CupertinoDialogAction(
          onPressed: () => Navigator.pop(context, false),
          child: Text(t.common.cancel),
        ),
        CupertinoDialogAction(
          isDefaultAction: true,
          onPressed: () => Navigator.pop(context, true),
          child: Text(strings.confirm),
        ),
      ],
    ),
  );
  return confirmed ?? false;
}

/// Shows [message] and an error, and asks whether to try again.
Future<bool> showRetryDialog(BuildContext context, String message) async {
  final retry = await showDialog<bool>(
    context: context,
    builder: (context) => AdaptiveAlertDialog(
      title: Text(message),
      content: const SizedBox.shrink(),
      actions: [
        CupertinoDialogAction(
          onPressed: () => Navigator.pop(context, false),
          child: Text(t.common.cancel),
        ),
        CupertinoDialogAction(
          isDefaultAction: true,
          onPressed: () => Navigator.pop(context, true),
          child: Text(t.handwriting.retry),
        ),
      ],
    ),
  );
  return retry ?? false;
}

/// Runs [task] while showing a dialog with [message] and a progress bar.
///
/// The task can report progress between 0 and 1, or null if unknown.
/// If [cancellable], the user can close the dialog; the task keeps running
/// but its result is ignored.
Future<TaskOutcome<T>> runWithProgress<T>(
  BuildContext context, {
  required String message,
  required Future<T> Function(ValueChanged<double?> onProgress) task,
  bool cancellable = false,
}) async {
  final outcome = await showDialog<TaskOutcome<T>>(
    context: context,
    barrierDismissible: false,
    builder: (context) => _ProgressDialog<T>(
      message: message,
      task: task,
      cancellable: cancellable,
    ),
  );
  return outcome ?? TaskCancelled<T>();
}

class _ProgressDialog<T> extends StatefulWidget {
  const new({
    super.key,
    required this.message,
    required this.task,
    required this.cancellable,
  });

  final String message;
  final Future<T> Function(ValueChanged<double?> onProgress) task;
  final bool cancellable;

  @override
  State<_ProgressDialog<T>> createState() => _ProgressDialogState<T>();
}

class _ProgressDialogState<T> extends State<_ProgressDialog<T>> {
  double? _progress;

  @override
  void initState() {
    super.initState();
    _run();
  }

  Future<void> _run() async {
    TaskOutcome<T> outcome;
    try {
      final value = await widget.task((progress) {
        if (mounted) setState(() => _progress = progress);
      });
      outcome = TaskSucceeded(value);
    } catch (e) {
      outcome = TaskFailed(e);
    }
    if (mounted) Navigator.pop(context, outcome);
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: false,
      child: AdaptiveAlertDialog(
        title: Text(widget.message),
        content: Padding(
          padding: const .only(top: 16),
          child: LinearProgressIndicator(value: _progress),
        ),
        actions: [
          if (widget.cancellable)
            CupertinoDialogAction(
              onPressed: () => Navigator.pop(context, TaskCancelled<T>()),
              child: Text(t.common.cancel),
            ),
        ],
      ),
    );
  }
}

/// Shows the recognized [text] so the user can fix it before inserting.
///
/// [alternatives] are other readings the user can pick instead.
Future<ConversionChoice?> showConversionResultDialog(
  BuildContext context, {
  required String text,
  required List<String> alternatives,
  required bool removeHandwriting,
}) => showDialog<ConversionChoice>(
  context: context,
  builder: (context) => _ConversionResultDialog(
    text: text,
    alternatives: alternatives,
    removeHandwriting: removeHandwriting,
  ),
);

class _ConversionResultDialog extends StatefulWidget {
  const new({
    required this.text,
    required this.alternatives,
    required this.removeHandwriting,
  });

  final String text;
  final List<String> alternatives;
  final bool removeHandwriting;

  @override
  State<_ConversionResultDialog> createState() =>
      _ConversionResultDialogState();
}

class _ConversionResultDialogState extends State<_ConversionResultDialog> {
  late final _controller = TextEditingController(text: widget.text);
  late var _removeHandwriting = widget.removeHandwriting;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final strings = t.handwriting.result;
    return AdaptiveAlertDialog(
      title: Text(strings.title),
      content: SizedBox(
        width: 400,
        child: Column(
          mainAxisSize: .min,
          crossAxisAlignment: .stretch,
          children: [
            TextField(
              controller: _controller,
              minLines: 1,
              maxLines: 8,
              keyboardType: TextInputType.multiline,
            ),
            if (widget.alternatives.length > 1) ...[
              const SizedBox(height: 16),
              Text(strings.alternatives),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final alternative in widget.alternatives)
                    ActionChip(
                      label: Text(alternative),
                      onPressed: () => _controller.text = alternative,
                    ),
                ],
              ),
            ],
            const SizedBox(height: 8),
            CheckboxListTile(
              value: _removeHandwriting,
              onChanged: (value) =>
                  setState(() => _removeHandwriting = value ?? false),
              title: Text(strings.removeHandwriting),
              controlAffinity: .leading,
              contentPadding: .zero,
            ),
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
            ConversionChoice(
              text: _controller.text,
              removeHandwriting: _removeHandwriting,
            ),
          ),
          child: Text(strings.insert),
        ),
      ],
    );
  }
}
