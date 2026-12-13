import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:logging/logging.dart';
import 'package:saber/data/routes.dart';

/// Starts new notes from outside the app on Android:
/// the launcher shortcuts, the Quick note tile, and Android's notes role
/// (see android/app/src/main/kotlin/com/adilhanney/saber/QuickNote*.kt).
abstract class QuickNote {
  static final log = Logger('QuickNote');

  @visibleForTesting
  static const channel = MethodChannel('com.adilhanney.saber/quick_note');

  /// Whether this platform has quick notes.
  static bool get isSupported => debugIsSupported ?? Platform.isAndroid;
  @visibleForTesting
  static bool? debugIsSupported;

  /// Calls [open] with the editor location of each new note that was
  /// requested from outside the app, at startup and while it's running.
  static void listen(void Function(String location) open) {
    if (!isSupported) return;

    Future<void> openPendingNote() async {
      final String? noteType;
      try {
        noteType = await channel.invokeMethod<String>('takePendingNote');
      } on PlatformException catch (e) {
        log.warning('Failed to get the pending note: $e', e);
        return;
      } on MissingPluginException {
        return;
      }
      final location = locationOf(noteType);
      if (location == null) return;

      // Let the router show its initial page first, so going back works
      await WidgetsBinding.instance.endOfFrame;
      open(location);
    }

    channel.setMethodCallHandler((call) async {
      if (call.method == 'notePending') await openPendingNote();
    });
    unawaited(openPendingNote());
  }

  /// The editor location for a note type sent by the platform.
  @visibleForTesting
  static String? locationOf(String? noteType) => switch (noteType) {
    'newNote' => RoutePaths.edit,
    'newInfiniteCanvas' => RoutePaths.editNewInfiniteCanvas(),
    _ => null,
  };

  /// Calls [close] when the platform wants the quick note to close,
  /// e.g. when the screen turns off.
  static void onCloseRequested(Future<void> Function() close) {
    if (!isSupported) return;
    channel.setMethodCallHandler((call) async {
      if (call.method == 'close') await close();
    });
  }

  /// What the platform supports, or null if it has no quick notes.
  static Future<QuickNoteStatus?> getStatus() async {
    if (!isSupported) return null;
    try {
      final status = await channel.invokeMapMethod<String, bool>('getStatus');
      if (status == null) return null;
      return QuickNoteStatus(
        notesRoleAvailable: status['notesRoleAvailable'] ?? false,
        notesRoleHeld: status['notesRoleHeld'] ?? false,
        canAddTile: status['canAddTile'] ?? false,
      );
    } on PlatformException catch (e) {
      log.warning('Failed to get the status: $e', e);
      return null;
    } on MissingPluginException {
      return null;
    }
  }

  /// Asks the user to make Saber the default notes app.
  /// Returns whether it is now.
  static Future<bool> requestNotesRole() => _invokeBool('requestNotesRole');

  /// Asks the user to add the Quick note tile to Quick Settings.
  /// Returns whether it's there now.
  static Future<bool> addTile() => _invokeBool('addTile');

  static Future<bool> _invokeBool(String method) async {
    if (!isSupported) return false;
    try {
      return await channel.invokeMethod<bool>(method) ?? false;
    } on PlatformException catch (e) {
      log.warning('$method failed: $e', e);
      return false;
    } on MissingPluginException {
      return false;
    }
  }
}

/// What [QuickNote] can do on this device:
/// - [notesRoleAvailable]: whether Android lets the user choose a default
///   notes app (Android 14+), which opens from the lock screen or a stylus.
/// - [notesRoleHeld]: whether Saber is the default notes app.
/// - [canAddTile]: whether Saber can offer to add the Quick note tile
///   (Android 13+).
class const QuickNoteStatus({
  required final bool notesRoleAvailable,
  required final bool notesRoleHeld,
  required final bool canAddTile,
});
