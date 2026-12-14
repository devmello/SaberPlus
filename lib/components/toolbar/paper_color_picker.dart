import 'package:material_ui/material_ui.dart';
import 'package:saber/components/canvas/inner_canvas.dart';
import 'package:saber/data/extensions/color_extensions.dart';
import 'package:saber/i18n/strings.g.dart';

/// Fork: chooses the color of a note's paper.
///
/// The color is saved in the note's `b` key, which Saber already reads
/// and writes. White is saved as no color, like notes made before.
class PaperColorPicker extends StatelessWidget {
  const new({
    super.key,
    required this.color,
    required this.invert,
    required this.onChanged,
  });

  /// The note's paper color, or null for white.
  final Color? color;

  /// Whether the editor shows colors inverted (dark mode).
  final bool invert;

  final ValueChanged<Color?> onChanged;

  /// Light colors, so pens and the background pattern still show.
  static List<(Color?, String)> get colors => [
    (null, t.editor.menu.paperColors.white),
    (const Color(0xFFFBF5E6), t.editor.menu.paperColors.cream),
    (const Color(0xFFFDF6C3), t.editor.menu.paperColors.yellow),
    (const Color(0xFFE8F1FB), t.editor.menu.paperColors.blue),
    (const Color(0xFFE9F5EC), t.editor.menu.paperColors.green),
    (const Color(0xFFECEFF1), t.editor.menu.paperColors.grey),
  ];

  @override
  Widget build(BuildContext context) {
    final colorScheme = ColorScheme.of(context);
    return Wrap(
      spacing: 12,
      runSpacing: 8,
      children: [
        for (final (option, name) in colors)
          Tooltip(
            message: name,
            child: Semantics(
              button: true,
              selected: option == color,
              label: name,
              child: InkWell(
                customBorder: const CircleBorder(),
                onTap: () => onChanged(option),
                child: Container(
                  width: 40,
                  height: 40,
                  decoration: BoxDecoration(
                    shape: .circle,
                    color: (option ?? InnerCanvas.defaultBackgroundColor)
                        .withInversion(invert),
                    border: Border.all(
                      color: option == color
                          ? colorScheme.primary
                          : colorScheme.outlineVariant,
                      width: option == color ? 3 : 1,
                    ),
                  ),
                  child: option == color
                      ? Icon(Icons.check, color: colorScheme.primary)
                      : null,
                ),
              ),
            ),
          ),
      ],
    );
  }
}
