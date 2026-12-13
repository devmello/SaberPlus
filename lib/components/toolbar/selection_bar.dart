import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:saber/components/theming/adaptive_icon.dart';
import 'package:saber/i18n/strings.g.dart';

class SelectionBar extends StatelessWidget {
  final VoidCallback duplicateSelection;
  final VoidCallback deleteSelection;
  final VoidCallback? convertMath;

  /// Converts the selected handwriting to text. Hidden if null.
  final VoidCallback? convertToText;

  /// Graphs the selected function, e.g. `y = 2x + 1`.
  final VoidCallback? graphMath;

  /// Opens the AI writing tools for the selection. Hidden if null.
  final VoidCallback? writingTools;
  /// Plays the recording from the selected ink. Hidden if null.
  final VoidCallback? playFromHere;

  const new({
    super.key,
    required this.duplicateSelection,
    required this.deleteSelection,
    this.convertMath,
    this.convertToText,
    this.graphMath,
    this.writingTools,
    this.playFromHere,
  });

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisAlignment: .center,
      children: [
        IconButton(
          onPressed: duplicateSelection,
          style: TextButton.styleFrom(
            foregroundColor: ColorScheme.of(context).secondary,
            backgroundColor: Colors.transparent,
            shape: const CircleBorder(),
          ),
          tooltip: t.editor.selectionBar.duplicate,
          icon: const AdaptiveIcon(
            icon: Icons.content_copy,
            cupertinoIcon: CupertinoIcons.doc_on_clipboard,
          ),
        ),
        IconButton(
          onPressed: deleteSelection,
          style: TextButton.styleFrom(
            foregroundColor: ColorScheme.of(context).secondary,
            backgroundColor: Colors.transparent,
            shape: const CircleBorder(),
          ),
          tooltip: t.editor.selectionBar.delete,
          icon: const AdaptiveIcon(
            icon: Icons.delete,
            cupertinoIcon: CupertinoIcons.delete,
          ),
        ),
        if (convertToText != null)
          IconButton(
            onPressed: convertToText,
            style: TextButton.styleFrom(
              foregroundColor: ColorScheme.of(context).secondary,
              backgroundColor: Colors.transparent,
              shape: const CircleBorder(),
            ),
            tooltip: t.handwriting.convertToText,
            icon: const AdaptiveIcon(
              icon: Icons.text_fields,
              cupertinoIcon: CupertinoIcons.textformat,
            ),
          ),
        if (convertMath != null)
          IconButton(
            onPressed: convertMath,
            style: TextButton.styleFrom(
              foregroundColor: ColorScheme.of(context).secondary,
              backgroundColor: Colors.transparent,
              shape: const CircleBorder(),
            ),
            tooltip: t.math.convert,
            icon: const Icon(Icons.functions),
          ),
        if (graphMath != null)
          IconButton(
            onPressed: graphMath,
            style: TextButton.styleFrom(
              foregroundColor: ColorScheme.of(context).secondary,
              backgroundColor: Colors.transparent,
              shape: const CircleBorder(),
            ),
            tooltip: t.math.graph.button,
            icon: const Icon(Icons.show_chart),
          ),
        if (writingTools != null)
          IconButton(
            onPressed: writingTools,
            style: TextButton.styleFrom(
              foregroundColor: ColorScheme.of(context).secondary,
              backgroundColor: Colors.transparent,
              shape: const CircleBorder(),
            ),
            tooltip: t.ai.tools,
            icon: const Icon(Icons.auto_awesome),
          ),
        if (playFromHere != null)
          IconButton(
            onPressed: playFromHere,
            style: TextButton.styleFrom(
              foregroundColor: ColorScheme.of(context).secondary,
              backgroundColor: Colors.transparent,
              shape: const CircleBorder(),
            ),
            tooltip: t.audio.playFromHere,
            icon: const Icon(Icons.play_arrow),
          ),
      ],
    );
  }
}
