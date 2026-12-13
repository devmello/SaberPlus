import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:saber/data/quick_note/quick_note.dart';
import 'package:saber/pages/quick_note/quick_note_app.dart';

/// Checks that the Android side of quick notes matches the Dart side,
/// since neither can be built in these tests.
void main() {
  const kotlinDir = 'android/app/src/main/kotlin/com/adilhanney/saber';
  final manifest = File('android/app/src/main/AndroidManifest.xml')
      .readAsStringSync();
  final shortcuts = File('android/app/src/main/res/xml/shortcuts.xml')
      .readAsStringSync();
  final strings = File('android/app/src/main/res/values/strings.xml')
      .readAsStringSync();
  final plugin = File('$kotlinDir/QuickNotePlugin.kt').readAsStringSync();
  final activity = File('$kotlinDir/QuickNoteActivity.kt').readAsStringSync();

  /// The manifest's declaration of the component [name].
  String declarationOf(String name) {
    final nameIndex = manifest.indexOf('android:name="$name"');
    expect(nameIndex, isNonNegative, reason: '$name is in the manifest');
    final start = manifest.lastIndexOf('<', nameIndex);
    final tag = RegExp(r'<(\w+)').matchAsPrefix(manifest, start)![1]!;
    final openingTagEnd = manifest.indexOf('>', start);
    if (manifest[openingTagEnd - 1] == '/') {
      return manifest.substring(start, openingTagEnd + 1);
    }
    return manifest.substring(start, manifest.indexOf('</$tag>', start));
  }

  test('QuickNoteActivity qualifies for the notes role', () {
    final declaration = declarationOf('.QuickNoteActivity');
    expect(declaration, contains('android:exported="true"'));
    expect(declaration, contains('android:showWhenLocked="true"'));
    expect(declaration, contains('android:turnScreenOn="true"'));
    expect(declaration, contains('android.intent.action.CREATE_NOTE'));
    expect(declaration, contains('android.intent.category.DEFAULT'));
  });

  test('QuickNoteActivity starts QuickNoteApp', () {
    expect(activity, contains('"--${QuickNoteApp.arg}="'));
    expect(activity, contains('"${QuickNoteApp.stylusMode}"'));
    expect(activity, contains('"${QuickNoteApp.keyboardMode}"'));
  });

  test('the tile and shortcut activity are declared', () {
    expect(
      declarationOf('.QuickNoteTileService'),
      contains('android.permission.BIND_QUICK_SETTINGS_TILE'),
    );
    expect(declarationOf('.QuickNoteShortcutActivity'), isNotEmpty);
    expect(manifest, contains('@xml/shortcuts'));
  });

  test('shortcuts start notes that Dart can open', () {
    final actions = RegExp(r'android:action="([^"]+)"')
        .allMatches(shortcuts)
        .map((match) => match[1]!)
        .toList();
    expect(actions, hasLength(2));
    for (final action in actions) {
      expect(plugin, contains('"$action"'));
    }
    for (final noteType in ['newNote', 'newInfiniteCanvas']) {
      expect(plugin, contains('"$noteType"'));
      expect(QuickNote.locationOf(noteType), isNotNull);
    }

    for (final targetClass in RegExp(
      r'android:targetClass="com\.adilhanney\.saber\.(\w+)"',
    ).allMatches(shortcuts).map((match) => match[1]!)) {
      expect(File('$kotlinDir/$targetClass.kt').existsSync(), isTrue);
    }
  });

  test('every string resource used is defined', () {
    final used = RegExp(r'@string/(\w+)')
        .allMatches('$manifest$shortcuts')
        .map((match) => match[1]!)
        .toSet();
    expect(used, isNotEmpty);
    for (final name in used) {
      expect(strings, contains('name="$name"'));
    }
  });
}
