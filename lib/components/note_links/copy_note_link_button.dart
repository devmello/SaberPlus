import 'package:material_ui/material_ui.dart';
import 'package:saber/components/note_links/note_link_actions.dart';
import 'package:saber/i18n/strings.g.dart';
import 'package:saber/pages/editor/editor.dart';

/// "Copy link to this note", for the editor's menu.
/// Closes the menu after copying.
class CopyNoteLinkButton extends StatelessWidget {
  const new({super.key, required this.filePath});

  /// The path of the open note.
  final String filePath;

  @override
  Widget build(BuildContext context) {
    // The whiteboard isn't listed with the other notes
    if (Editor.isReservedPath(filePath)) return const SizedBox.shrink();

    return Padding(
      padding: const .only(bottom: 8),
      child: Align(
        alignment: AlignmentDirectional.centerStart,
        child: TextButton.icon(
          onPressed: () {
            copyNoteLink(context, filePath);
            Navigator.of(context).pop();
          },
          icon: const Icon(Icons.link),
          label: Text(t.noteLinks.copy),
        ),
      ),
    );
  }
}
