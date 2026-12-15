import 'package:material_ui/material_ui.dart';
import 'package:saber/components/math/math_auto_converter.dart';
import 'package:saber/data/editor/editor_core_info.dart';
import 'package:saber/i18n/strings.g.dart';
import 'package:saber/pages/editor/editor.dart';

/// The math solver's switch for one note (see
/// [EditorCoreInfo.mathSolver]), in the editor's writing tools menu.
abstract final class MathSolverSwitch {
  /// Whether this device can answer math, so the switch is shown.
  static bool get isShown => MathAutoConverter.canAnswer;

  /// Turns the math solver on or off for the note open in [editor],
  /// and saves the note. It isn't part of the undo history.
  static void set(EditorState editor, bool on) {
    final coreInfo = editor.coreInfo;
    if (coreInfo.readOnly || coreInfo.mathSolver == on) return;
    coreInfo.mathSolver = on;
    editor.mathAutoConverter.onSolverChanged();
    editor.history.markChangedOutsideHistory(); // so it's saved
    editor.autosaveAfterDelay();
  }

  /// The switch as an item of a popup menu: tapping it turns the math
  /// solver on or off and closes the menu.
  static PopupMenuItem<T> menuItem<T>(EditorState editor) {
    final on = editor.coreInfo.mathSolver;
    final enabled = MathAutoConverter.answersOn && !editor.coreInfo.readOnly;
    return PopupMenuItem<T>(
      enabled: enabled,
      onTap: () => set(editor, !on),
      child: ListTile(
        leading: const Icon(Icons.calculate),
        title: Text(t.math.solver.title),
        subtitle: MathAutoConverter.answersOn
            ? null
            : Text(t.math.solver.offInSettings),
        trailing: IgnorePointer(
          child: Switch(value: on, onChanged: enabled ? (_) {} : null),
        ),
        enabled: enabled,
        contentPadding: .zero,
      ),
    );
  }
}
