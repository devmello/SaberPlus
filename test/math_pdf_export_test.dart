import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:perfect_freehand/perfect_freehand.dart';
import 'package:saber/components/canvas/_stroke.dart';
import 'package:saber/components/canvas/image/editor_image.dart';
import 'package:saber/components/canvas/image/math_editor_image.dart';
import 'package:saber/components/math/math_pdf_export.dart';
import 'package:saber/data/editor/editor_core_info.dart';
import 'package:saber/data/editor/editor_exporter.dart';
import 'package:saber/data/editor/page.dart';
import 'package:saber/data/flavor_config.dart';
import 'package:saber/data/math/math_lines.dart';
import 'package:saber/i18n/strings.g.dart';

void main() {
  FlavorConfig.setup();
  EditorImage.shouldLoadOutImmediately = true;

  Stroke strokeAt(EditorPage page, Offset from, Offset to) =>
      Stroke(
          color: Stroke.defaultColor,
          pressureEnabled: Stroke.defaultPressureEnabled,
          options: StrokeOptions(size: 5),
          pageIndex: 0,
          page: page,
          toolId: .fountainPen,
        )
        ..addPoint(from)
        ..addPoint(to);

  /// A note with `12×4=` written at (100, 100), the answer 48 after it,
  /// and an unrelated stroke further down.
  ({EditorCoreInfo coreInfo, MathNoteLine line, Stroke other}) note() {
    final coreInfo = EditorCoreInfo(filePath: '/math_pdf_export_test');
    final page = EditorPage();
    final ink = [
      strokeAt(page, const Offset(100, 100), const Offset(200, 140)),
      strokeAt(page, const Offset(220, 100), const Offset(300, 140)),
    ];
    final answer = [
      strokeAt(page, const Offset(320, 100), const Offset(380, 140)),
    ];
    final other = strokeAt(
      page,
      const Offset(100, 600),
      const Offset(300, 640),
    );
    page.strokes.addAll([...ink, ...answer, other]);
    final line = MathNoteLine(
      strokes: ink,
      latex: r'12\times4=',
      answer: answer,
      shown: '48',
    );
    MathNoteLines.of(page).add(line);
    coreInfo.pages = [page];
    return (coreInfo: coreInfo, line: line, other: other);
  }

  group('MathPdfExport', () {
    test('adds the answer to the LaTeX', () {
      final (:coreInfo, :line, other: _) = note();
      expect(MathPdfExport.latexOf(line), r'12\times4=48');

      final page = coreInfo.pages.first;
      final solved = MathNoteLine(
        strokes: [page.strokes.first],
        latex: '2x+3=7',
        answer: [page.strokes.last],
        shown: 'x = 2',
      );
      expect(MathPdfExport.latexOf(solved), r'2x+3=7\qquad x = 2');

      final definition = MathNoteLine(
        strokes: [page.strokes.first],
        latex: 'x=5',
      );
      expect(MathPdfExport.latexOf(definition), 'x=5');
    });

    test('knows which notes have math', () {
      expect(MathPdfExport.hasMath(note().coreInfo), isTrue);

      final empty = EditorCoreInfo(filePath: '/empty')..pages = [EditorPage()];
      expect(MathPdfExport.hasMath(empty), isFalse);

      // A line whose strokes were erased isn't exported
      final (:coreInfo, :line, other: _) = note();
      coreInfo.pages.first.strokes.removeWhere(line.strokes.contains);
      expect(MathPdfExport.hasMath(coreInfo), isFalse);
    });

    test('puts invisible LaTeX over the math', () {
      final page = note().coreInfo.pages.first;
      final math = MathPdfExport.latexOn(page);
      expect(math, hasLength(1));
      expect(math.single.latex, r'12\times4=48');
      expect(
        math.single.bounds.left,
        lessThan(100),
        reason: 'it covers the ink',
      );
      expect(
        math.single.bounds.right,
        greaterThan(320),
        reason: 'and the answer, which starts at x = 320',
      );

      expect(MathPdfExport.invisibleLatex(page), [isA<pw.Positioned>()]);
      expect(
        MathPdfExport.invisibleLatex(
          page,
          region: const Rect.fromLTWH(0, 500, 1000, 500),
        ),
        isEmpty,
        reason: 'math outside the exported region is left out',
      );
    });

    testWidgets('typesets a copy, leaving the note alone', (tester) async {
      final (:coreInfo, :line, :other) = note();
      final page = coreInfo.pages.first;
      final typeset = (await tester.runAsync(
        () => MathPdfExport.typeset(coreInfo),
      ))!;

      final copy = typeset.pages.single;
      expect(copy.strokes, [other], reason: 'ink and answer are replaced');
      final equation = copy.images.single as MathEditorImage;
      expect(equation.latex, r'12\times4=48');
      expect(equation.newImage, isFalse, reason: 'not drawn as selected');
      expect(
        equation.dstRect.left,
        lessThan(100),
        reason: 'the equation starts where the ink starts',
      );

      expect(page.strokes, hasLength(4), reason: 'the note is unchanged');
      expect(page.images, isEmpty);
      expect(MathNoteLines.of(page), [line]);
    });

    testWidgets('exports a PDF in each mode', (tester) async {
      late BuildContext context;
      await tester.pumpWidget(
        TranslationProvider(
          child: MaterialApp(
            home: Builder(
              builder: (c) {
                context = c;
                return const SizedBox();
              },
            ),
          ),
        ),
      );
      for (final math in PdfMath.values) {
        final coreInfo = note().coreInfo;
        final bytes = (await tester.runAsync(() async {
          final doc = await EditorExporter.generatePdf(
            coreInfo,
            context,
            math: math,
          );
          return doc.save();
        }))!;
        final pdf = latin1.decode(bytes);
        expect(pdf, startsWith('%PDF'), reason: '$math');
        expect(
          pdf.contains('/Font'),
          math == .hiddenLatex,
          reason: 'only hidden LaTeX adds text to $math',
        );
      }
    });
  });
}
