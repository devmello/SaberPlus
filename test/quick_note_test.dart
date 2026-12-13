import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:saber/data/quick_note/quick_note.dart';
import 'package:saber/data/routes.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

  /// Mocks the platform side, returning [pendingNotes] one by one.
  List<String> mockPlatform({
    List<String?> pendingNotes = const [],
    Map<String, bool>? status,
  }) {
    final calls = <String>[];
    final notes = [...pendingNotes];
    messenger.setMockMethodCallHandler(QuickNote.channel, (call) async {
      calls.add(call.method);
      return switch (call.method) {
        'takePendingNote' => notes.isEmpty ? null : notes.removeAt(0),
        'getStatus' => status,
        'requestNotesRole' || 'addTile' => true,
        _ => null,
      };
    });
    return calls;
  }

  /// Sends a method call from the platform to Dart.
  Future<void> callFromPlatform(String method) async {
    await messenger.handlePlatformMessage(
      QuickNote.channel.name,
      QuickNote.channel.codec.encodeMethodCall(MethodCall(method)),
      (_) {},
    );
  }

  tearDown(() {
    QuickNote.debugIsSupported = null;
    messenger.setMockMethodCallHandler(QuickNote.channel, null);
    QuickNote.channel.setMethodCallHandler(null);
  });

  test('note types open the same locations as the "New note" button', () {
    expect(QuickNote.locationOf('newNote'), RoutePaths.edit);
    expect(
      QuickNote.locationOf('newInfiniteCanvas'),
      RoutePaths.editNewInfiniteCanvas(),
    );
    expect(QuickNote.locationOf(null), isNull);
    expect(QuickNote.locationOf('somethingElse'), isNull);
  });

  testWidgets('opens the note requested at startup, then later ones', (
    tester,
  ) async {
    QuickNote.debugIsSupported = true;
    final calls = mockPlatform(pendingNotes: ['newInfiniteCanvas', 'newNote']);
    final opened = <String>[];

    await tester.pumpWidget(const SizedBox());
    QuickNote.listen(opened.add);
    await tester.pumpAndSettle();
    expect(opened, [RoutePaths.editNewInfiniteCanvas()]);

    // The app is already running when another note is requested.
    // Not awaited: it waits for a frame, which needs a pump.
    unawaited(callFromPlatform('notePending'));
    await tester.pumpAndSettle();
    expect(opened, [RoutePaths.editNewInfiniteCanvas(), RoutePaths.edit]);
    expect(calls, ['takePendingNote', 'takePendingNote']);

    // Nothing is opened when nothing is pending
    await callFromPlatform('notePending');
    await tester.pumpAndSettle();
    expect(opened, hasLength(2));
  });

  testWidgets('does nothing where quick notes are not supported', (
    tester,
  ) async {
    QuickNote.debugIsSupported = false;
    final calls = mockPlatform(pendingNotes: ['newNote']);
    final opened = <String>[];

    QuickNote.listen(opened.add);
    await tester.pumpAndSettle();
    expect(opened, isEmpty);
    expect(calls, isEmpty);
    expect(await QuickNote.getStatus(), isNull);
    expect(await QuickNote.requestNotesRole(), isFalse);
  });

  test('ignores a missing platform side', () async {
    QuickNote.debugIsSupported = true;
    expect(await QuickNote.getStatus(), isNull);
    expect(await QuickNote.addTile(), isFalse);
  });

  test('reads the status', () async {
    QuickNote.debugIsSupported = true;
    mockPlatform(
      status: {
        'notesRoleAvailable': true,
        'notesRoleHeld': false,
        'canAddTile': true,
      },
    );
    final status = (await QuickNote.getStatus())!;
    expect(status.notesRoleAvailable, isTrue);
    expect(status.notesRoleHeld, isFalse);
    expect(status.canAddTile, isTrue);
  });

  testWidgets('closes when the platform asks', (tester) async {
    QuickNote.debugIsSupported = true;
    var closed = 0;
    QuickNote.onCloseRequested(() async => closed++);

    await callFromPlatform('close');
    expect(closed, 1);
  });
}
