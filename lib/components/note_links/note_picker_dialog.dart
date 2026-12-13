import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;
import 'package:saber/components/theming/adaptive_alert_dialog.dart';
import 'package:saber/data/file_manager/file_manager.dart';
import 'package:saber/data/note_links/note_links.dart';
import 'package:saber/i18n/strings.g.dart';
import 'package:saber/pages/editor/editor.dart';

/// Lets the user pick one of their notes.
/// Returns its path, or null if cancelled.
///
/// [exclude] (e.g. the note that's open) isn't offered.
Future<String?> showNotePicker(BuildContext context, {String? exclude}) {
  return showDialog<String>(
    context: context,
    builder: (context) => NotePickerDialog(exclude: exclude),
  );
}

class NotePickerDialog extends StatefulWidget {
  const new({super.key, this.exclude});

  final String? exclude;

  @override
  State<NotePickerDialog> createState() => _NotePickerDialogState();
}

class _NotePickerDialogState extends State<NotePickerDialog> {
  List<String>? notes;
  var query = '';

  @override
  void initState() {
    super.initState();
    _findNotes();
  }

  Future<void> _findNotes() async {
    final all = await FileManager.getAllFiles();
    if (!mounted) return;
    setState(() {
      notes =
          all
              .where((path) => path != widget.exclude)
              .where((path) => !Editor.isReservedPath(path))
              .toList()
            ..sort(
              (a, b) =>
                  NoteLinks.nameOf(a)
                      .toLowerCase()
                      .compareTo(NoteLinks.nameOf(b).toLowerCase()),
            );
    });
  }

  @override
  Widget build(BuildContext context) {
    final notes = this.notes;
    final lowerQuery = query.trim().toLowerCase();
    final matches = notes
        ?.where((path) => path.toLowerCase().contains(lowerQuery))
        .toList();

    return AdaptiveAlertDialog(
      title: Text(t.noteLinks.pickTitle),
      content: SizedBox(
        width: 400,
        height: 400,
        child: Column(
          children: [
            TextField(
              decoration: InputDecoration(
                prefixIcon: const Icon(Icons.search),
                hintText: t.noteLinks.search,
              ),
              onChanged: (value) => setState(() => query = value),
            ),
            const SizedBox(height: 8),
            Expanded(
              child: switch (matches) {
                null => const Center(child: CircularProgressIndicator()),
                [] => Center(
                  child: Text(
                    notes!.isEmpty
                        ? t.noteLinks.noNotes
                        : t.noteLinks.noMatches,
                    textAlign: .center,
                  ),
                ),
                _ => ListView.builder(
                  itemCount: matches.length,
                  itemBuilder: (context, index) {
                    final path = matches[index];
                    final folder = p.posix.dirname(path);
                    return ListTile(
                      leading: const Icon(Icons.description_outlined),
                      title: Text(NoteLinks.nameOf(path)),
                      subtitle: folder == '/' ? null : Text(folder),
                      onTap: () => Navigator.of(context).pop(path),
                    );
                  },
                ),
              },
            ),
          ],
        ),
      ),
      actions: [
        CupertinoDialogAction(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(t.common.cancel),
        ),
      ],
    );
  }
}
