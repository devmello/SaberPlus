import 'dart:async';
import 'dart:math' show max;

import 'package:logging/logging.dart';
import 'package:material_ui/material_ui.dart';
import 'package:saber/components/canvas/_stroke.dart';
import 'package:saber/components/canvas/image/graph_editor_image.dart';
import 'package:saber/components/canvas/stroke_reveal.dart';
import 'package:saber/components/math/math_auto_converter.dart';
import 'package:saber/data/editor/page.dart';
import 'package:saber/data/math/equation_solver.dart';
import 'package:saber/data/math/handwriting_glyphs.dart';
import 'package:saber/data/math/latex_calculator.dart';
import 'package:saber/data/math/math_lines.dart';
import 'package:saber/data/math/math_prefs.dart';
import 'package:saber/data/math/selection_rasterizer.dart';
import 'package:saber/pages/editor/editor.dart';

/// Writes answers after handwritten math that ends in `=`, using the
/// note's variables (`x = 5`), and solutions after equations with one
/// unknown (`2x + 3 = 7`, see [MathStows.solve]); and keeps them up to
/// date as lines are edited, erased, moved, undone or redone.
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

  /// Lines with an answer that you've since written over: [update]
  /// places it again, out of your way.
  final _crowded = <MathNoteLine>{};

  /// The strokes of each page with lines at the last [sync], to notice
  /// strokes that undo, redo or paste put next to a line.
  final _seen = Expando<Set<Stroke>>('MathAnswers._seen');

  Map<String, double>? _variables;

  /// The note's variables and their values, after the last line.
  Map<String, double> get variables => _variables ??= _evaluate().variables;

  /// Whether [line] is kept as ink and answered.
  bool handles(MathLine line) => switch (line) {
    AnswerLine() || AssignmentLine() => true,
    EquationLine() => _solvableFor(line, variables) != null,
    OtherLine() => false,
  };

  /// The unknown to solve [line] for, given the [values] of the
  /// variables before it; null if it isn't solved.
  static String? _solvableFor(EquationLine line, Map<String, double> values) {
    if (!mathStows.solve.value) return null;
    final unknowns = line.unknowns(values);
    if (unknowns.length != 1) return null;
    final unknown = unknowns.single;
    // Only names that can be written, like x but not x_1 or \theta.
    if (unknown.length != 1 ||
        !HandwritingGlyphs.characters.contains(unknown)) {
      return null;
    }
    return unknown;
  }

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
        final crowded = _crowded.remove(line);
        if (text == line.shown && bounds == line.placedAt && !crowded) {
          continue;
        }
        if (text == null && line.answer.isEmpty) {
          // e.g. a definition: nothing to write
          line
            ..shown = null
            ..placedAt = bounds;
          continue;
        }

        final old = line.answer;
        final shownBefore = line.shown;
        _retire(page, old);
        final answer = text == null
            ? const <Stroke>[]
            : _place(glyphs, page, line, text);
        line
          ..answer = answer
          ..shown = answer.isEmpty ? null : text
          ..placedAt = bounds;
        answer.forEach(page.insertStroke);
        if (answer.isNotEmpty && line.shown != shownBefore && _animates) {
          StrokeReveal.start(answer, () {
            if (editor.mounted) page.redrawStrokes();
          });
        }
        if (old.isNotEmpty || answer.isNotEmpty) pageChanged = true;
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

  /// Moves answers out of the way of [stroke], which you've just
  /// written over them: your own writing comes first.
  void makeRoomFor(Stroke stroke) {
    final page = _pageOf(stroke);
    if (page == null || !MathNoteLines.hasLines(page)) return;
    for (final line in MathNoteLines.of(page)) {
      if (line.answer.isEmpty) continue;
      final area = SelectionRasterizer.bounds(line.answer);
      if (SelectionRasterizer.bounds([stroke]).overlaps(area) &&
          stroke.lowQualityPolygon.any(area.contains)) {
        _crowded.add(line);
      }
    }
    if (_crowded.isNotEmpty) unawaited(update());
  }

  /// Whether answers appear as if written (see [StrokeReveal]), unless
  /// animations are turned off on the device.
  bool get _animates =>
      !(MediaQuery.maybeDisableAnimationsOf(editor.context) ?? false);

  /// Whether [answer] would cover handwriting that isn't part of [line].
  static bool _coversInk(
    EditorPage page,
    MathNoteLine line,
    List<Stroke> answer,
  ) {
    final area = SelectionRasterizer.bounds(answer);
    final own = Set<Stroke>.identity()..addAll(line.strokes);
    return page.strokes.any(
      (stroke) =>
          !own.contains(stroke) &&
          MathAutoConverter.isCandidate(stroke) &&
          SelectionRasterizer.bounds([stroke]).overlaps(area) &&
          stroke.lowQualityPolygon.any(area.contains),
    );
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
    // What each line says a variable is, like `x = 2`, to leave out
    // solutions that the next line repeats: the steps of working out
    // an equation all have the same solution.
    final says = <String?>[];
    for (final (_, _, line) in ordered) {
      String? said;
      switch (line.parsed) {
        case AssignmentLine(:final name, :final expr):
          final value = _tryEvaluate(expr, variables);
          if (value != null) {
            variables[name] = value;
            if (LatexCalculator.format(value) case final text?) {
              said = '$name = $text';
            }
          }
        case AnswerLine(:final expr, :final assigns):
          final value = _tryEvaluate(expr, variables);
          answers[line] = value == null ? null : LatexCalculator.format(value);
          if (assigns != null && value != null) variables[assigns] = value;
        case final EquationLine equation:
          final unknown = _solvableFor(equation, variables);
          if (unknown == null) break;
          final solutions = EquationSolver.solve(equation, unknown, variables);
          final texts = solutions?.map(LatexCalculator.format).toList();
          if (texts == null || texts.contains(null)) break;
          said = answers[line] = '$unknown = ${texts.join(', ')}';
        case OtherLine():
      }
      says.add(said);
    }
    for (var i = 0; i < ordered.length; i++) {
      final (_, bounds, line) = ordered[i];
      if (line.parsed is! EquationLine || says[i] == null) continue;
      // The next step is the next line in the same column, under this
      // one, not one beside it.
      for (var j = i + 1; j < ordered.length; j++) {
        final next = ordered[j].$2;
        if (next.right < bounds.left || next.left > bounds.right) continue;
        if (says[j] == says[i]) answers[line] = null;
        break;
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

  /// The strokes of [text] for [line], as tall as the line's digits
  /// (their median, so one big digit doesn't make a big answer) and in
  /// the pen and color of its ink.
  ///
  /// A calculation (`12+30=`, `x+1=`) is answered on its line, after
  /// the `=`, so it reads as one equation; not at all if your ink or
  /// the page's edge is in the way, since a value alone on another line
  /// means nothing. A solution (`x = 3`) goes on the next line, under
  /// the line's left edge, as it's usually written by hand; beside the
  /// line if that would run off the page or cover your ink. Your own
  /// writing comes first: if both cover it, there's no answer.
  List<Stroke> _place(
    HandwritingGlyphs glyphs,
    EditorPage page,
    MathNoteLine line,
    String text,
  ) {
    final (:beside, :below, :height) = _origins(line);
    final calculation = line.parsed is AnswerLine;
    final origins = calculation ? [beside] : [below, beside];
    final pageArea = editor.coreInfo.isInfinite
        ? null
        : Offset.zero & page.size;
    List<Stroke>? offPage;
    for (final origin in origins) {
      final strokes = glyphs.write(
        text,
        origin: origin,
        height: height,
        style: _styleOf(line.strokes),
      );
      if (_coversInk(page, line, strokes)) continue;
      final area = SelectionRasterizer.bounds(strokes);
      if (pageArea == null ||
          (pageArea.contains(area.topLeft) &&
              pageArea.contains(area.bottomRight))) {
        return strokes;
      }
      offPage ??= strokes;
    }
    // Cut off at the page's edge, the answer could read as another number.
    if (calculation) return const [];
    return offPage ?? const [];
  }

  /// Where [line]'s answer can start (the left end of its baseline):
  /// [beside] after the `=` at the end of the line (or for a solution,
  /// after the whole equation), or [below] on the next line.
  static ({Offset beside, Offset below, double height}) _origins(
    MathNoteLine line,
  ) {
    final ink = line.strokes;
    final height =
        HandwritingGlyphs.digitHeightOf(ink, line.latex)?.clamp(10.0, 150.0) ??
        _digitHeight(ink);
    final boxes = [
      for (final stroke in ink) SelectionRasterizer.bounds([stroke]),
    ];
    final Offset origin;
    if (line.parsed is EquationLine) {
      // On the line's baseline: where its tall characters end.
      final bottoms = [
        for (final box in boxes)
          if (box.height >= height * 0.6) box.bottom,
      ]..sort();
      final right = boxes.fold(
        double.negativeInfinity,
        (r, b) => max(r, b.right),
      );
      origin = Offset(
        right + height * 0.8,
        bottoms.isEmpty
            ? boxes.map((box) => box.bottom).reduce(max)
            : bottoms[bottoms.length ~/ 2],
      );
    } else {
      // The `=`: the last stroke, and the strokes above or below it.
      final last = boxes.reduce((a, b) => a.right >= b.right ? a : b);
      final equals = boxes
          .where((box) => box.right >= last.left - height * 0.1)
          .reduce((a, b) => a.expandToInclude(b));
      origin = Offset(
        equals.right + height * 0.4,
        equals.center.dy + height / 2,
      );
    }
    final inkBounds = boxes.reduce((a, b) => a.expandToInclude(b));
    return (
      beside: origin,
      below: Offset(inkBounds.left, inkBounds.bottom + height * 1.6),
      height: height,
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
