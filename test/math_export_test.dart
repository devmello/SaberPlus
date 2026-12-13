import 'dart:convert';
import 'dart:ui' as ui;

import 'package:flutter_test/flutter_test.dart';
import 'package:golden_screenshot/golden_screenshot.dart';
import 'package:material_ui/material_ui.dart';
import 'package:saber/components/canvas/image/editor_image.dart';
import 'package:saber/components/canvas/image/math_editor_image.dart';
import 'package:saber/components/math/math_conversion.dart';
import 'package:saber/data/editor/editor_core_info.dart';
import 'package:saber/data/editor/editor_exporter.dart';
import 'package:saber/data/editor/page.dart';
import 'package:saber/data/flavor_config.dart';
import 'package:saber/i18n/strings.g.dart';

/// Checks that equations appear in exports, which rasterize each page.
void main() {
  FlavorConfig.setup();
  EditorImage.shouldLoadOutImmediately = true;

  const dstRect = Rect.fromLTWH(100, 120, 300, 100);
  const red = Color(0xFFE53935);

  Future<EditorCoreInfo> noteWithEquation(WidgetTester tester) async {
    final rendered = (await tester.runAsync(
      () => MathConversion.renderEquation(r'\frac{x}{2}', red),
    ))!;
    final coreInfo = EditorCoreInfo(filePath: '/math_export_test');
    coreInfo.pages = [
      EditorPage(
        images: [
          MathEditorImage(
            id: 0,
            assetCache: coreInfo.assetCache,
            imageProvider: MemoryImage(rendered.png),
            latex: r'\frac{x}{2}',
            color: red,
            pageIndex: 0,
            pageSize: EditorPage.defaultSize,
            onMoveImage: null,
            onDeleteImage: null,
            onMiscChange: null,
            newImage: false,
            dstRect: dstRect,
            srcRect: Offset.zero & rendered.pixelSize,
            naturalSize: rendered.pixelSize,
          ),
        ],
      ),
    ];
    return coreInfo;
  }

  testGoldens('equations are drawn when a page is rasterized', (tester) async {
    final coreInfo = await noteWithEquation(tester);
    const pixelRatio = 2.0;
    final pixels = (await tester.runAsync(() async {
      final image = await EditorExporter.screenshotPage(
        coreInfo: coreInfo,
        pageIndex: 0,
        pixelRatio: pixelRatio,
      );
      final bytes = await image.toByteData(format: ui.ImageByteFormat.rawRgba);
      final width = image.width;
      image.dispose();
      return (bytes: bytes!, width: width);
    }))!;

    bool isReddish(int x, int y) {
      final i = (y * pixels.width + x) * 4;
      final r = pixels.bytes.getUint8(i);
      final g = pixels.bytes.getUint8(i + 1);
      final b = pixels.bytes.getUint8(i + 2);
      return r > 150 && g < 120 && b < 120;
    }

    int countReddish(Rect rect) {
      var count = 0;
      for (var y = rect.top.round(); y < rect.bottom.round(); y++) {
        for (var x = rect.left.round(); x < rect.right.round(); x++) {
          if (isReddish(x, y)) count++;
        }
      }
      return count;
    }

    final inside = dstRect * pixelRatio;
    expect(
      countReddish(inside),
      greaterThan(100),
      reason: 'the equation is drawn in its ink colour',
    );
    final outside = dstRect.translate(0, 300) * pixelRatio;
    expect(countReddish(outside), 0);
  });

  testGoldens('PDF export includes the rasterized page', (tester) async {
    final coreInfo = await noteWithEquation(tester);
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
    final pdfBytes = (await tester.runAsync(() async {
      final doc = await EditorExporter.generatePdf(coreInfo, context);
      return doc.save();
    }))!;
    final pdf = latin1.decode(pdfBytes);
    expect(pdf, startsWith('%PDF'));
    expect(pdf, contains('/Image'), reason: 'the page screenshot');
  });
}

extension on Rect {
  Rect operator *(double scale) =>
      Rect.fromLTRB(left * scale, top * scale, right * scale, bottom * scale);
}
