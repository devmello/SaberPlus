import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:saber/components/theming/adaptive_alert_dialog.dart';
import 'package:saber/data/tags/note_tags.dart';
import 'package:saber/data/tags/tag_index.dart';
import 'package:saber/i18n/strings.g.dart';

/// Lets the user type a new tag or pick one they've used before.
/// Returns the tag, or null if cancelled.
///
/// Tags in [current] (the note's tags) aren't suggested.
Future<String?> showTagPicker(
  BuildContext context, {
  required List<String> current,
}) {
  return showDialog<String>(
    context: context,
    builder: (context) => TagPickerDialog(current: current),
  );
}

class TagPickerDialog extends StatefulWidget {
  const new({super.key, required this.current, this.tagIndex});

  final List<String> current;

  /// Defaults to [TagIndex.instance].
  final TagIndex? tagIndex;

  @override
  State<TagPickerDialog> createState() => _TagPickerDialogState();
}

class _TagPickerDialogState extends State<TagPickerDialog> {
  late final tagIndex = widget.tagIndex ?? TagIndex.instance;
  final controller = TextEditingController();

  @override
  void initState() {
    super.initState();
    // Find tags in notes that haven't been shown yet
    tagIndex.scanAllNotes();
  }

  @override
  void dispose() {
    controller.dispose();
    super.dispose();
  }

  void _submit() {
    final typed = NoteTags.normalize(controller.text);
    if (typed == null) return;
    // Reuse the spelling of an existing tag, e.g. "Math" for "math"
    final lower = typed.toLowerCase();
    final existing = tagIndex.allTags.where(
      (tag) => tag.toLowerCase() == lower,
    );
    Navigator.of(context).pop(existing.firstOrNull ?? typed);
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Listenable.merge([tagIndex, controller]),
      builder: (context, _) {
        final typed = NoteTags.normalize(controller.text)?.toLowerCase();
        final suggestions = [
          for (final tag in tagIndex.allTags)
            if (!NoteTags.containsTag(widget.current, tag) &&
                (typed == null || tag.toLowerCase().contains(typed)))
              tag,
        ];

        return AdaptiveAlertDialog(
          title: Text(t.tags.addTitle),
          content: SizedBox(
            width: 400,
            child: Column(
              mainAxisSize: .min,
              crossAxisAlignment: .start,
              children: [
                TextField(
                  controller: controller,
                  autofocus: true,
                  decoration: InputDecoration(hintText: t.tags.hint),
                  textInputAction: .done,
                  onSubmitted: (_) => _submit(),
                ),
                if (suggestions.isNotEmpty) ...[
                  const SizedBox(height: 16),
                  Text(
                    t.tags.existing,
                    style: TextTheme.of(context).labelLarge,
                  ),
                  const SizedBox(height: 8),
                  ConstrainedBox(
                    constraints: const BoxConstraints(maxHeight: 200),
                    child: SingleChildScrollView(
                      child: Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: [
                          for (final tag in suggestions)
                            ActionChip(
                              label: Text(tag),
                              onPressed: () => Navigator.of(context).pop(tag),
                            ),
                        ],
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
          actions: [
            CupertinoDialogAction(
              onPressed: () => Navigator.of(context).pop(),
              child: Text(t.common.cancel),
            ),
            CupertinoDialogAction(
              onPressed: typed == null ? null : _submit,
              child: Text(t.tags.add),
            ),
          ],
        );
      },
    );
  }
}
