import 'dart:convert';
import 'dart:typed_data';

import 'package:archive/archive.dart' show getCrc32;
import 'package:bson/bson.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:material_ui/material_ui.dart';
import 'package:saber/components/canvas/_asset_cache.dart';
import 'package:saber/components/canvas/image/editor_image.dart';
import 'package:saber/components/canvas/image/math_editor_image.dart';
import 'package:saber/components/math/math_typesetter.dart';
import 'package:saber/data/editor/editor_core_info.dart';
import 'package:saber/data/editor/page.dart';
import 'package:saber/data/flavor_config.dart';
import 'package:saber/data/math/png_text_chunk.dart';

const _latex = r'\int_0^1 x^2\,dx';
const _keyword = PngTextChunk.latexKeyword;

Uint8List _plainPng() => img.encodePng(img.Image(width: 40, height: 16));

MathEditorImage _equation({
  required AssetCache assetCache,
  String latex = _latex,
  Color color = const Color(0xFF1E88E5),
  Uint8List? png,
}) => MathEditorImage(
  id: 7,
  assetCache: assetCache,
  imageProvider: MemoryImage(
    png ?? PngTextChunk.write(_plainPng(), _keyword, latex),
  ),
  latex: latex,
  color: color,
  pageIndex: 0,
  pageSize: EditorPage.defaultSize,
  onMoveImage: null,
  onDeleteImage: null,
  onMiscChange: null,
  newImage: false,
  dstRect: const Rect.fromLTWH(120, 340, 260, 64),
  srcRect: const Rect.fromLTWH(0, 0, 40, 16),
  naturalSize: const Size(40, 16),
);

/// Saves [coreInfo] to BSON and loads it back, like opening a saved note.
/// The assets are passed inline instead of as separate files.
Future<(EditorCoreInfo, Map<String, dynamic>, List<Uint8List>)> _saveAndLoad(
  EditorCoreInfo coreInfo,
) async {
  final (bson, assets) = coreInfo.saveToBinary(currentPageIndex: null);
  final assetBytes = [
    for (var i = 0; i < assets.length; i++)
      Uint8List.fromList(await assets.getBytes(i)),
  ];
  final json = BsonCodec.deserialize(BsonBinary.from(bson));
  final loaded = EditorCoreInfo.fromJson(
    {...json, 'a': assetBytes},
    filePath: '/test',
    onlyFirstPage: false,
  );
  return (loaded, json, assetBytes);
}

void main() {
  FlavorConfig.setup();

  group('PngTextChunk', () {
    test('write then read returns the text', () {
      for (final text in [_latex, 'x² + ∫ αβ', '']) {
        final png = PngTextChunk.write(_plainPng(), _keyword, text);
        expect(PngTextChunk.read(png, _keyword), text);
      }
    });

    test('the result is still a valid PNG with correct CRCs', () {
      final original = _plainPng();
      final png = PngTextChunk.write(original, _keyword, _latex);

      final decoded = img.decodePng(png);
      expect(decoded, isNotNull);
      expect(decoded!.width, 40);
      expect(decoded.height, 16);

      final view = ByteData.sublistView(png);
      var offset = 8;
      final types = <String>[];
      while (offset < png.length) {
        final length = view.getUint32(offset);
        final typeAndData = png.sublist(offset + 4, offset + 8 + length);
        final crc = view.getUint32(offset + 8 + length);
        expect(crc, getCrc32(typeAndData), reason: 'chunk ${types.length}');
        types.add(ascii.decode(typeAndData.sublist(0, 4)));
        offset += 12 + length;
      }
      expect(offset, png.length);
      expect(types.first, 'IHDR');
      expect(types.last, 'IEND');
      expect(types.where((t) => t == 'iTXt'), hasLength(1));
      expect(types[types.length - 2], 'iTXt');
    });

    test('writing again replaces the chunk', () {
      var png = PngTextChunk.write(_plainPng(), _keyword, 'a');
      png = PngTextChunk.write(png, _keyword, 'b');
      expect(PngTextChunk.read(png, _keyword), 'b');
      final once = PngTextChunk.write(_plainPng(), _keyword, 'b');
      expect(png, once);
    });

    test('keeps chunks with other keywords', () {
      var png = PngTextChunk.write(_plainPng(), 'other', 'x');
      png = PngTextChunk.write(png, _keyword, 'y');
      expect(PngTextChunk.read(png, 'other'), 'x');
      expect(PngTextChunk.read(png, _keyword), 'y');
    });

    test('read returns null without the chunk or for invalid data', () {
      final png = _plainPng();
      expect(PngTextChunk.read(png, _keyword), isNull);
      expect(PngTextChunk.read(Uint8List(0), _keyword), isNull);
      expect(
        PngTextChunk.read(Uint8List.fromList(utf8.encode('GIF89a')), _keyword),
        isNull,
      );
      final withChunk = PngTextChunk.write(png, _keyword, _latex);
      final truncated = withChunk.sublist(0, withChunk.length - 20);
      expect(PngTextChunk.read(truncated, _keyword), isNull);
    });

    test('write throws for invalid PNGs', () {
      expect(
        () => PngTextChunk.write(Uint8List(3), _keyword, 'x'),
        throwsFormatException,
      );
    });
  });

  group('MathEditorImage serialization', () {
    test('toJson adds latex and latexColor to a normal PNG entry', () {
      final image = _equation(assetCache: AssetCache());
      final assets = OrderedAssetCache();
      final json = image.toJson(assets);

      expect(json['e'], '.png');
      expect(json['a'], 0);
      expect(json[MathEditorImage.latexKey], _latex);
      expect(json[MathEditorImage.colorKey], 0xFF1E88E5);
      expect(json['x'], 120);
      expect(json['w'], 260);
      expect(json['sw'], 40);
      expect(json['nw'], 40);
      expect(assets.length, 1);
    });

    test('round-trips through a saved note', () async {
      final coreInfo = EditorCoreInfo(filePath: '/test');
      final equation = _equation(assetCache: coreInfo.assetCache);
      final pngBytes = (equation.imageProvider as MemoryImage).bytes;
      coreInfo.pages = [
        EditorPage(images: [equation]),
      ];

      final (loaded, json, assetBytes) = await _saveAndLoad(coreInfo);

      expect(
        json['v'],
        EditorCoreInfo.pagedSbnVersion,
        reason: 'the note version is unchanged',
      );
      expect(loaded.readOnly, isFalse);
      final image = loaded.pages.first.images.single;
      expect(image, isA<MathEditorImage>());
      image as MathEditorImage;
      expect(image.latex, _latex);
      expect(image.color, const Color(0xFF1E88E5));
      expect(image.extension, '.png');
      expect(image.id, equation.id);
      expect(image.dstRect, equation.dstRect);
      expect(image.srcRect, equation.srcRect);
      expect(image.naturalSize, equation.naturalSize);
      expect(image.invertible, isTrue);
      expect(assetBytes.single, pngBytes);
    });

    test('a missing or invalid colour falls back to black', () {
      for (final color in [null, 'red']) {
        final json = _equation(
          assetCache: AssetCache(),
        ).toJson(OrderedAssetCache())..[MathEditorImage.colorKey] = color;
        final image = EditorImage.fromJson(
          json,
          inlineAssets: [_plainPng()],
          sbnPath: '/test',
          assetCache: AssetCache(),
        );
        expect((image as MathEditorImage).color, MathEditorImage.defaultColor);
      }
    });

    test('images without latex are still plain images', () {
      final json = _equation(
        assetCache: AssetCache(),
      ).toJson(OrderedAssetCache())..remove(MathEditorImage.latexKey);
      final image = EditorImage.fromJson(
        json,
        inlineAssets: [_plainPng()],
        sbnPath: '/test',
        assetCache: AssetCache(),
      );
      expect(image, isA<PngEditorImage>());
      expect(image, isNot(isA<MathEditorImage>()));
    });

    test('survives being re-saved by an older Saber version', () async {
      final coreInfo = EditorCoreInfo(filePath: '/test');
      final equation = _equation(assetCache: coreInfo.assetCache);
      final pngBytes = (equation.imageProvider as MemoryImage).bytes;
      coreInfo.pages = [
        EditorPage(images: [equation]),
      ];
      final (_, json, assetBytes) = await _saveAndLoad(coreInfo);

      // An older version has no MathEditorImage,
      // so it loads the entry as a PngEditorImage and saves it again.
      final imageJson =
          ((json['z'] as List).single as Map<String, dynamic>)['i'].single
              as Map<String, dynamic>;
      final oldVersionImage = PngEditorImage.fromJson(
        imageJson,
        inlineAssets: assetBytes,
        sbnPath: '/test',
        assetCache: AssetCache(),
      );
      final oldVersionAssets = OrderedAssetCache();
      final resaved = oldVersionImage.toJson(oldVersionAssets);
      expect(resaved.containsKey(MathEditorImage.latexKey), isFalse);
      expect(resaved.containsKey(MathEditorImage.colorKey), isFalse);
      final resavedPng = Uint8List.fromList(
        await oldVersionAssets.getBytes(resaved['a'] as int),
      );
      expect(resavedPng, pngBytes, reason: 'the PNG is kept byte-for-byte');

      // This version then loads it as a plain image...
      final reloaded = EditorImage.fromJson(
        resaved,
        inlineAssets: [resavedPng],
        sbnPath: '/test',
        assetCache: AssetCache(),
      );
      expect(reloaded, isNot(isA<MathEditorImage>()));
      expect(reloaded.dstRect, equation.dstRect);
      // ...but the LaTeX can still be recovered from the PNG.
      expect(PngTextChunk.read(resavedPng, _keyword), _latex);
    });

    test('copy keeps the equation', () {
      final equation = _equation(assetCache: AssetCache());
      final copy = equation.copy();
      expect(copy, isA<MathEditorImage>());
      expect(copy.latex, equation.latex);
      expect(copy.color, equation.color);
      expect(copy.imageProvider, equation.imageProvider);
      expect(copy.dstRect, equation.dstRect);
      expect(copy.newImage, isTrue);
    });
  });

  group('MathEditorImage rendering', () {
    Future<void> pumpImage(WidgetTester tester, MathEditorImage image) =>
        tester.pumpWidget(
          MaterialApp(
            home: Center(
              child: SizedBox.fromSize(
                size: image.dstRect.size,
                child: Builder(
                  builder: (context) => image.buildImageWidget(
                    context: context,
                    overrideBoxFit: null,
                    isBackground: false,
                    invert: false,
                  ),
                ),
              ),
            ),
          ),
        );

    testWidgets('typesets the LaTeX live', (tester) async {
      await pumpImage(tester, _equation(assetCache: AssetCache()));
      expect(find.byType(MathTypesetter), findsOneWidget);
      expect(find.byType(Image), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets('shows the PNG if the LaTeX is invalid', (tester) async {
      await pumpImage(
        tester,
        _equation(assetCache: AssetCache(), latex: r'\frac{a'),
      );
      expect(find.byType(MathTypesetter), findsNothing);
      expect(find.byType(Image), findsOneWidget);
    });
  });
}
