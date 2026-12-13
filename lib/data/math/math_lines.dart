import 'package:logging/logging.dart';
import 'package:material_ui/material_ui.dart';
import 'package:saber/components/canvas/_stroke.dart';
import 'package:saber/data/editor/page.dart';
import 'package:saber/data/math/latex_calculator.dart';

/// A line of handwritten math that stays ink: an answer request
/// (`2+3=`) or a definition (`x = 5`), and the answer the app wrote
/// after it.
class MathNoteLine {
  new({
    required this.strokes,
    required this.latex,
    this.answer = const [],
    this.shown,
  });

  /// The user's handwriting.
  final List<Stroke> strokes;

  /// What the recognizer read.
  final String latex;

  late final parsed = LatexCalculator.parseLine(latex);

  /// The strokes of the answer, written by the app.
  List<Stroke> answer;

  /// The answer [answer] shows, e.g. `48`.
  String? shown;

  /// False while some of [strokes] are off the page, e.g. erased
  /// (and maybe about to be undone).
  var active = true;

  /// The bounds of [strokes] when [answer] was written, to notice
  /// when the line moves.
  Rect? placedAt;
}

/// The [MathNoteLine]s of each page, saved in the page's [key].
///
/// The saved data refers to strokes by their index in the page's
/// strokes: `{"l": [{"t": "12\\times4=", "s": [0, 1, 2], "a": [3, 4],
/// "r": "48"}]}`. Versions of Saber without this ignore the key and
/// drop it on saving, leaving the answers as plain ink.
abstract final class MathNoteLines {
  static final log = Logger('MathNoteLines');

  /// The page's key in the saved note.
  static const key = 'mx';

  static final _lines = Expando<List<MathNoteLine>>('MathNoteLines');

  /// The lines on [page], in no particular order.
  static List<MathNoteLine> of(EditorPage page) => _lines[page] ??= [];

  /// Whether [page] has lines, without adding an empty list.
  static bool hasLines(EditorPage page) => _lines[page]?.isNotEmpty ?? false;

  /// The value of [key] for [page], or null if there's nothing to save.
  static Map<String, dynamic>? toJson(EditorPage page) {
    final lines = _lines[page];
    if (lines == null || lines.isEmpty) return null;
    final indices = Map<Stroke, int>.identity();
    for (var i = 0; i < page.strokes.length; i++) {
      indices[page.strokes[i]] = i;
    }
    List<int>? indicesOf(List<Stroke> strokes) {
      final result = <int>[];
      for (final stroke in strokes) {
        final index = indices[stroke];
        if (index == null) return null;
        result.add(index);
      }
      return result;
    }

    final saved = [
      for (final line in lines)
        if (line.active)
          if (indicesOf(line.strokes) case final ink?)
            {
              't': line.latex,
              's': ink,
              if (indicesOf(line.answer) case final answer?
                  when answer.isNotEmpty && line.shown != null) ...{
                'a': answer,
                'r': line.shown,
              },
            },
    ];
    if (saved.isEmpty) return null;
    return {'l': saved};
  }

  /// Reads the lines of [page] from [json], the value of [key].
  /// Anything that doesn't fit the page's strokes is skipped.
  static void readJson(EditorPage page, Object? json) {
    if (json is! Map || json['l'] is! List) return;
    final strokes = page.strokes;
    List<Stroke>? strokesAt(Object? indices) {
      if (indices is! List) return null;
      final result = <Stroke>[];
      for (final index in indices) {
        if (index is! int || index < 0 || index >= strokes.length) return null;
        result.add(strokes[index]);
      }
      return result;
    }

    final lines = of(page);
    for (final item in json['l'] as List) {
      if (item is! Map || item['t'] is! String) continue;
      final ink = strokesAt(item['s']);
      if (ink == null || ink.isEmpty) {
        log.warning('Skipping a math line that does not match the strokes');
        continue;
      }
      final answer = strokesAt(item['a']);
      final shown = item['r'];
      lines.add(
        MathNoteLine(
          strokes: ink,
          latex: item['t'] as String,
          answer: answer ?? const [],
          shown: answer != null && shown is String ? shown : null,
        ),
      );
    }
  }
}
