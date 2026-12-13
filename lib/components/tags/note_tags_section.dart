import 'package:material_ui/material_ui.dart';
import 'package:saber/components/tags/tag_picker_dialog.dart';
import 'package:saber/data/editor/editor_core_info.dart';
import 'package:saber/data/tags/note_tags.dart';
import 'package:saber/data/tags/tag_index.dart';
import 'package:saber/i18n/strings.g.dart';
import 'package:saber/pages/editor/editor.dart';

/// Sets the tags of the note open in [editor] and saves it.
///
/// Tags aren't part of the undo history.
void setNoteTags(EditorState editor, List<String> tags) {
  final coreInfo = editor.coreInfo;
  if (coreInfo.readOnly) return;
  coreInfo.tags = tags;
  TagIndex.instance.setTags(coreInfo.filePath, tags);
  editor.history.markChangedOutsideHistory(); // so it's saved
  editor.autosaveAfterDelay();
}

/// The note's tags in the editor's menu: remove one, or add one.
class NoteTagsSection extends StatefulWidget {
  const new({super.key, required this.coreInfo, required this.setTags});

  final EditorCoreInfo coreInfo;
  final ValueChanged<List<String>> setTags;

  @override
  State<NoteTagsSection> createState() => _NoteTagsSectionState();
}

class _NoteTagsSectionState extends State<NoteTagsSection> {
  void _setTags(List<String> tags) {
    widget.setTags(tags);
    setState(() {});
  }

  Future<void> _addTag() async {
    final tag = await showTagPicker(context, current: widget.coreInfo.tags);
    if (tag == null || !mounted) return;
    _setTags(NoteTags.add(widget.coreInfo.tags, tag));
  }

  @override
  Widget build(BuildContext context) {
    final tags = widget.coreInfo.tags;
    final readOnly = widget.coreInfo.readOnly;
    // The whiteboard isn't listed with the other notes
    if (Editor.isReservedPath(widget.coreInfo.filePath)) {
      return const SizedBox.shrink();
    }
    if (readOnly && tags.isEmpty) return const SizedBox.shrink();

    return Column(
      crossAxisAlignment: .start,
      children: [
        Text(t.tags.title, style: TextTheme.of(context).titleMedium),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final tag in tags)
              InputChip(
                label: Text(tag),
                onDeleted: readOnly
                    ? null
                    : () => _setTags(NoteTags.remove(tags, tag)),
                deleteButtonTooltipMessage: t.tags.remove,
              ),
            if (!readOnly)
              ActionChip(
                avatar: const Icon(Icons.add),
                label: Text(t.tags.add),
                onPressed: _addTag,
              ),
          ],
        ),
      ],
    );
  }
}
