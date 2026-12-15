import 'dart:async';
import 'dart:math' as math;

import 'package:logging/logging.dart';
import 'package:material_ui/material_ui.dart';
import 'package:saber/components/canvas/_circle_stroke.dart';
import 'package:saber/components/canvas/_rectangle_stroke.dart';
import 'package:saber/components/canvas/_stroke.dart';
import 'package:saber/components/math/math_answers.dart';
import 'package:saber/components/math/math_conversion.dart';
import 'package:saber/components/math/math_edit_dialog.dart';
import 'package:saber/data/math/latex_calculator.dart';
import 'package:saber/data/math/math_prefs.dart';
import 'package:saber/data/math/math_recognizer.dart';
import 'package:saber/data/math/on_device_math_recognizer.dart';
import 'package:saber/data/math/selection_rasterizer.dart';
import 'package:saber/data/tools/_tool.dart';
import 'package:saber/pages/editor/editor.dart';
import 'package:sbn/tool_id.dart';

/// What new handwriting turned out to be.
enum MathVerdict {
  /// Confidently math: convert it.
  math,

  /// Words: never look at these strokes again.
  text,

  /// Not sure yet, e.g. too short or uncertain symbols: look again
  /// when more is written next to it.
  unsure,

  /// A calculation (`2+3=`) or definition (`x = 5`): kept as ink and
  /// answered by [MathAnswers].
  answer,
}

/// Converts handwriting that looks like math to equations, after a
/// pause in writing (see [MathStows.autoConvert]).
///
/// Only strokes written since the note was opened are considered. After
/// each pause, they're grouped by distance and each group with new
/// strokes is recognized in the background. A group is converted only if
/// it's clearly math and every symbol is confident: anything doubtful is
/// left as ink for the user to convert by hand, with the fixes the
/// equation dialog offers. Each conversion is one undo step, and undone
/// strokes aren't converted again.
///
/// Nothing runs while the user is writing: a new stroke postpones the
/// check, and a result that arrives after the user started writing again
/// is thrown away. After an `=`, the line is read at once but answered
/// only once the pen has rested for [answerPause].
class MathAutoConverter {
  new(this.editor);

  static final log = Logger('MathAutoConverter');

  final EditorState editor;

  /// How long the pen must rest before new handwriting is checked.
  static const pause = Duration(seconds: 2);

  /// How long the pen must rest after an `=` (see [looksLikeEquals])
  /// before its answer appears. The line is read right away, so the
  /// answer is usually ready by then. Only with Answers and without
  /// automatic conversion, which would turn the first half of an
  /// equation into an image.
  static const answerPause = Duration(milliseconds: 800);

  /// The overall confidence below which nothing is converted.
  static const minConfidence = 0.9;

  /// The overall confidence below which a line isn't answered.
  static const minAnswerConfidence = 0.6;

  /// Groups with more strokes than this aren't recognized.
  static const maxStrokes = 80;

  /// At most this many strokes are kept as candidates.
  static const maxCandidates = 200;

  /// Replaces the recognizer from settings, and enables this class on
  /// any platform, for tests.
  @visibleForTesting
  static MathRecognizer? debugRecognizer;

  /// Strokes that may still become part of an equation, oldest first.
  final _candidates = <Stroke>[];

  /// Candidates written since the last check.
  final _new = <Stroke>{};

  Timer? _timer;
  var _running = false;
  var _checkedModel = false;
  var _warmingUp = false;

  /// The last stroke written, to spot an `=`.
  Stroke? _lastStroke;

  /// Set when the last stroke finished an `=`. Completes [answerPause]
  /// later, or when the pen touches down: a line read sooner isn't
  /// answered before then.
  Completer<void>? _answerPause;
  Timer? _answerPauseTimer;

  /// Increased whenever the user starts a stroke, to discard results
  /// for handwriting that has changed since.
  var _generation = 0;

  /// Set when a check came due during another: it runs once that ends.
  var _checkAgain = false;

  /// Whether this device can answer math (see [MathAnswers]).
  static bool get canAnswer =>
      OnDeviceMathRecognizer.isSupported || debugRecognizer != null;

  /// Whether answers are on in settings: they're written in notes with
  /// the math solver on (see [EditorCoreInfo.mathSolver]).
  static bool get answersOn =>
      debugRecognizer != null ? mathStows.answers.value : mathStows.answersNow;

  /// Whether math is converted, and whether it's answered: only in
  /// notes with the math solver on (see [EditorCoreInfo.mathSolver]).
  bool get _converts => debugRecognizer != null
      ? mathStows.autoConvert.value
      : mathStows.autoConvertsNow;
  bool get _answers => editor.coreInfo.mathSolver && answersOn;
  bool get _enabled => _converts || _answers;

  /// The note's handwritten calculations and their answers.
  late final answers = MathAnswers(editor);

  /// The note's variables (`x = 5`) and their values, after its last line.
  Map<String, double> get variables => answers.variables;

  /// Call when a stroke starts: postpones the check.
  void onDrawStart() {
    _generation++;
    _endAnswerPause();
    _timer?.cancel();
    _timer = null;
  }

  /// Call when [stroke] has been added to the note.
  void onStrokeAdded(Stroke stroke) {
    if (!isCandidate(stroke)) return;
    if (!_enabled) {
      // Kept, unread, in case the math solver is turned on.
      _addCandidate(stroke);
      _new.add(stroke);
      return;
    }
    _downloadModel();
    unawaited(_warmUp());
    // A stroke next to a calculation may change it: read them together.
    if (_answers) {
      answers.strokesNear(stroke).forEach(_addCandidate);
      answers.makeRoomFor(stroke);
    }
    _addCandidate(stroke);
    _new.add(stroke);
    final previous = _lastStroke;
    _lastStroke = stroke;
    final afterEquals =
        _answers &&
        !_converts &&
        previous != null &&
        previous.pageIndex == stroke.pageIndex &&
        looksLikeEquals(
          SelectionRasterizer.bounds([previous]),
          SelectionRasterizer.bounds([stroke]),
        );
    if (afterEquals) {
      _startAnswerPause();
      _schedule(Duration.zero);
    } else {
      _schedule();
    }
  }

  /// Call when the math solver is turned on or off for this note
  /// (see [EditorCoreInfo.mathSolver]). Turning it on answers what was
  /// written since the note was opened.
  void onSolverChanged() {
    if (!_answers) return;
    _downloadModel();
    unawaited(_warmUp());
    onNoteChanged();
    if (_new.isNotEmpty) _schedule(Duration.zero);
  }

  /// Downloads the on-device model the first time it's needed.
  void _downloadModel() {
    if (_checkedModel || debugRecognizer != null) return;
    _checkedModel = true;
    unawaited(mathStows.downloadModelIfNeeded());
  }

  void _startAnswerPause() {
    _endAnswerPause();
    final completer = _answerPause = Completer<void>();
    _answerPauseTimer = Timer(answerPause, completer.complete);
  }

  void _endAnswerPause() {
    _answerPauseTimer?.cancel();
    _answerPauseTimer = null;
    final completer = _answerPause;
    _answerPause = null;
    if (completer != null && !completer.isCompleted) completer.complete();
  }

  /// Loads the on-device model while you write, so the first check
  /// doesn't wait for it.
  Future<void> _warmUp() async {
    if (_warmingUp ||
        debugRecognizer != null ||
        OnDeviceMathRecognizer.isLoaded) {
      return;
    }
    _warmingUp = true;
    try {
      final recognizer = await mathStows.createRecognizer();
      if (recognizer is OnDeviceMathRecognizer && editor.mounted) {
        recognizer.warmUp();
      }
    } finally {
      _warmingUp = false;
    }
  }

  /// Call after any change to the note, including undo and redo:
  /// updates answers, and reads partly erased calculations again.
  void onNoteChanged() {
    if (!_answers) return;
    final recheck = answers.sync();
    if (recheck.isEmpty) return;
    recheck.forEach(_addCandidate);
    _new.addAll(recheck);
    _schedule();
  }

  void _addCandidate(Stroke stroke) {
    if (_candidates.contains(stroke)) return;
    _candidates.add(stroke);
    if (_candidates.length > maxCandidates) {
      _new.remove(_candidates.removeAt(0));
    }
  }

  void dispose() {
    _timer?.cancel();
    _timer = null;
    _generation++;
    _endAnswerPause();
    OnDeviceMathRecognizer.release();
  }

  /// Handwriting from pens, without shapes or highlighting.
  static bool isCandidate(Stroke stroke) =>
      const <ToolId>{
        .fountainPen,
        .ballpointPen,
        .pencil,
      }.contains(stroke.toolId) &&
      stroke is! CircleStroke &&
      stroke is! RectangleStroke;

  void _schedule([Duration delay = pause]) {
    _timer?.cancel();
    _timer = Timer(delay, () => unawaited(_check()));
  }

  Future<void> _check() async {
    _timer = null;
    if (!editor.mounted || _new.isEmpty) return;
    if (_running) {
      _checkAgain = true;
      return;
    }
    if (editor.currentTool == Tool.textEditing) {
      _schedule();
      return;
    }
    final recognizer = debugRecognizer ?? await mathStows.createRecognizer();
    if (recognizer == null) return; // e.g. the model is still downloading
    _running = true;
    _checkAgain = false;
    final generation = _generation;
    final answerAfter = _answerPause?.future;
    try {
      _candidates.removeWhere((stroke) => !_isOnPage(stroke));
      _new.removeWhere((stroke) => !_isOnPage(stroke));
      // And a line read since a stroke was added, e.g. `2x=` while you
      // wrote the 9.
      if (_answers) {
        for (final stroke in _new.toList()) {
          answers.strokesNear(stroke).forEach(_addCandidate);
        }
      }
      for (final group in _groups()) {
        if (generation != _generation || !editor.mounted) return;
        if (!group.any(_new.contains)) continue;
        _new.removeAll(group);
        final verdict = await _convert(
          recognizer,
          group,
          generation,
          answerAfter: answerAfter,
        );
        if (verdict == null) {
          _new.addAll(group); // try again after the next pause
        } else if (verdict != .unsure) {
          group.forEach(_candidates.remove);
        }
      }
    } finally {
      _running = false;
      if (_new.isNotEmpty && editor.mounted) {
        if (generation != _generation) {
          // An = written meanwhile is read at once, as it would have been.
          _schedule(_answerPause != null ? Duration.zero : pause);
        } else if (_checkAgain) {
          _schedule(Duration.zero); // its pause is over
        }
      }
    }
  }

  bool _isOnPage(Stroke stroke) {
    final pages = editor.coreInfo.pages;
    return stroke.pageIndex < pages.length &&
        pages[stroke.pageIndex].strokes.contains(stroke);
  }

  /// The candidates grouped by page and by distance (see [group]).
  List<List<Stroke>> _groups() {
    final byPage = <int, List<Stroke>>{};
    for (final stroke in _candidates) {
      (byPage[stroke.pageIndex] ??= []).add(stroke);
    }
    return [
      for (final strokes in byPage.values)
        for (final indices in group([
          for (final stroke in strokes) SelectionRasterizer.bounds([stroke]),
        ]))
          [for (final i in indices) strokes[i]],
    ];
  }

  /// Recognizes [strokes] and converts them if they're math, but not
  /// before [answerAfter] completes.
  ///
  /// Returns null if the user started writing in the meantime.
  Future<MathVerdict?> _convert(
    MathRecognizer recognizer,
    List<Stroke> strokes,
    int generation, {
    Future<void>? answerAfter,
  }) async {
    if (strokes.length > maxStrokes) return .unsure;
    final MathRecognition recognition;
    final RasterizedSelection raster;
    try {
      raster = await SelectionRasterizer.rasterize(strokes);
      recognition = await recognizer.recognize(
        MathInput(png: raster.png, strokes: strokes),
      );
    } on MathRecognitionException catch (e) {
      log.info('Could not recognize handwriting: $e');
      return .unsure;
    }
    if (answerAfter != null) await answerAfter;
    if (generation != _generation || !editor.mounted) return null;

    if (_answers) {
      if ((recognition.confidence ?? 0) >= minConfidence &&
          !recognition.tokens.any(
            (t) => t.confidence < UncertainLatexController.flagBelow,
          )) {
        unawaited(MathAnswers.learn(strokes, recognition.latex));
      }
      final line = LatexCalculator.parseLine(recognition.latex);
      if (answers.handles(line) &&
          (recognition.confidence ?? 0) >= minAnswerConfidence) {
        if (!strokes.every(_isOnPage)) return null;
        await answers.add(strokes, recognition.latex);
        return .answer;
      }
      // An edited calculation, e.g. with your own answer: keep it ink.
      if (await answers.forget(strokes)) return .unsure;
    }
    if (!_converts) return .text;

    final verdict = classify(recognition);
    if (verdict != .math) return verdict;
    final inserted = await MathConversion.insertEquation(
      editor,
      latex: recognition.latex,
      color: dominantColor(strokes),
      strokes: strokes,
      pageIndex: strokes.first.pageIndex,
      inkBounds: raster.bounds,
      shouldApply: () => generation == _generation && strokes.every(_isOnPage),
    );
    if (inserted) return .math;
    return generation == _generation ? .unsure : null;
  }

  /// Groups strokes whose [bounds] are close (see [joins]), so an
  /// equation's symbols, superscripts and fractions stay together but
  /// separate lines don't.
  ///
  /// The line height is the 75th percentile of the strokes' heights,
  /// since flat strokes like `-` and `=` would make the median too small.
  @visibleForTesting
  static List<List<int>> group(List<Rect> bounds) {
    if (bounds.isEmpty) return const [];
    final heights = bounds.map((b) => b.height).toList()..sort();
    final lineHeight = heights[heights.length * 3 ~/ 4].clamp(10.0, 150.0);

    final parent = List.generate(bounds.length, (i) => i);
    int root(int i) {
      while (parent[i] != i) {
        i = parent[i] = parent[parent[i]];
      }
      return i;
    }

    for (var i = 0; i < bounds.length; i++) {
      for (var j = i + 1; j < bounds.length; j++) {
        if (joins(bounds[i], bounds[j], lineHeight)) {
          parent[root(i)] = root(j);
        }
      }
    }
    final groups = <int, List<int>>{};
    for (var i = 0; i < bounds.length; i++) {
      (groups[root(i)] ??= []).add(i);
    }
    return groups.values.toList();
  }

  /// Whether strokes with bounds [a] and [b] belong together, given
  /// the handwriting's [lineHeight]:
  /// - within 0.6 line heights horizontally and 0.4 vertically, which
  ///   keeps superscripts and fractions together, or
  /// - on the same line (centers within half a line height) and within
  ///   1.2 line heights, since operators are often spaced out: `1 + 2 =`.
  static bool joins(Rect a, Rect b, double lineHeight) {
    final gapX = math.max(a.left, b.left) - math.min(a.right, b.right);
    final gapY = math.max(a.top, b.top) - math.min(a.bottom, b.bottom);
    if (gapX < lineHeight * 0.6 && gapY < lineHeight * 0.4) return true;
    return (a.center.dy - b.center.dy).abs() < lineHeight * 0.5 &&
        gapX < lineHeight * 1.2;
  }

  /// Whether strokes with bounds [a] and [b] look like the two bars of
  /// an `=`: both flat, about as long, and one above the other.
  @visibleForTesting
  static bool looksLikeEquals(Rect a, Rect b) {
    final shorter = math.min(a.width, b.width);
    final longer = math.max(a.width, b.width);
    if (shorter <= 0) return false;
    final overlap = math.min(a.right, b.right) - math.max(a.left, b.left);
    final apart = (a.center.dy - b.center.dy).abs();
    return a.height < a.width * 0.5 &&
        b.height < b.width * 0.5 &&
        shorter > longer * 0.5 &&
        overlap > shorter * 0.5 &&
        apart > longer * 0.1 &&
        apart < longer * 0.8;
  }

  /// Commands and characters that only math has.
  static const _mathSigns = {
    '=', '+', '-', '<', '>', '/', '^', '_', '|', //
    r'\times', r'\cdot', r'\div', r'\pm', r'\mp', r'\neq', r'\ne',
    r'\leq', r'\le', r'\geq', r'\ge', r'\approx', r'\equiv', r'\sim',
    r'\to', r'\rightarrow', r'\Rightarrow', r'\infty', r'\partial',
    r'\frac', r'\dfrac', r'\sqrt', r'\int', r'\sum', r'\prod', r'\lim',
    r'\sin', r'\cos', r'\tan', r'\log', r'\ln', r'\exp',
  };

  static final _atom = RegExp(r'\\[a-zA-Z]+|\\.|[^\s{}]');
  static final _letter = RegExp(r'^[a-zA-Z]$');

  /// Whether [recognition] is math worth converting without asking.
  ///
  /// TexTeller writes handwritten words as runs of letters ("hello",
  /// "meetingnotes"), so four letters in a row mean text. Math needs an
  /// operator or structure, at least three symbols, and confidence.
  @visibleForTesting
  static MathVerdict classify(MathRecognition recognition) {
    final latex = recognition.latex;
    if (latex.contains(r'\text')) return .text;
    final atoms = [for (final m in _atom.allMatches(latex)) m[0]!];
    var letters = 0;
    for (final atom in atoms) {
      letters = _letter.hasMatch(atom) ? letters + 1 : 0;
      if (letters >= 4) return .text;
    }
    if (atoms.length < 3 || !atoms.any(_mathSigns.contains)) return .unsure;
    if ((recognition.confidence ?? 0) < minConfidence) return .unsure;
    if (UncertainLatexController.uncertain(recognition.tokens).isNotEmpty) {
      return .unsure;
    }
    return .math;
  }

  /// The color covering the most of [strokes], by number of points.
  @visibleForTesting
  static Color dominantColor(List<Stroke> strokes) {
    final points = <Color, int>{};
    for (final stroke in strokes) {
      points.update(
        stroke.color,
        (n) => n + stroke.length,
        ifAbsent: () => stroke.length,
      );
    }
    return points.entries.reduce((a, b) => a.value >= b.value ? a : b).key;
  }
}
