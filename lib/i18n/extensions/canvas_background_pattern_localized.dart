import 'package:saber/i18n/strings.g.dart';
import 'package:sbn/canvas_background_pattern.dart';

extension CanvasBackgroundPatternLocalized on CanvasBackgroundPattern {
  String get localizedName => switch (this) {
    .none => t.editor.menu.bgPatterns.none,
    .collegeLtr => t.editor.menu.bgPatterns.college,
    .collegeRtl => t.editor.menu.bgPatterns.collegeRtl,
    .lined => t.editor.menu.bgPatterns.lined,
    .grid => t.editor.menu.bgPatterns.grid,
    .dots => t.editor.menu.bgPatterns.dots,
    .staffs => t.editor.menu.bgPatterns.staffs,
    .tablature => t.editor.menu.bgPatterns.tablature,
    .cornell => t.editor.menu.bgPatterns.cornell,
    .graph => t.editor.menu.bgPatterns.graph,
    .coordinate => t.editor.menu.bgPatterns.coordinate,
    .polar => t.editor.menu.bgPatterns.polar,
    .isometric => t.editor.menu.bgPatterns.isometric,
    .handwriting => t.editor.menu.bgPatterns.handwriting,
    .checklist => t.editor.menu.bgPatterns.checklist,
    .planner => t.editor.menu.bgPatterns.planner,
  };
}
