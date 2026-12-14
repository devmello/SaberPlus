import 'dart:async';

import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:saber/components/theming/dynamic_material_app.dart';
import 'package:saber/data/file_manager/file_manager.dart';
import 'package:saber/data/prefs.dart';
import 'package:saber/data/quick_note/quick_note.dart';
import 'package:saber/data/routes.dart';
import 'package:saber/pages/editor/editor.dart';

/// The whole app while Android's QuickNoteActivity is open, e.g. over the
/// lock screen: one new note and nothing else.
///
/// Other notes, the settings and the home screen have no routes here.
/// Trying to go anywhere else saves the note and closes it.
class QuickNoteApp extends StatefulWidget {
  const new({super.key, required this.filePath});

  /// Where the new note is saved.
  final String filePath;

  /// The argument that QuickNoteActivity passes to `main`,
  /// with [stylusMode] or [keyboardMode] as its value.
  static const arg = 'quick-note';
  static const stylusMode = 'stylus';
  static const keyboardMode = 'keyboard';

  /// Creates a new note in the root folder, like the home screen's
  /// "New note" button, for writing with a stylus or a keyboard ([mode]).
  static Future<QuickNoteApp> create(String mode) async {
    await stows.lastTool.waitUntilRead();
    useInputMode(stylus: mode != keyboardMode);
    return QuickNoteApp(filePath: await FileManager.newFilePath('/'));
  }

  /// Starts the editor with a tool for the stylus or the keyboard.
  @visibleForTesting
  static void useInputMode({required bool stylus}) {
    if (!stylus) {
      stows.lastTool.value = .textEditing;
    } else if (stows.lastTool.value == .textEditing) {
      stows.lastTool.value = .fountainPen;
    }
  }

  /// A router that only shows the note at [filePath], built by [builder].
  ///
  /// Going anywhere else (another note, the settings, the home screen)
  /// shows a blank page instead and calls [onLeave].
  @visibleForTesting
  static GoRouter createRouter({
    required String filePath,
    required GoRouterWidgetBuilder builder,
    required VoidCallback onLeave,
  }) {
    const leavingPath = '/leaving';
    return GoRouter(
      initialLocation: RoutePaths.editFilePath(filePath),
      routes: [
        GoRoute(path: RoutePaths.edit, builder: builder),
        GoRoute(
          path: leavingPath,
          builder: (context, state) => const Scaffold(),
        ),
      ],
      redirect: (context, state) {
        final uri = state.uri;
        if (uri.path == leavingPath) return null;
        final isThisNote =
            uri.path == RoutePaths.edit &&
            uri.queryParameters.length == 1 &&
            uri.queryParameters['path'] == filePath;
        if (isThisNote) return null;

        onLeave();
        return leavingPath;
      },
    );
  }

  @override
  State<QuickNoteApp> createState() => _QuickNoteAppState();
}

class _QuickNoteAppState extends State<QuickNoteApp> {
  final _editorKey = GlobalKey<EditorState>();

  /// The editor, kept after it's disposed to wait for its last save.
  EditorState? _editor;

  late final _router = QuickNoteApp.createRouter(
    filePath: widget.filePath,
    builder: (context, state) => Editor(key: _editorKey, path: widget.filePath),
    onLeave: () => unawaited(_close()),
  );

  late final AppLifecycleListener _lifecycleListener;
  var _closing = false;

  @override
  void initState() {
    super.initState();
    // Save right away when hidden, since the activity may close soon after
    _lifecycleListener = AppLifecycleListener(onHide: _saveNow);
    QuickNote.onCloseRequested(_close);
    WidgetsBinding.instance.addPostFrameCallback(
      (_) => _editor = _editorKey.currentState,
    );
  }

  /// Saves the note and waits for any save in progress to finish.
  Future<void> _saveNow() async {
    final editor = _editorKey.currentState ?? _editor;
    if (editor == null) return;
    // Give up after a few seconds, e.g. if saving keeps failing
    for (var i = 0; i < 50; i++) {
      switch (editor.savingState.value) {
        case .saved:
          return;
        case .waitingToSave when editor.mounted:
          await editor.saveToFile();
        case .waitingToSave || .saving:
          // If the editor was disposed, it saves by itself
          await Future.delayed(const Duration(milliseconds: 100));
      }
    }
  }

  /// Saves the note and closes QuickNoteActivity.
  Future<void> _close() async {
    if (_closing) return;
    _closing = true;
    await _saveNow();
    await SystemNavigator.pop();
  }

  @override
  void dispose() {
    _lifecycleListener.dispose();
    _router.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return DynamicMaterialApp(title: 'SaberPlus', router: _router);
  }
}
