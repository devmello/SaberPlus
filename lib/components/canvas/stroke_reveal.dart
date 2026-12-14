import 'dart:math';

import 'package:material_ui/material_ui.dart';
import 'package:saber/components/canvas/_stroke.dart';
import 'package:saber/data/math/selection_rasterizer.dart';

/// Shows strokes the app writes, like answers, as if they were being
/// written: they appear one after another, each drawn from left to right.
///
/// Only the drawing on screen is animated: the strokes are in the note,
/// whole, from the start.
abstract final class StrokeReveal {
  /// How long one stroke takes to appear.
  static const strokeDuration = Duration(milliseconds: 400);

  /// The longest the strokes of one [start] take to appear.
  static const maxDuration = Duration(milliseconds: 1600);

  static final _reveals = Expando<(_Reveal, int)>();
  static final _active = <_Reveal>{};

  /// Starts revealing [strokes] in order. [redraw] is called on every
  /// frame until they're all shown, and should repaint them.
  static void start(List<Stroke> strokes, VoidCallback redraw) {
    if (strokes.isEmpty) return;
    final reveal = _Reveal(strokes, redraw);
    for (final (i, stroke) in strokes.indexed) _reveals[stroke] = (reveal, i);
    _active.add(reveal);
    WidgetsBinding.instance.scheduleFrameCallback(_onFrame);
  }

  /// Whether [stroke] isn't fully shown yet.
  static bool isRevealing(Stroke stroke) => clipOf(stroke) != null;

  /// The part of [stroke] to draw, or null to draw all of it.
  static Rect? clipOf(Stroke stroke) {
    final entry = _reveals[stroke];
    if (entry == null) return null;
    final (reveal, index) = entry;
    if (!_active.contains(reveal)) return null;
    final shown = (reveal.progress * reveal.strokes.length - index).clamp(
      0.0,
      1.0,
    );
    if (shown >= 1) return null;
    final bounds = SelectionRasterizer.bounds([stroke])
        .inflate(stroke.options.size);
    return Rect.fromLTWH(
      bounds.left,
      bounds.top,
      bounds.width * shown,
      bounds.height,
    );
  }

  static Duration? _lastFrame;

  static void _onFrame(Duration timeStamp) {
    // Several reveals may have asked for the same frame
    if (timeStamp == _lastFrame) return;
    _lastFrame = timeStamp;
    for (final reveal in _active.toList()) {
      final started = reveal.started ??= timeStamp;
      final elapsed = timeStamp - started;
      reveal.progress = min(
        1,
        elapsed.inMicroseconds / reveal.duration.inMicroseconds,
      );
      if (reveal.progress >= 1) _active.remove(reveal);
      reveal.redraw();
    }
    if (_active.isNotEmpty) {
      WidgetsBinding.instance.scheduleFrameCallback(_onFrame);
    }
  }

  /// Stops all reveals, showing their strokes whole.
  @visibleForTesting
  static void reset() => _active.clear();
}

class _Reveal {
  new(this.strokes, this.redraw);

  final List<Stroke> strokes;
  final VoidCallback redraw;
  late final duration = Duration(
    microseconds: min(
      StrokeReveal.strokeDuration.inMicroseconds * strokes.length,
      StrokeReveal.maxDuration.inMicroseconds,
    ),
  );
  Duration? started;
  var progress = 0.0;
}
