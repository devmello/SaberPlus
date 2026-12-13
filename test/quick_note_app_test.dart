import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:saber/components/canvas/save_indicator.dart';
import 'package:saber/data/file_manager/file_manager.dart';
import 'package:saber/data/flavor_config.dart';
import 'package:saber/data/prefs.dart';
import 'package:saber/data/quick_note/quick_note.dart';
import 'package:saber/data/routes.dart';
import 'package:saber/i18n/strings.g.dart';
import 'package:saber/pages/editor/editor.dart';
import 'package:saber/pages/home/home.dart';
import 'package:saber/pages/quick_note/quick_note_app.dart';
import 'package:sbn/tool_id.dart';

import 'utils/test_editor.dart';
import 'utils/test_mock_channel_handlers.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  setUpAll(FlavorConfig.setup);

  group('input mode', () {
    tearDown(() => stows.lastTool.value = stows.lastTool.defaultValue);

    test('keyboard mode starts with the text tool', () {
      stows.lastTool.value = .fountainPen;
      QuickNoteApp.useInputMode(stylus: false);
      expect(stows.lastTool.value, ToolId.textEditing);
    });

    test('stylus mode starts with a pen instead of the text tool', () {
      stows.lastTool.value = .textEditing;
      QuickNoteApp.useInputMode(stylus: true);
      expect(stows.lastTool.value, ToolId.fountainPen);
    });

    test('stylus mode keeps other tools', () {
      stows.lastTool.value = .highlighter;
      QuickNoteApp.useInputMode(stylus: true);
      expect(stows.lastTool.value, ToolId.highlighter);
    });
  });

  group('router', () {
    const filePath = '/26-12-13 Untitled';
    late int leaves;
    late GoRouter router;

    Future<void> pumpRouter(WidgetTester tester) async {
      leaves = 0;
      router = QuickNoteApp.createRouter(
        filePath: filePath,
        builder: (context, state) => const Text('quick note'),
        onLeave: () => leaves++,
      );
      addTearDown(router.dispose);
      await tester.pumpWidget(MaterialApp.router(routerConfig: router));
      await tester.pumpAndSettle();
    }

    testWidgets('shows the new note', (tester) async {
      await pumpRouter(tester);
      expect(find.text('quick note'), findsOneWidget);
      expect(leaves, 0);
    });

    final elsewhere = {
      'home screen': HomeRoutes.browseFilePath('/'),
      'settings': '${RoutePaths.prefixOfHome}/${HomePage.settingsSubpage}',
      'another note': RoutePaths.editFilePath('/Secret note'),
      'a new note': RoutePaths.edit,
      'a pdf import into this note': RoutePaths.editImportPdf(
        filePath,
        '/sdcard/file.pdf',
      ),
    };
    for (final MapEntry(key: name, value: location) in elsewhere.entries) {
      testWidgets("can't go to $name", (tester) async {
        await pumpRouter(tester);
        router.go(location);
        await tester.pumpAndSettle();
        expect(find.text('quick note'), findsNothing);
        expect(leaves, greaterThanOrEqualTo(1));
      });

      testWidgets("can't push $name", (tester) async {
        await pumpRouter(tester);
        router.push(location);
        await tester.pumpAndSettle();
        expect(router.state.uri.path, isNot(RoutePaths.edit));
        expect(find.text('quick note'), findsNothing);
        expect(leaves, greaterThanOrEqualTo(1));
      });
    }
  });

  group('QuickNoteApp', () {
    setUp(() async {
      setupMockPathProvider();
      setupMockPrinting();
      setupMockWindowManager();
      await FileManager.init();
      QuickNote.debugIsSupported = true;
    });
    tearDown(() {
      QuickNote.debugIsSupported = null;
      messenger.setMockMethodCallHandler(SystemChannels.platform, null);
    });

    testWidgets('saves and closes when the platform asks', (tester) async {
      final filePath = await FileManager.newFilePath('/');
      final file = FileManager.getFile('$filePath${Editor.extension}');
      addTearDown(
        () => FileManager.deleteFile(
          '$filePath${Editor.extension}',
          alsoUpload: false,
        ),
      );

      var popped = false;
      messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
        if (call.method == 'SystemNavigator.pop') popped = true;
        return null;
      });

      await tester.pumpWidget(
        TranslationProvider(child: QuickNoteApp(filePath: filePath)),
      );
      await tester.pumpAndSettle();
      final editor = tester.state<EditorState>(find.byType(Editor));
      expect(editor.coreInfo.filePath, filePath);

      editor.drawTestStroke();
      await tester.pumpAndSettle();
      expect(editor.savingState.value, isNot(SavingState.saved));

      // e.g. the screen turned off
      await tester.runAsync(() async {
        await messenger.handlePlatformMessage(
          QuickNote.channel.name,
          QuickNote.channel.codec.encodeMethodCall(const MethodCall('close')),
          (_) {},
        );
        for (var i = 0; i < 50 && !popped; i++) {
          await Future.delayed(const Duration(milliseconds: 100));
        }
      });

      expect(editor.savingState.value, SavingState.saved);
      expect(file.existsSync(), isTrue);
      expect(popped, isTrue);
    });
  });
}
