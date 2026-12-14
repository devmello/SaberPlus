enum CanvasBackgroundPattern(
  /// The pattern name used for serialization.
  /// Do not display this to the user: instead use [localizedName].
  final String name, {

  /// Whether this pattern has elements along the page edges that may need to be
  /// clipped.
  final bool requiresClipping = false,
}) {
  /// No background pattern
  none(''),

  /// College ruled paper (ltr): horizontal lines with one
  /// vertical line along the left margin
  collegeLtr('college'),

  /// College ruled paper (rtl): horizontal lines with one
  /// vertical line along the right margin
  collegeRtl('college-rtl'),

  /// Horizontal lines. This is the same as college ruled paper
  /// but without the vertical line
  lined('lined'),

  /// A grid of squares
  grid('grid', requiresClipping: true),

  /// A grid of dots. This is the same as "grid" except it has dots on the
  /// corners instead of the whole square border.
  dots('dots', requiresClipping: true),

  /// Music staffs
  staffs('staffs'),

  /// Music tablature
  ///
  /// Like staffs but with 6 lines instead of 5 (and 5 spaces instead of 4).
  tablature('tablature'),

  /// Cornell notes
  cornell('cornell'),

  // Fork: older versions of Saber don't know these names and show a
  // blank page instead (see [fromName]).

  /// Graph paper: a grid with a darker line every 5 squares
  graph('graph', requiresClipping: true),

  /// A grid with x and y axes through the middle of the page
  coordinate('coordinate', requiresClipping: true),

  /// Circles and rays around the middle of the page, for polar graphs
  polar('polar', requiresClipping: true),

  /// Dots on a grid of triangles, for isometric drawings
  isometric('isometric', requiresClipping: true),

  /// Handwriting practice: a top line, a dashed middle line and a
  /// baseline for each line of writing
  handwriting('handwriting'),

  /// Lines with a checkbox at the start of each
  checklist('checklist'),

  /// A week on a page: a box for each day and one for notes
  planner('planner');

  static CanvasBackgroundPattern fromName(String? name) {
    return values.firstWhere(
      (pattern) => pattern.name == name,
      orElse: () => CanvasBackgroundPattern.none,
    );
  }
}
