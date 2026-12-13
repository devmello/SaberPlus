import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:saber/components/settings/quick_note_settings.dart';
import 'package:saber/data/quick_note/quick_note.dart';
import 'package:saber/i18n/strings.g.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  final strings = t.quickNote.settings;

  /// Mocks the platform side with this status. Returns the calls made.
  List<String> mockPlatform({
    required bool notesRoleAvailable,
    required bool canAddTile,
  }) {
    var notesRoleHeld = false;
    final calls = <String>[];
    messenger.setMockMethodCallHandler(QuickNote.channel, (call) async {
      calls.add(call.method);
      switch (call.method) {
        case 'getStatus':
          return {
            'notesRoleAvailable': notesRoleAvailable,
            'notesRoleHeld': notesRoleHeld,
            'canAddTile': canAddTile,
          };
        case 'requestNotesRole':
          notesRoleHeld = true;
          return true;
        case 'addTile':
          return true;
      }
      return null;
    });
    return calls;
  }

  Future<void> pumpSettings(WidgetTester tester) async {
    await tester.pumpWidget(
      TranslationProvider(
        child: const MaterialApp(home: Scaffold(body: QuickNoteSettings())),
      ),
    );
    await tester.pumpAndSettle();
  }

  tearDown(() {
    QuickNote.debugIsSupported = null;
    messenger.setMockMethodCallHandler(QuickNote.channel, null);
  });

  testWidgets('shows nothing without quick notes', (tester) async {
    QuickNote.debugIsSupported = false;
    final calls = mockPlatform(notesRoleAvailable: true, canAddTile: true);
    await pumpSettings(tester);
    expect(find.text(strings.title), findsNothing);
    expect(calls, isEmpty);
  });

  testWidgets('makes Saber the default notes app and adds the tile', (
    tester,
  ) async {
    QuickNote.debugIsSupported = true;
    final calls = mockPlatform(notesRoleAvailable: true, canAddTile: true);
    await pumpSettings(tester);

    expect(find.text(strings.title), findsOneWidget);
    expect(find.text(strings.notesRoleDescription), findsOneWidget);
    expect(find.text(strings.tileDescription), findsOneWidget);

    await tester.tap(find.text(strings.notesRole));
    await tester.pumpAndSettle();
    expect(calls, contains('requestNotesRole'));
    expect(find.text(strings.notesRoleHeld), findsOneWidget);

    await tester.tap(find.text(strings.tile));
    await tester.pumpAndSettle();
    expect(calls, contains('addTile'));
    expect(find.text(strings.tileAdded), findsOneWidget);
  });

  testWidgets('explains how to add the tile on older Android', (tester) async {
    QuickNote.debugIsSupported = true;
    final calls = mockPlatform(notesRoleAvailable: false, canAddTile: false);
    await pumpSettings(tester);

    expect(find.text(strings.notesRole), findsNothing);
    expect(find.text(strings.tileManually), findsOneWidget);

    await tester.tap(find.text(strings.tile));
    await tester.pumpAndSettle();
    expect(calls, isNot(contains('addTile')));
  });
}
