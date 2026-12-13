import 'dart:io';

import 'package:bson/bson.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:golden_screenshot/golden_screenshot.dart';
import 'package:image/image.dart' as img;
import 'package:material_ui/material_ui.dart';
import 'package:saber/components/canvas/_asset_cache.dart';
import 'package:saber/components/canvas/canvas_image_dialog.dart';
import 'package:saber/components/canvas/image/editor_image.dart';
import 'package:saber/components/canvas/image/math_editor_image.dart';
import 'package:saber/components/scan/image_text_actions.dart';
import 'package:saber/components/scan/scan_to_note.dart';
import 'package:saber/data/editor/editor_core_info.dart';
import 'package:saber/data/editor/page.dart';
import 'package:saber/data/file_manager/file_manager.dart';
import 'package:saber/data/flavor_config.dart';
import 'package:saber/data/scan/image_text.dart';
import 'package:saber/data/scan/scan_backend.dart';
import 'package:saber/i18n/strings.g.dart';
import 'package:saber/pages/editor/editor.dart';

import 'utils/mock_scan.dart';
import 'utils/test_mock_channel_handlers.dart';

final _tmp = Directory('$tmpDir/saber-test-tmp');

Uint8List _jpg({int width = 60, int height = 80}) =>
    img.encodeJpg(img.Image(width: width, height: height));

/// Writes [count] scanned pages, like the scanner does.
List<String> _writeScans(int count) => [
  for (var i = 0; i < count; i++)
    (File('${_tmp.path}/scan_test_$i.jpg')
          ..createSync(recursive: true)
          ..writeAsBytesSync(_jpg()))
        .path,
];

PngEditorImage _photo(
  AssetCache assetCache, {
  int id = 1,
  String? ocr,
  Rect dstRect = const Rect.fromLTRB(100, 100, 300, 300),
  Uint8List? bytes,
}) => PngEditorImage(
  id: id,
  assetCache: assetCache,
  extension: '.jpg',
  imageProvider: MemoryImage(bytes ?? _jpg()),
  pageIndex: 0,
  pageSize: EditorPage.defaultSize,
  onMoveImage: null,
  onDeleteImage: null,
  onMiscChange: null,
  newImage: false,
  dstRect: dstRect,
  srcRect: const Rect.fromLTWH(0, 0, 60, 80),
  naturalSize: const Size(60, 80),
)..ocr = ocr;

/// Saves [coreInfo] to BSON and loads it back, like opening a saved note.
Future<(EditorCoreInfo, Map<String, dynamic>)> _saveAndLoad(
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
  return (loaded, json);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setupMockPathProvider();
  setupMockPrinting();
  FlavorConfig.setup();

  late MockPageScanner scanner;
  late MockImageTextRecognizer recognizer;
  setUp(() {
    _tmp.createSync(recursive: true);
    scanner = MockPageScanner();
    recognizer = MockImageTextRecognizer();
    ScanBackend.scanner = scanner;
    ScanBackend.textRecognizer = recognizer;
  });
  tearDown(() {
    ScanBackend.scanner = null;
    ScanBackend.textRecognizer = null;
  });

  Future<EditorState> pumpEditor(
    WidgetTester tester, {
    bool infinite = false,
  }) async {
    EditorImage.shouldLoadOutImmediately = true;
    addTearDown(() => EditorImage.shouldLoadOutImmediately = false);
    await tester.runAsync(FileManager.init);
    await tester.pumpWidget(
      TranslationProvider(
        child: ScreenshotApp(
          device: GoldenScreenshotDevices.androidTablet.device,
          home: Editor(infinite: infinite),
        ),
      ),
    );
    await tester.pump();
    final editor = tester.state<EditorState>(find.byType(Editor));
    addTearDown(editor.cancelAutosaveAndMarkSaved);
    return editor;
  }

  /// Runs [action], which shows a progress dialog while it does real IO.
  ///
  /// The dialog starts its task while it's built, in the test's fake time,
  /// so this alternates between real time (for the IO) and pumping frames.
  Future<T> runWithDialog<T>(
    WidgetTester tester,
    Future<T> Function() action,
  ) async {
    late Future<T> running;
    await tester.runAsync(() async {
      running = action(); // not awaited: it needs frames
    });
    var done = false;
    late T result;
    running.then((value) {
      result = value;
      done = true;
    });
    for (var i = 0; i < 300 && !done; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 10)),
      );
      await tester.pump(const Duration(milliseconds: 10));
    }
    expect(done, isTrue, reason: 'the action should finish');
    await tester.pumpAndSettle();
    return result;
  }

  String pageText(EditorState editor, [int pageIndex = 0]) =>
      editor.coreInfo.pages[pageIndex].quill.controller.document.toPlainText();

  group('ImageText.targetLine', () {
    // 40px lines: line k starts at 48 + 40k
    const lineHeight = 40;

    test('is just below the image', () {
      expect(
        ImageText.targetLine(
          imageRect: const Rect.fromLTRB(100, 100, 400, 300),
          pageHeight: 1400,
          lineHeight: lineHeight,
          lineCount: 3,
        ),
        7,
      );
      // An image ending exactly where a line starts
      expect(
        ImageText.targetLine(
          imageRect: const Rect.fromLTRB(100, 100, 400, 248),
          pageHeight: 1400,
          lineHeight: lineHeight,
          lineCount: 1,
        ),
        5,
      );
    });

    test("is at the image's top if the text doesn't fit below it", () {
      expect(
        ImageText.targetLine(
          imageRect: const Rect.fromLTRB(100, 1000, 400, 1380),
          pageHeight: 1400,
          lineHeight: lineHeight,
          lineCount: 2,
        ),
        23,
      );
    });

    test('is at the top of the page for a background', () {
      expect(
        ImageText.targetLine(
          imageRect: Offset.zero & EditorPage.defaultSize,
          pageHeight: EditorPage.defaultSize.height,
          lineHeight: lineHeight,
          lineCount: 30,
        ),
        0,
      );
    });

    test('has no page bottom on an infinite canvas', () {
      expect(
        ImageText.targetLine(
          imageRect: const Rect.fromLTRB(0, 5000, 400, 5248),
          pageHeight: null,
          lineHeight: lineHeight,
          lineCount: 100,
        ),
        130,
      );
      expect(
        ImageText.targetLine(
          imageRect: const Rect.fromLTRB(0, -900, 400, -100),
          pageHeight: null,
          lineHeight: lineHeight,
          lineCount: 1,
        ),
        0,
        reason: 'text starts at the origin',
      );
    });
  });

  test('ImageText.normalize', () {
    expect(ImageText.normalize('  Hello \r\n world \r\n\n'), 'Hello\nworld');
    expect(ImageText.normalize('a\rb'), 'a\nb');
    expect(ImageText.normalize(' \n '), '');
  });

  group('ImageText.hasTextActions', () {
    final assetCache = AssetCache();

    test('only for pictures', () {
      expect(ImageText.hasTextActions(_photo(assetCache)), isTrue);
      final equation = MathEditorImage(
        id: 2,
        assetCache: assetCache,
        imageProvider: MemoryImage(_jpg()),
        latex: 'x^2',
        pageIndex: 0,
        pageSize: EditorPage.defaultSize,
        onMoveImage: null,
        onDeleteImage: null,
        onMiscChange: null,
      );
      expect(ImageText.hasTextActions(equation), isFalse);
    });

    test('without recognition, only if the text is already known', () {
      ScanBackend.textRecognizer = MockImageTextRecognizer(isAvailable: false);
      expect(ImageText.hasTextActions(_photo(assetCache)), isFalse);
      expect(ImageText.hasTextActions(_photo(assetCache, ocr: '')), isFalse);
      expect(ImageText.hasTextActions(_photo(assetCache, ocr: 'Hi')), isTrue);
    });
  });

  group('Saved format', () {
    test('keeps the text on images and backgrounds', () async {
      final coreInfo = EditorCoreInfo(filePath: '/test');
      coreInfo.pages = [
        EditorPage(
          images: [
            _photo(coreInfo.assetCache, id: 1, ocr: 'Photo text'),
            _photo(coreInfo.assetCache, id: 2),
          ],
          backgroundImage: _photo(coreInfo.assetCache, id: 3, ocr: ''),
        ),
      ];

      final (loaded, json) = await _saveAndLoad(coreInfo);
      expect(json['v'], EditorCoreInfo.pagedSbnVersion, reason: 'unchanged');

      final page = loaded.pages.first;
      expect(page.images[0].ocr, 'Photo text');
      expect(page.images[1].ocr, isNull);
      expect(page.backgroundImage!.ocr, '');

      final imagesJson = (json['z'] as List).first['i'] as List;
      expect(imagesJson[0][EditorImage.ocrKey], 'Photo text');
      expect(
        (imagesJson[1] as Map).containsKey(EditorImage.ocrKey),
        isFalse,
        reason: 'images without text are saved as before',
      );
    });

    test('ignores a malformed text key', () {
      final json = _photo(AssetCache()).toJson(OrderedAssetCache())
        ..[EditorImage.ocrKey] = 42
        ..['a'] = null
        ..['b'] = _jpg().toList();
      final image = EditorImage.fromJson(
        json,
        inlineAssets: null,
        sbnPath: '/test',
        assetCache: AssetCache(),
      );
      expect(image, isA<PngEditorImage>());
      expect(image.ocr, isNull);
    });

    test('copies keep the text', () {
      final image = _photo(AssetCache(), ocr: 'Copied');
      expect(image.copy().ocr, 'Copied');
    });
  });

  group('Scan', () {
    testWidgets('adds the scans as new pages with their text', (tester) async {
      final editor = await pumpEditor(tester);
      final paths = await tester.runAsync(() async => _writeScans(2));
      scanner.paths = paths!;
      recognizer.text = '  Page text \n';

      final scanned = await runWithDialog(
        tester,
        () => ScanToNote.scan(editor),
      );

      expect(scanned, isTrue);
      expect(recognizer.paths, paths, reason: 'the original scans');
      final pages = editor.coreInfo.pages;
      expect(pages, hasLength(3), reason: 'two scans and the blank page');
      for (final page in pages.take(2)) {
        final background = page.backgroundImage!;
        expect(background, isA<PngEditorImage>());
        expect(background.ocr, 'Page text');
        expect(page.size.width / page.size.height, closeTo(60 / 80, 1e-9));
      }
      expect(pages[2].isEmpty, isTrue);
      expect(find.text(t.scan.addedPages(n: 2)), findsOneWidget);

      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 50)),
      );
      for (final path in paths) {
        expect(File(path).existsSync(), isFalse, reason: 'scanner copies');
      }

      // One undo step
      editor.undo();
      await tester.pumpAndSettle();
      expect(editor.coreInfo.pages, hasLength(1));
      expect(editor.history.canUndo, isFalse);
      editor.redo();
      await tester.pumpAndSettle();
      expect(editor.coreInfo.pages, hasLength(3));

      // Typing on the page after the scans is recorded for that page
      final lastPage = editor.coreInfo.pages[2];
      lastPage.quill.controller.replaceText(0, 0, 'typed', null);
      await tester.pump();
      editor.undo();
      await tester.pump();
      expect(pageText(editor, 2), '\n');

      final (loaded, _) = await tester.runAsync(
        () => _saveAndLoad(editor.coreInfo),
      ) as (EditorCoreInfo, Map<String, dynamic>);
      expect(loaded.pages[0].backgroundImage!.ocr, 'Page text');
    });

    testWidgets('adds scans after a last page that has content', (
      tester,
    ) async {
      final editor = await pumpEditor(tester);
      editor.coreInfo.pages.first.quill.controller.replaceText(
        0,
        0,
        'notes',
        null,
      );
      await tester.pump();
      expect(editor.coreInfo.pages, hasLength(2));
      editor.coreInfo.pages.removeLast(); // no blank page at the end

      final scans = await tester.runAsync(
        () => ScanToNote.loadPages(_writeScans(1)),
      );
      ScanToNote.addPages(editor, scans!);
      await tester.pumpAndSettle();

      final pages = editor.coreInfo.pages;
      expect(pages, hasLength(3));
      expect(pageText(editor), 'notes\n');
      expect(pages[1].backgroundImage, isNotNull);
      expect(pages[2].isEmpty, isTrue);
    });

    testWidgets('adds the scans as images on an infinite canvas', (
      tester,
    ) async {
      final editor = await pumpEditor(tester, infinite: true);
      scanner.paths = (await tester.runAsync(() async => _writeScans(2)))!;

      await runWithDialog(tester, () => ScanToNote.scan(editor));

      final page = editor.coreInfo.pages.single;
      expect(page.images, hasLength(2));
      final [first, second] = page.images;
      expect(first.ocr, 'Hello\nworld');
      expect(second.dstRect.top, greaterThan(first.dstRect.bottom));
      expect(first.dstRect.left, second.dstRect.left);
      expect(
        first.dstRect.width / first.dstRect.height,
        closeTo(60 / 80, 1e-9),
      );
      expect(find.text(t.scan.addedPages(n: 2)), findsNothing);

      editor.undo();
      await tester.pumpAndSettle();
      expect(page.images, isEmpty);
    });

    testWidgets('a cancelled scan changes nothing', (tester) async {
      final editor = await pumpEditor(tester);

      final scanned = await runWithDialog(
        tester,
        () => ScanToNote.scan(editor),
      );

      expect(scanned, isFalse);
      expect(scanner.scanCount, 1);
      expect(editor.coreInfo.pages, hasLength(1));
      expect(editor.history.canUndo, isFalse);
    });

    testWidgets('says when the scanner is unavailable', (tester) async {
      final editor = await pumpEditor(tester);
      scanner.error = const ScanException(.unavailable);

      await runWithDialog(tester, () => ScanToNote.scan(editor));

      expect(find.text(t.scan.unavailable), findsOneWidget);
      expect(editor.coreInfo.pages, hasLength(1));
    });

    testWidgets('is in the menu, with text buttons for a scanned page', (
      tester,
    ) async {
      final editor = await pumpEditor(tester);
      await tester.tap(find.byIcon(Icons.more_vert));
      await tester.pumpAndSettle();
      expect(find.text(t.scan.scan), findsOneWidget);
      expect(find.text(t.scan.copyText), findsNothing);
      Navigator.of(editor.context).pop();
      await tester.pumpAndSettle();

      final scans = await tester.runAsync(
        () => ScanToNote.loadPages(_writeScans(1)),
      );
      ScanToNote.addPages(editor, scans!);
      await tester.pumpAndSettle();
      expect(editor.currentPageIndex, 0);

      await tester.tap(find.byIcon(Icons.more_vert));
      await tester.pumpAndSettle();
      // With the test font, a label in the background image's existing
      // options overflows its tile by a pixel. That isn't part of this test.
      final error = tester.takeException();
      if (error != null) expect('$error', contains('overflowed'));
      expect(find.text(t.scan.copyText), findsOneWidget);
      expect(find.text(t.scan.insertText), findsOneWidget);

      await tester.tap(find.text(t.scan.insertText));
      await tester.pumpAndSettle();
      expect(pageText(editor), 'Hello\nworld\n', reason: 'top of the page');
    });

    testWidgets('keeps the scans if their text cannot be found', (
      tester,
    ) async {
      final editor = await pumpEditor(tester);
      scanner.paths = (await tester.runAsync(() async => _writeScans(1)))!;
      ScanBackend.textRecognizer = _FailingRecognizer();

      await runWithDialog(tester, () => ScanToNote.scan(editor));

      final background = editor.coreInfo.pages.first.backgroundImage!;
      expect(background.ocr, isNull, reason: 'can be found later');
    });
  });

  group('Image text actions', () {
    testWidgets('Insert as text puts the text below the image', (tester) async {
      final editor = await pumpEditor(tester);
      final image = _photo(
        editor.coreInfo.assetCache,
        id: editor.coreInfo.nextImageId++,
        ocr: 'Line one\nLine two',
        // 40px lines: line 7 is the first below the image
        dstRect: const Rect.fromLTRB(100, 100, 300, 300),
      );
      editor.coreInfo.pages.first.images.add(image);
      expect(editor.coreInfo.lineHeight, 40);

      await ImageTextActions.insertText(editor, image);
      await tester.pumpAndSettle();

      expect(pageText(editor), '${'\n' * 7}Line one\nLine two\n');
      expect(recognizer.paths, isEmpty, reason: 'the text was known');

      editor.undo();
      await tester.pumpAndSettle();
      expect(pageText(editor), '\n');
    });

    testWidgets('Copy text finds the text once and keeps it', (tester) async {
      final editor = await pumpEditor(tester);
      final image = _photo(
        editor.coreInfo.assetCache,
        id: editor.coreInfo.nextImageId++,
      )..onMiscChange = editor.autosaveAfterDelay;
      editor.coreInfo.pages.first.images.add(image);
      recognizer.text = 'Found text';

      String? clipboard;
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        (call) async {
          if (call.method == 'Clipboard.setData') {
            clipboard = (call.arguments as Map)['text'] as String;
          }
          return null;
        },
      );
      addTearDown(
        () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
          SystemChannels.platform,
          null,
        ),
      );

      await runWithDialog(
        tester,
        () => ImageTextActions.copyText(editor, image),
      );

      expect(clipboard, 'Found text');
      expect(image.ocr, 'Found text');
      expect(find.text(t.scan.textCopied), findsOneWidget);
      expect(
        editor.history.isCurrentStateSaved,
        isFalse,
        reason: 'the text needs saving',
      );
      expect(recognizer.paths, hasLength(1));
      expect(
        File(recognizer.paths.single).existsSync(),
        isFalse,
        reason: 'the temporary file is deleted',
      );

      // The second time, the kept text is used
      await runWithDialog(
        tester,
        () => ImageTextActions.copyText(editor, image),
      );
      expect(recognizer.paths, hasLength(1));
    });

    testWidgets('says when there is no text', (tester) async {
      final editor = await pumpEditor(tester);
      final image = _photo(editor.coreInfo.assetCache, ocr: '');
      editor.coreInfo.pages.first.images.add(image);

      await ImageTextActions.insertText(editor, image);
      await tester.pump();

      expect(find.text(t.scan.noText), findsOneWidget);
      expect(pageText(editor), '\n');
    });

    testWidgets('are in the image menu of pictures only', (tester) async {
      final editor = await pumpEditor(tester);
      final assetCache = editor.coreInfo.assetCache;

      Future<void> showMenu(EditorImage image) async {
        showDialog<void>(
          context: editor.context,
          builder: (context) => Dialog(
            child: CanvasImageDialog(
              filePath: '/test',
              image: image,
              redrawImage: () {},
              isBackground: false,
              toggleAsBackground: null,
              editor: editor,
            ),
          ),
        );
        await tester.pumpAndSettle();
      }

      await showMenu(_photo(assetCache));
      expect(find.text(t.scan.copyText), findsOneWidget);
      expect(find.text(t.scan.insertText), findsOneWidget);
      Navigator.of(editor.context).pop();
      await tester.pumpAndSettle();

      await showMenu(
        MathEditorImage(
          id: 9,
          assetCache: assetCache,
          imageProvider: MemoryImage(_jpg()),
          latex: 'x^2',
          pageIndex: 0,
          pageSize: EditorPage.defaultSize,
          onMoveImage: null,
          onDeleteImage: null,
          onMiscChange: null,
        ),
      );
      expect(find.text(t.scan.copyText), findsNothing);
    });
  });
}

class _FailingRecognizer implements ImageTextRecognizer {
  @override
  bool get isAvailable => true;

  @override
  Future<String> recognizeFile(String path) =>
      Future.error(const ScanException(.failed));
}
