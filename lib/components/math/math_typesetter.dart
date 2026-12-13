import 'package:flutter_math_fork/flutter_math.dart';
import 'package:flutter_math_fork/tex.dart';
import 'package:material_ui/material_ui.dart';

/// Typesets a LaTeX math expression.
///
/// This is the only file that imports `flutter_math_fork`, so the typesetting
/// package can be replaced by changing this file alone.
class MathTypesetter extends StatelessWidget {
  const new({
    super.key,
    required this.latex,
    this.fontSize = defaultFontSize,
    required this.color,
    this.onError,
  });

  /// The font size used when an equation is placed on a page.
  /// Equations are scaled to fit their box, so this mostly affects
  /// the resolution of the fallback PNG.
  static const double defaultFontSize = 32;

  final String latex;
  final double fontSize;
  final Color color;

  /// Built instead of the equation if [latex] can't be typeset.
  /// Defaults to showing the source text.
  final Widget Function(BuildContext context, String error)? onError;

  /// Returns null if [latex] can be typeset,
  /// or otherwise a description of the first error.
  static String? validate(String latex) {
    try {
      TexParser(latex, const TexParserSettings()).parse();
      return null;
    } on ParseException catch (e) {
      return e.message;
    } on FlutterMathException catch (e) {
      return e.messageWithType;
    } catch (e) {
      return '$e';
    }
  }

  @override
  Widget build(BuildContext context) {
    return Math.tex(
      latex,
      mathStyle: MathStyle.display,
      textStyle: TextStyle(fontSize: fontSize, color: color),
      // Page content must not grow with the system font size.
      textScaleFactor: 1,
      onErrorFallback: (error) =>
          onError?.call(context, error.messageWithType) ??
          Text(
            latex,
            style: TextStyle(fontSize: fontSize * 0.6, color: color),
          ),
    );
  }
}
