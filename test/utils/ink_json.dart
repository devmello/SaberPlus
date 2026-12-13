import 'package:material_ui/material_ui.dart';
import 'package:perfect_freehand/perfect_freehand.dart';
import 'package:saber/components/canvas/_stroke.dart';
import 'package:sbn/has_size.dart';

/// The saved form of a letter-sized zigzag stroke, 20 wide and 30 tall,
/// with its top-left at [x], [top].
Map<String, dynamic> letterJson(double x, double top, {int page = 0}) {
  final stroke = Stroke(
    color: Stroke.defaultColor,
    pressureEnabled: false,
    options: StrokeOptions(size: 3),
    pageIndex: page,
    page: const HasSize(Size(1000, 1400)),
    toolId: .fountainPen,
  );
  const corners = [Offset.zero, Offset(10, 30), Offset(20, 0)];
  for (var i = 1; i < corners.length; i++) {
    for (var j = 0; j <= 5; j++) {
      stroke.addPoint(Offset.lerp(corners[i - 1], corners[i], j / 5)!);
    }
  }
  stroke.shift(Offset(x, top));
  return stroke.toJson();
}

/// The saved form of a word of [letters] letters, see [letterJson].
List<Map<String, dynamic>> wordJson(double x, double top, int letters) => [
  for (var i = 0; i < letters; i++) letterJson(x + i * 25, top),
];
