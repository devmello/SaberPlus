import 'package:material_ui/material_ui.dart';
import 'package:saber/components/settings/settings_button.dart';
import 'package:saber/components/settings/settings_subtitle.dart';
import 'package:saber/data/quick_note/quick_note.dart';
import 'package:saber/i18n/strings.g.dart';

/// The "Quick note" section of the settings page:
/// making Saber the default notes app and adding the Quick note tile.
///
/// Shows nothing on platforms without quick notes.
class QuickNoteSettings extends StatefulWidget {
  const new({super.key});

  @override
  State<QuickNoteSettings> createState() => _QuickNoteSettingsState();
}

class _QuickNoteSettingsState extends State<QuickNoteSettings> {
  QuickNoteStatus? status;
  AppLifecycleListener? _lifecycleListener;

  @override
  void initState() {
    super.initState();
    if (!QuickNote.isSupported) return;
    // The default notes app can be changed in Android's settings meanwhile
    _lifecycleListener = AppLifecycleListener(onResume: _refresh);
    _refresh();
  }

  Future<void> _refresh() async {
    final status = await QuickNote.getStatus();
    if (!mounted) return;
    setState(() => this.status = status);
  }

  Future<void> _requestNotesRole() async {
    await QuickNote.requestNotesRole();
    await _refresh();
  }

  Future<void> _addTile() async {
    final messenger = ScaffoldMessenger.of(context);
    if (!await QuickNote.addTile()) return;
    messenger.showSnackBar(
      SnackBar(content: Text(t.quickNote.settings.tileAdded)),
    );
  }

  @override
  void dispose() {
    _lifecycleListener?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final status = this.status;
    if (status == null) return const SizedBox.shrink();

    final strings = t.quickNote.settings;
    return Column(
      crossAxisAlignment: .stretch,
      children: [
        SettingsSubtitle(subtitle: strings.title),
        if (status.notesRoleAvailable)
          SettingsButton(
            title: strings.notesRole,
            subtitle: status.notesRoleHeld
                ? strings.notesRoleHeld
                : strings.notesRoleDescription,
            icon: Icons.edit_note,
            onPressed: status.notesRoleHeld ? null : _requestNotesRole,
          ),
        SettingsButton(
          title: strings.tile,
          subtitle: status.canAddTile
              ? strings.tileDescription
              : strings.tileManually,
          icon: Icons.add_box,
          onPressed: status.canAddTile ? _addTile : null,
        ),
      ],
    );
  }
}
