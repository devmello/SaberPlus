import 'dart:typed_data';

import 'package:bson/bson.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:golden_screenshot/golden_screenshot.dart';
import 'package:image/image.dart' as img;
import 'package:material_ui/material_ui.dart';
import 'package:saber/components/canvas/_asset_cache.dart';
import 'package:saber/components/canvas/canvas_image.dart';
import 'package:saber/components/canvas/image/editor_image.dart';
import 'package:saber/components/canvas/image/table_editor_image.dart';
import 'package:saber/components/canvas/invert_widget.dart';
import 'package:saber/components/tables/table_edit_dialog.dart';
import 'package:saber/components/tables/table_editing.dart';
import 'package:saber/data/editor/editor_core_info.dart';
import 'package:saber/data/editor/editor_history.dart';
import 'package:saber/data/editor/page.dart';
import 'package:saber/data/file_manager/file_manager.dart';
import 'package:saber/data/flavor_config.dart';
import 'package:saber/data/math/png_text_chunk.dart';
import 'package:saber/data/tables/table_data.dart';
import 'package:saber/data/tools/select.dart';
import 'package:saber/i18n/strings.g.dart';
import 'package:saber/pages/editor/editor.dart';

import 'utils/test_mock_channel_handlers.dart';

final _table = TableData(
  cells: [
    ['Name', 'Age'],
    ['Ann', '5'],
    ['Bob', ''],
  ],
  headerRow: true,
);

Uint8List _plainPng() => img.encodePng(img.Image(width: 40, height: 30));

/// A PNG holding [table] like a rendered one, without rendering.
Uint8List _pngWith(TableData table) => PngTextChunk.write(
  _plainPng(),
  TableEditorImage.pngKeyword,
  table.encode(),
);

TableEditorImage _tableImage({
  required AssetCache assetCache,
  TableData? table,
  Uint8List? png,
  int id = 4,
}) => TableEditorImage(
  id: id,
  assetCache: assetCache,
  imageProvider: MemoryImage(png ?? _pngWith(table ?? _table)),
  table: table ?? _table,
  pageIndex: 0,
  pageSize: EditorPage.defaultSize,
  onMoveImage: null,
  onDeleteImage: null,
  onMiscChange: null,
  newImage: false,
  dstRect: const Rect.fromLTWH(100, 300, 200, 150),
  srcRect: const Rect.fromLTWH(0, 0, 40, 30),
  naturalSize: const Size(40, 30),
);

/// Saves [coreInfo] to BSON and loads it back, like opening a saved note.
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

Future<EditorState> _pumpEditor(
  WidgetTester tester, {
  bool infinite = false,
}) async {
  setupMockPathProvider();
  setupMockPrinting();
  setupMockWindowManager();
  FlavorConfig.setup();
  EditorImage.shouldLoadOutImmediately = true;
  addTearDown(() => EditorImage.shouldLoadOutImmediately = false);
  await tester.runAsync(FileManager.init);

  await tester.pumpWidget(
    TranslationProvider(
      child: ScreenshotApp(
        device: GoldenScreenshotDevices.androidPhone.device,
        home: Editor(infinite: infinite),
      ),
    ),
  );
  final editor = tester.state<EditorState>(find.byType(Editor));
  addTearDown(editor.cancelAutosaveAndMarkSaved);
  addTearDown(Select.currentSelect.unselect);
  final previousTool = editor.currentTool;
  addTearDown(() => editor.currentTool = previousTool);
  await tester.pump(); // with the note loaded
  return editor;
}

/// Lets rendering (which needs real async) finish, then builds frames.
Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 3; i++) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 200)),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
  }
}

Finder _cellField(int index) => find
    .descendant(
      of: find.byType(TableEditDialog),
      matching: find.byType(TextField),
    )
    .at(index);

void main() {
  FlavorConfig.setup();

  group('TableData', () {
    test('round-trips through JSON and the PNG text', () {
      expect(_table.toJson(), {
        'c': [
          ['Name', 'Age'],
          ['Ann', '5'],
          ['Bob', ''],
        ],
        'h': true,
      });
      expect(TableData.fromJson(_table.toJson()), _table);
      expect(TableData.decode(_table.encode()), _table);
      expect(_table.rows, 3);
      expect(_table.columns, 2);
    });

    test('reads damaged tables as well as it can', () {
      final table = TableData.fromJson({
        'c': [
          ['a'],
          ['b', 2, 'c'],
        ],
      })!;
      expect(table.cells, [
        ['a', '', ''],
        ['b', '', 'c'],
      ]);
      expect(table.headerRow, isFalse);
    });

    test('rejects what is not a table', () {
      for (final json in [
        null,
        'table',
        <String, dynamic>{},
        {'c': []},
        {'c': 'x'},
        {
          'c': [<String>[]],
        },
        {
          'c': [1],
        },
      ]) {
        expect(TableData.fromJson(json), isNull, reason: '$json');
      }
      expect(TableData.decode('{'), isNull);
    });

    test('blank tables and equality', () {
      final blank = TableData.blank(2, 3, headerRow: true);
      expect(blank.cells, [
        ['', '', ''],
        ['', '', ''],
      ]);
      expect(blank, TableData.blank(2, 3, headerRow: true));
      expect(blank.hashCode, TableData.blank(2, 3, headerRow: true).hashCode);
      expect(blank, isNot(TableData.blank(2, 3)));
      expect(blank, isNot(TableData.blank(3, 2, headerRow: true)));
    });
  });

  group('TableEditorImage serialization', () {
    test('toJson adds the table to a normal PNG entry', () {
      final assets = OrderedAssetCache();
      final json = _tableImage(assetCache: AssetCache()).toJson(assets);
      expect(json['e'], '.png');
      expect(json['a'], 0);
      expect(json['x'], 100);
      expect(json['w'], 200);
      expect(json[TableEditorImage.tableKey], _table.toJson());
      expect(assets.length, 1);
    });

    test('round-trips through a saved note', () async {
      final coreInfo = EditorCoreInfo(filePath: '/test');
      final table = _tableImage(assetCache: coreInfo.assetCache);
      final png = (table.imageProvider as MemoryImage).bytes;
      coreInfo.pages = [
        EditorPage(images: [table]),
      ];

      final (loaded, json, assetBytes) = await _saveAndLoad(coreInfo);
      expect(
        json['v'],
        EditorCoreInfo.pagedSbnVersion,
        reason: 'the note version is unchanged',
      );
      final image = loaded.pages.first.images.single;
      expect(image, isA<TableEditorImage>());
      image as TableEditorImage;
      expect(image.table, _table);
      expect(image.extension, '.png');
      expect(image.id, table.id);
      expect(image.dstRect, table.dstRect);
      expect(image.srcRect, table.srcRect);
      expect(image.invertible, isTrue);
      expect(assetBytes.single, png);
    });

    test('a damaged table entry loads as a plain image', () {
      final json = _tableImage(
        assetCache: AssetCache(),
      ).toJson(OrderedAssetCache())..[TableEditorImage.tableKey] = {'c': 3};
      final image = EditorImage.fromJson(
        json,
        inlineAssets: [_plainPng()],
        sbnPath: '/test',
        assetCache: AssetCache(),
      );
      expect(image, isA<PngEditorImage>());
      expect(image, isNot(isA<TableEditorImage>()));
    });

    test('survives being re-saved by an older Saber version', () async {
      final coreInfo = EditorCoreInfo(filePath: '/test');
      final table = _tableImage(assetCache: coreInfo.assetCache);
      final png = (table.imageProvider as MemoryImage).bytes;
      coreInfo.pages = [
        EditorPage(images: [table]),
      ];
      final (_, json, assetBytes) = await _saveAndLoad(coreInfo);

      // An older version loads the entry as a plain PNG and saves it again.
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
      expect(resaved.containsKey(TableEditorImage.tableKey), isFalse);
      final resavedPng = Uint8List.fromList(
        await oldVersionAssets.getBytes(resaved['a'] as int),
      );
      expect(resavedPng, png, reason: 'the picture is kept byte-for-byte');

      // This version then loads it as a plain image...
      final reloaded = EditorImage.fromJson(
        resaved,
        inlineAssets: [resavedPng],
        sbnPath: '/test',
        assetCache: AssetCache(),
      );
      expect(reloaded, isNot(isA<TableEditorImage>()));
      expect(reloaded.dstRect, table.dstRect);
      // ...but the table can still be recovered from the PNG.
      expect(await TableEditing.tableOf(reloaded), _table);
    });

    test('tableOf is null for other images', () async {
      final png = PngEditorImage(
        id: 1,
        extension: '.png',
        assetCache: AssetCache(),
        imageProvider: MemoryImage(_plainPng()),
        pageIndex: 0,
        pageSize: EditorPage.defaultSize,
        onMoveImage: null,
        onDeleteImage: null,
        onMiscChange: null,
      );
      expect(await TableEditing.tableOf(png), isNull);
    });

    test('copy keeps the table', () {
      final table = _tableImage(assetCache: AssetCache());
      final copy = table.copy();
      expect(copy, isA<TableEditorImage>());
      expect(copy.table, table.table);
      expect(copy.imageProvider, table.imageProvider);
      expect(copy.dstRect, table.dstRect);
      expect(copy.newImage, isTrue);
    });
  });

  group('TableEditing.placeTable', () {
    test('centers the table where the user is looking', () {
      final rect = TableEditing.placeTable(
        size: const Size(300, 100),
        center: const Offset(500, 600),
        pageSize: EditorPage.defaultSize,
      );
      expect(
        rect,
        Rect.fromCenter(
          center: const Offset(500, 600),
          width: 300,
          height: 100,
        ),
      );
    });

    test('keeps the table within the page, scaled to fit', () {
      final rect = TableEditing.placeTable(
        size: const Size(2000, 100),
        center: const Offset(900, -50),
        pageSize: const Size(1000, 1400),
      );
      expect(rect, const Rect.fromLTWH(0, 0, 1000, 50));
    });

    test('goes below what is on the page instead of covering it', () {
      final rect = TableEditing.placeTable(
        size: const Size(300, 100),
        center: const Offset(500, 600),
        pageSize: const Size(1000, 1400),
        content: const [
          Rect.fromLTRB(400, 550, 700, 650),
          Rect.fromLTRB(100, 100, 200, 800),
        ],
      );
      expect(rect, const Rect.fromLTWH(350, 840, 300, 100));
    });

    test('stays centered when nothing is in the way', () {
      final rect = TableEditing.placeTable(
        size: const Size(300, 100),
        center: const Offset(500, 600),
        pageSize: const Size(1000, 1400),
        content: const [Rect.fromLTRB(0, 0, 1000, 200)],
      );
      expect(rect.center, const Offset(500, 600));
    });

    test('covers the content if there is no room below it', () {
      final rect = TableEditing.placeTable(
        size: const Size(300, 100),
        center: const Offset(500, 600),
        pageSize: const Size(1000, 1400),
        content: const [Rect.fromLTRB(400, 550, 700, 1350)],
      );
      expect(rect.center, const Offset(500, 600));
    });

    test('is not clamped on an infinite canvas', () {
      final rect = TableEditing.placeTable(
        size: const Size(2000, 100),
        center: const Offset(-5000, -3000),
        pageSize: .infinite,
      );
      expect(rect.center, const Offset(-5000, -3000));
      expect(rect.size, const Size(2000, 100));
    });
  });

  group('Rendering', () {
    testWidgets('renderTable makes a PNG of the table holding its data', (
      tester,
    ) async {
      await tester.runAsync(() => loadAppFonts(onlyLoadTheseFonts: {'Neucha'}));
      final rendered = (await tester.runAsync(
        () => TableEditing.renderTable(_table),
      ))!;
      final decoded = img.decodePng(rendered.png)!;
      expect(decoded.width, rendered.pixelSize.width);
      expect(decoded.height, rendered.pixelSize.height);
      expect(rendered.pixelSize / TableEditing.pixelRatio, rendered.size);
      expect(
        TableData.decode(
          PngTextChunk.read(rendered.png, TableEditorImage.pngKeyword)!,
        ),
        _table,
      );
      expect(decoded.getPixel(2, decoded.height ~/ 2).a, 255, reason: 'border');
      expect(
        decoded.getPixel(12, decoded.height - 12).a,
        0,
        reason: 'transparent background',
      );

      final wider = (await tester.runAsync(
        () => TableEditing.renderTable(
          TableData(
            cells: [
              ['Name', 'Age'],
              ['Annabelle Smith-Jones', '5'],
              ['Bob', ''],
            ],
            headerRow: true,
          ),
        ),
      ))!;
      expect(wider.size.width, greaterThan(rendered.size.width));
      expect(wider.size.height, rendered.size.height);
    });

    testWidgets('big tables are scaled down to the largest PNG', (
      tester,
    ) async {
      final rendered = (await tester.runAsync(
        () => TableEditing.renderTable(
          TableData.blank(TableData.maxRows, TableData.maxColumns),
        ),
      ))!;
      expect(
        rendered.pixelSize.longestSide,
        closeTo(TableEditing.maxPngSide, 2),
      );
      expect(
        rendered.size.longestSide,
        greaterThan(TableEditing.maxPngSide / 3),
      );
    });

    Future<void> pumpImage(
      WidgetTester tester,
      TableEditorImage image, {
      bool invert = false,
    }) => tester.pumpWidget(
      MaterialApp(
        home: Center(
          child: SizedBox.fromSize(
            size: image.dstRect.size,
            child: Builder(
              builder: (context) => image.buildImageWidget(
                context: context,
                overrideBoxFit: null,
                isBackground: false,
                invert: invert,
              ),
            ),
          ),
        ),
      ),
    );

    testWidgets('lays the table out live', (tester) async {
      await pumpImage(tester, _tableImage(assetCache: AssetCache()));
      expect(find.text('Name'), findsOneWidget);
      expect(find.text('Ann'), findsOneWidget);
      expect(find.byType(Image), findsNothing);
      expect(find.byType(ColorFiltered), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets('is inverted in dark mode', (tester) async {
      await pumpImage(
        tester,
        _tableImage(assetCache: AssetCache()),
        invert: true,
      );
      expect(
        find.descendant(
          of: find.byType(InvertWidget),
          matching: find.text('Bob'),
        ),
        findsOneWidget,
      );
      expect(find.byType(ColorFiltered), findsOneWidget);
    });
  });

  group('TableEditDialog', () {
    Future<TableData? Function()> open(
      WidgetTester tester,
      TableData table,
    ) async {
      TableData? result;
      await tester.pumpWidget(
        TranslationProvider(
          child: MaterialApp(
            home: Builder(
              builder: (context) => TextButton(
                onPressed: () async => result = await TableEditDialog.open(
                  context,
                  table: table,
                  confirmLabel: 'OK',
                ),
                child: const Text('open'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      return () => result;
    }

    testWidgets('edits cells and saves', (tester) async {
      final result = await open(tester, _table);
      expect(find.byType(TextField), findsNWidgets(6));
      expect(find.text('Ann'), findsOneWidget);
      await tester.enterText(_cellField(5), '7');
      await tester.tap(find.text('OK'));
      await tester.pumpAndSettle();
      expect(result()!.cells.last, ['Bob', '7']);
      expect(result()!.headerRow, isTrue);
    });

    testWidgets('adds and deletes rows and columns at the focused cell', (
      tester,
    ) async {
      final result = await open(tester, _table);
      await tester.tap(_cellField(2)); // Ann
      await tester.pump();

      await tester.tap(find.text(t.tables.editor.addRow));
      await tester.pump();
      await tester.tap(find.text(t.tables.editor.addColumn));
      await tester.pump();
      expect(find.byType(TextField), findsNWidgets(12));
      await tester.enterText(_cellField(7), 'new'); // row 3, column 2
      await tester.tap(find.text(t.tables.headerRow));
      await tester.pump();
      await tester.tap(find.text('OK'));
      await tester.pumpAndSettle();
      expect(result()!.cells, [
        ['Name', '', 'Age'],
        ['Ann', '', '5'],
        ['', 'new', ''],
        ['Bob', '', ''],
      ]);
      expect(result()!.headerRow, isFalse);
    });

    testWidgets('deletes the focused row and column', (tester) async {
      final result = await open(tester, _table);
      await tester.tap(_cellField(3)); // 5
      await tester.pump();
      await tester.tap(find.text(t.tables.editor.deleteRow));
      await tester.pump();
      await tester.tap(find.text(t.tables.editor.deleteColumn));
      await tester.pump();
      await tester.tap(find.text('OK'));
      await tester.pumpAndSettle();
      expect(result()!.cells, [
        ['Name'],
        ['Bob'],
      ]);
    });

    testWidgets('works at the end without a focused cell', (tester) async {
      final result = await open(tester, _table);
      await tester.tap(find.text(t.tables.editor.deleteRow));
      await tester.pump();
      await tester.tap(find.text(t.tables.editor.addColumn));
      await tester.pump();
      await tester.tap(find.text('OK'));
      await tester.pumpAndSettle();
      expect(result()!.cells, [
        ['Name', 'Age', ''],
        ['Ann', '5', ''],
      ]);
    });

    testWidgets('keeps at least one row and column', (tester) async {
      await open(tester, TableData.blank(1, 1));
      for (final label in [
        t.tables.editor.deleteRow,
        t.tables.editor.deleteColumn,
      ]) {
        final button = find.ancestor(
          of: find.text(label),
          matching: find.byWidgetPredicate((w) => w is ButtonStyleButton),
        );
        expect(tester.widget<ButtonStyleButton>(button).onPressed, isNull);
      }
    });
  });

  group('Tables in the editor', () {
    testGoldens('inserts a table from the toolbar, in one undo step', (
      tester,
    ) async {
      final editor = await _pumpEditor(tester);
      final page = editor.coreInfo.pages.first;

      await tester.tap(find.byTooltip(t.tables.button));
      await tester.pumpAndSettle();
      expect(find.byType(TableSizeDialog), findsOneWidget);
      await tester.tap(find.byTooltip(t.tables.size.moreColumns));
      await tester.tap(find.byTooltip(t.tables.size.fewerRows));
      await tester.pump();
      await tester.tap(find.text(t.tables.size.create));
      await tester.pumpAndSettle();

      expect(find.byType(TableEditDialog), findsOneWidget);
      expect(_cellField(0), findsOneWidget);
      await tester.enterText(_cellField(0), 'Name');
      await tester.tap(find.text(t.tables.editor.insert));
      await tester.pump();
      await _settle(tester);

      final table = page.images.single as TableEditorImage;
      expect(table.table.cells, [
        ['Name', '', '', ''],
        ['', '', '', ''],
      ]);
      expect(table.table.headerRow, isTrue);
      final center = page.renderBox!.globalToLocal(
        tester.getCenter(find.byType(Editor)),
      );
      expect(
        table.dstRect.center.dx,
        closeTo(center.dx, 1e-6),
        reason: 'where the user is looking',
      );
      expect(table.dstRect.center.dy, closeTo(center.dy, 1e-6));
      expect(
        table.dstRect.width,
        closeTo(table.naturalSize.width / TableEditing.pixelRatio, 1e-6),
        reason: 'as big as typed text',
      );
      expect(
        table.dstRect.height,
        closeTo(table.naturalSize.height / TableEditing.pixelRatio, 1e-6),
      );
      expect(
        TableData.decode(
          PngTextChunk.read(
            (table.imageProvider as MemoryImage).bytes,
            TableEditorImage.pngKeyword,
          )!,
        ),
        table.table,
      );
      expect(editor.currentTool, Select.currentSelect);

      editor.undo();
      await tester.pump();
      expect(page.images, isEmpty);
      expect(editor.history.canUndo, isFalse);

      editor.redo();
      await tester.pump();
      expect(page.images, [table]);
    });

    testGoldens('goes where the user is looking on an infinite canvas', (
      tester,
    ) async {
      final editor = await _pumpEditor(tester, infinite: true);
      await tester.pumpAndSettle();
      final viewport = editor.currentInfiniteViewport!;

      await tester.tap(find.byTooltip(t.tables.button));
      await tester.pumpAndSettle();
      await tester.tap(find.text(t.tables.size.create));
      await tester.pumpAndSettle();
      await tester.tap(find.text(t.tables.editor.insert));
      await tester.pump();
      await _settle(tester);

      final table = editor.coreInfo.pages.single.images.single;
      expect(table, isA<TableEditorImage>());
      expect(table.dstRect.center.dx, closeTo(viewport.center.dx, 1e-6));
      expect(table.dstRect.center.dy, closeTo(viewport.center.dy, 1e-6));
      expect(
        table.dstRect.width,
        closeTo(table.naturalSize.width / TableEditing.pixelRatio, 1e-6),
        reason: 'not scaled to a page',
      );
    });

    testGoldens('tapping a selected table edits it, in one undo step', (
      tester,
    ) async {
      final editor = await _pumpEditor(tester);
      final page = editor.coreInfo.pages.first;
      final old = _tableImage(
        assetCache: editor.coreInfo.assetCache,
        id: editor.coreInfo.nextImageId++,
      );
      // Images can only be tapped with the select tool.
      editor.currentTool = Select.currentSelect;
      // Add it the way the editor does, so the page rebuilds.
      editor.undo(
        HistoricReplace(
          removedStrokes: const [],
          removedImages: const [],
          addedStrokes: const [],
          addedImages: [old],
        ).reverse(),
      );
      old.newImage = false; // not selected yet
      await tester.pump();

      final image = find.byType(CanvasImage);
      await tester.tap(image);
      await tester.pump();
      expect(find.byType(TableEditDialog), findsNothing, reason: 'selects it');
      await tester.tap(image);
      await tester.pumpAndSettle();
      expect(find.byType(TableEditDialog), findsOneWidget);
      expect(find.text('Ann'), findsOneWidget);

      await tester.enterText(_cellField(2), 'Anna');
      await tester.tap(find.text(t.tables.editor.save));
      await tester.pump();
      await _settle(tester);

      final edited = page.images.single as TableEditorImage;
      expect(edited, isNot(same(old)));
      expect(edited.table.cells[1], ['Anna', '5']);
      expect(edited.dstRect.topLeft, old.dstRect.topLeft);
      expect(
        edited.dstRect.height / edited.srcRect.height,
        closeTo(old.dstRect.height / old.srcRect.height, 1e-9),
        reason: 'keeps the size of the text',
      );

      editor.undo();
      await tester.pump();
      expect(page.images, [old]);
    });

    testGoldens('offers to edit a table saved as a plain image', (
      tester,
    ) async {
      final editor = await _pumpEditor(tester);
      final page = editor.coreInfo.pages.first;
      final plain = PngEditorImage(
        id: editor.coreInfo.nextImageId++,
        extension: '.png',
        assetCache: editor.coreInfo.assetCache,
        imageProvider: MemoryImage(_pngWith(_table)),
        pageIndex: 0,
        pageSize: EditorPage.defaultSize,
        onMoveImage: null,
        onDeleteImage: null,
        onMiscChange: null,
        dstRect: const Rect.fromLTWH(100, 300, 200, 150),
        srcRect: const Rect.fromLTWH(0, 0, 40, 30),
        naturalSize: const Size(40, 30),
      );
      editor.currentTool = Select.currentSelect;
      // Add it selected, the way the editor does, so the page rebuilds.
      editor.undo(
        HistoricReplace(
          removedStrokes: const [],
          removedImages: const [],
          addedStrokes: const [],
          addedImages: [plain],
        ).reverse(),
      );
      await tester.pump();

      await tester.longPress(find.byType(CanvasImage));
      await tester.pumpAndSettle();
      await tester.tap(find.text(t.tables.edit));
      await tester.pumpAndSettle();
      expect(find.byType(TableEditDialog), findsOneWidget);
      await tester.tap(find.text(t.tables.editor.save));
      await tester.pump();
      await _settle(tester);

      final table = page.images.single as TableEditorImage;
      expect(table.table, _table);
      expect(table.dstRect.topLeft, plain.dstRect.topLeft);
    });
  });
}
