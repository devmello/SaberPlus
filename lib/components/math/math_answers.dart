import 'dart:async';

import 'package:logging/logging.dart';
import 'package:material_ui/material_ui.dart';
import 'package:saber/components/canvas/_stroke.dart';
import 'package:saber/components/canvas/image/graph_editor_image.dart';
import 'package:saber/components/math/math_auto_converter.dart';
import 'package:saber/data/editor/page.dart';
import 'package:saber/data/math/handwriting_glyphs.dart';
import 'package:saber/data/math/latex_calculator.dart';
import 'package:saber/data/math/math_lines.dart';
import 'package:saber/data/math/selection_rasterizer.dart';
import 'package:saber/pages/editor/editor.dart';

/// Writes answers after handwritten math that ends in `=`, using the
/// note's variables (`x = 5`), and keeps them up to date as lines are
/// edited, erased, moved, undone or redone.
///
/// Answers are ordinary strokes, added outside the undo history: they
/// follow from the lines, so undoing a change to a line changes its
/// answer. [MathNoteLines] remembers which strokes are answers.
class MathAnswers {
  new(this.editor);

  static final log = Logger('MathAnswers');

  final EditorState editor;

  /// Replaces the user's saved handwriting, for tests.
  @visibleForTesting
  static HandwritingGlyphs? debugGlyphs;

  static Future<HandwritingGlyphs>? _glyphs;

  /// The user's handwriting, loaded once.
  static Future<HandwritingGlyphs> get glyphs {
    if (debugGlyphs case final glyphs?) return Future.value(glyphs);
    return _glyphs ??= HandwritingGlyphs.load().catchError((Object e) {
      log.warning('Could not load handwriting samples', e);
      return HandwritingGlyphs.builtIn();
    });
  }

  /// Answers that were replaced: if undo puts them back on a page,
  /// they're removed again.
  final _retired = Set<Stroke>.identity();

  /// The strokes of each page with lines at the last [sync], to notice
  /// strokes that undo, redo or paste put next to a line.
  final _seen = Expando<Set<Stroke>>('MathAnswers._seen');

  Map<String, double>? _variables;

  /// The note's variables and their values, after the last line.
  Map<String, double> get variables => _variables ??= _evaluate().variables;

  /// Whether [line] is kept as ink and answered.
  static bool handles(MathLine line) =>
      line is AnswerLine || line is AssignmentLine;

  /// Adds the line [strokes] read as [latex], replacing lines that
  /// share strokes with it, and updates the answers.
  Future<void> add(List<Stroke> strokes, String latex) async {
    final page = _pageOf(strokes.first);
    if (page == null) return;
    _remove(page, strokes);
    MathNoteLines.of(page).add(MathNoteLine(strokes: strokes, latex: latex));
    await update();
  }

  /// Forgets lines that share strokes with [strokes], e.g. when they
  /// now read as something else, and removes their answers.
  ///
  /// Returns whether there were any.
  Future<bool> forget(List<Stroke> strokes) async {
    final page = _pageOf(strokes.first);
    if (page == null || !MathNoteLines.hasLines(page)) return false;
    if (!_remove(page, strokes)) return false;
    await update();
    return true;
  }

  /// Removes the lines of [page] that share strokes with [strokes].
  bool _remove(EditorPage page, List<Stroke> strokes) {
    final lines = MathNoteLines.of(page);
    final shared = Set<Stroke>.identity()..addAll(strokes);
    final old = lines.where((line) => line.strokes.any(shared.contains));
    if (old.isEmpty) return false;
    for (final line in old.toList()) {
      _retire(page, line.answer);
      lines.remove(line);
    }
    page.redrawStrokes();
    return true;
  }

  /// The strokes of lines next to [stroke], which may be an edit to
  /// them, so they're read again together with it.
  List<Stroke> strokesNear(Stroke stroke) {
    final page = _pageOf(stroke);
    if (page == null || !MathNoteLines.hasLines(page)) return const [];
    final bounds = SelectionRasterizer.bounds([stroke]);
    final onPage = Set<Stroke>.identity()..addAll(page.strokes);
    final result = <Stroke>[];
    for (final line in MathNoteLines.of(page)) {
      final ink = line.strokes.where(onPage.contains).toList();
      if (ink.isEmpty) continue;
      final height = _digitHeight(ink);
      final near = [...ink, ...line.answer.where(onPage.contains)].any(
        (s) => MathAutoConverter.joins(
          SelectionRasterizer.bounds([s]),
          bounds,
          height,
        ),
      );
      if (near) result.addAll(ink);
    }
    return result;
  }

  /// Checks the lines after a change to the note.
  ///
  /// Returns strokes to be read again: what's left of lines that were
  /// partly erased, and lines with new strokes next to them (e.g. from
  /// undo) together with those strokes. Lines that moved or came back
  /// get their answers updated.
  List<Stroke> sync() {
    final recheck = <Stroke>[];
    var changed = false;
    for (final page in editor.coreInfo.pages) {
      if (_retired.isNotEmpty && page.strokes.any(_retired.contains)) {
        page.strokes.removeWhere(_retired.contains);
        page.redrawStrokes();
      }
      if (!MathNoteLines.hasLines(page)) continue;
      final onPage = Set<Stroke>.identity()..addAll(page.strokes);
      final seen = _seen[page];
      _seen[page] = onPage;
      if (seen != null) {
        final answers = Set<Stroke>.identity();
        for (final line in MathNoteLines.of(page)) {
          answers.addAll(line.answer);
        }
        for (final stroke in page.strokes) {
          if (seen.contains(stroke) || answers.contains(stroke)) continue;
          if (!MathAutoConverter.isCandidate(stroke)) continue;
          final near = strokesNear(stroke);
          if (near.isEmpty) continue;
          recheck
            ..addAll(near)
            ..add(stroke);
        }
      }
      for (final line in MathNoteLines.of(page)) {
        final present = line.strokes.where(onPage.contains).toList();
        if (present.length == line.strokes.length) {
          if (!line.active) {
            line.active = true;
            changed = true;
          } else if (line.placedAt != null &&
              line.placedAt != SelectionRasterizer.bounds(line.strokes)) {
            changed = true; // moved
          }
        } else if (line.active) {
          line.active = false;
          changed = true;
          recheck.addAll(present);
        }
      }
    }
    if (changed) unawaited(update());
    return recheck;
  }

  /// Recalculates every answer and rewrites those that changed.
  Future<void> update() async {
    final glyphs = await MathAnswers.glyphs;
    if (!editor.mounted || editor.coreInfo.readOnly) return;
    final result = _evaluate();
    _variables = result.variables;
    _refreshGraphs(result.variables);

    var changed = false;
    for (final page in editor.coreInfo.pages) {
      if (!MathNoteLines.hasLines(page)) continue;
      var pageChanged = false;
      for (final line in MathNoteLines.of(page)) {
        final text = line.active ? result.answers[line] : null;
        final bounds = line.active
            ? SelectionRasterizer.bounds(line.strokes)
            : null;
        if (line.shown != null) line.placedAt ??= bounds;
        if (text == line.shown && bounds == line.placedAt) continue;
        if (text == null && line.answer.isEmpty) {
          // e.g. a definition: nothing to write
          line
            ..shown = null
            ..placedAt = bounds;
          continue;
        }

        _retire(page, line.answer);
        line
          ..answer = text == null ? const [] : _write(glyphs, line, text)
          ..shown = text
          ..placedAt = bounds;
        line.answer.forEach(page.insertStroke);
        pageChanged = true;
      }
      if (pageChanged) {
        page.redrawStrokes();
        changed = true;
      }
    }
    if (changed) {
      editor.history.markChangedOutsideHistory();
      editor.autosaveAfterDelay();
    }
  }

  /// Redraws the graphs that use a variable whose value changed.
  void _refreshGraphs(Map<String, double> variables) {
    for (final page in editor.coreInfo.pages) {
      for (final image in page.images) {
        if (image is! GraphEditorImage) continue;
        final changed = image.parameters.any(
          (name) => image.variables[name] != variables[name],
        );
        if (!changed) continue;
        editor.history.markChangedOutsideHistory();
        unawaited(image.refresh(variables));
      }
    }
  }

  /// Learns the user's digits from [strokes], read as [latex].
  static Future<void> learn(List<Stroke> strokes, String latex) async {
    try {
      final glyphs = await MathAnswers.glyphs;
      await glyphs.learn(strokes, latex);
    } catch (e) {
      log.warning('Could not learn handwriting', e);
    }
  }

  void _retire(EditorPage page, List<Stroke> answer) {
    if (answer.isEmpty) return;
    final strokes = Set<Stroke>.identity()..addAll(answer);
    page.strokes.removeWhere(strokes.contains);
    _retired.addAll(answer);
  }

  EditorPage? _pageOf(Stroke stroke) {
    final pages = editor.coreInfo.pages;
    if (stroke.pageIndex >= pages.length) return null;
    return pages[stroke.pageIndex];
  }

  /// Evaluates the active lines in reading order: by page, then from
  /// the top. A definition applies to the lines after it.
  ({Map<String, double> variables, Map<MathNoteLine, String?> answers})
  _evaluate() {
    final ordered = <(int, Rect, MathNoteLine)>[];
    final pages = editor.coreInfo.pages;
    for (var i = 0; i < pages.length; i++) {
      if (!MathNoteLines.hasLines(pages[i])) continue;
      for (final line in MathNoteLines.of(pages[i])) {
        if (!line.active) continue;
        ordered.add((i, SelectionRasterizer.bounds(line.strokes), line));
      }
    }
    ordered.sort((a, b) {
      if (a.$1 != b.$1) return a.$1.compareTo(b.$1);
      if (a.$2.top != b.$2.top) return a.$2.top.compareTo(b.$2.top);
      return a.$2.left.compareTo(b.$2.left);
    });

    final variables = <String, double>{};
    final answers = Map<MathNoteLine, String?>.identity();
    for (final (_, _, line) in ordered) {
      switch (line.parsed) {
        case AssignmentLine(:final name, :final expr):
          final value = _tryEvaluate(expr, variables);
          if (value != null) variables[name] = value;
        case AnswerLine(:final expr, :final assigns):
          final value = _tryEvaluate(expr, variables);
          answers[line] = value == null ? null : LatexCalculator.format(value);
          if (assigns != null && value != null) variables[assigns] = value;
        case OtherLine():
      }
    }
    return (variables: variables, answers: answers);
  }

  static double? _tryEvaluate(MathExpr expr, Map<String, double> variables) {
    try {
      final value = expr.evaluate(variables);
      return value.isFinite ? value : null;
    } on UndefinedVariable {
      return null;
    }
  }

  /// The strokes of [text], after the `=` at the end of [line], as tall
  /// as the line's digits and in the pen and color of its ink.
  static List<Stroke> _write(
    HandwritingGlyphs glyphs,
    MathNoteLine line,
    String text,
  ) {
    final ink = line.strokes;
    final height = _digitHeight(ink);
    final boxes = [
      for (final stroke in ink) SelectionRasterizer.bounds([stroke]),
    ];
    // The `=`: the last stroke, and the strokes above or below it.
    final last = boxes.reduce((a, b) => a.right >= b.right ? a : b);
    final equals = boxes
        .where((box) => box.right >= last.left - height * 0.1)
        .reduce((a, b) => a.expandToInclude(b));
    return glyphs.write(
      text,
      origin: Offset(
        equals.right + height * 0.4,
        equals.center.dy + height / 2,
      ),
      height: height,
      style: _styleOf(ink),
    );
  }

  /// The height of the line's digits: the 90th percentile of its
  /// strokes' heights, so flat strokes like `-` and `=` don't count.
  static double _digitHeight(List<Stroke> strokes) {
    final heights = [
      for (final stroke in strokes) SelectionRasterizer.bounds([stroke]).height,
    ]..sort();
    return heights[(heights.length * 0.9).floor().clamp(0, heights.length - 1)]
        .clamp(10.0, 150.0);
  }

  /// The longest stroke in the line's most used color.
  static Stroke _styleOf(List<Stroke> strokes) {
    final points = <Color, int>{};
    for (final stroke in strokes) {
      points[stroke.color] = (points[stroke.color] ?? 0) + stroke.length;
    }
    final color = points.entries
        .reduce((a, b) => a.value >= b.value ? a : b)
        .key;
    return strokes
        .where((stroke) => stroke.color == color)
        .reduce((a, b) => a.length >= b.length ? a : b);
  }
}
