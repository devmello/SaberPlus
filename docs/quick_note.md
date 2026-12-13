# Quick note (Android)

Start writing a new note in one step from outside the app.

## Entry points

| Entry point | Device state | Opens |
|---|---|---|
| Launcher shortcuts (long-press the icon): **New note**, **New canvas** | unlocked | the full app, with a new note (or infinite canvas) in the root folder |
| **Quick note** tile in Quick Settings | unlocked | the full app, with a new note |
| **Quick note** tile in Quick Settings | locked | only a new note, over the lock screen |
| Android's notes role (`ACTION_CREATE_NOTE`, Android 14+): stylus button, lock screen note shortcut, Meta+N | locked or unlocked | only a new note (floating window when unlocked, if the system does that) |

Quick notes are ordinary notes in the root folder, named like the
"New note" button names them (`yy-MM-dd Untitled`). There's no setting for
the folder.

Settings → **Quick note** (Android only):

- **Default notes app**: asks Android to make Saber the notes role holder.
  Only shown when Android offers the role (`RoleManager.isRoleAvailable`).
- **Quick note tile**: asks Android to add the tile (Android 13+,
  `StatusBarManager.requestAddTileService`); on older versions it explains
  how to add it by hand.

## How it works

- `MainActivity` gets a small Flutter plugin, `QuickNotePlugin.kt`. New note
  requests (`com.adilhanney.saber.action.NEW_NOTE` /
  `NEW_INFINITE_CANVAS`) are kept until Dart takes them, at cold start or
  via `onNewIntent` while running. `lib/data/quick_note/quick_note.dart`
  pushes the same route as the home screen's "New note" button
  (`RoutePaths.edit` / `RoutePaths.editNewInfiniteCanvas()`) on top of the
  current page.
- Static launcher shortcuts always clear their task, which would close an
  open note, so they target the invisible `QuickNoteShortcutActivity`,
  which forwards to `MainActivity`.
- `QuickNoteActivity.kt` (`showWhenLocked`, `turnScreenOn`, `CREATE_NOTE`)
  runs its own Flutter engine with `main(['--quick-note=stylus'])` (or
  `keyboard` when `EXTRA_USE_STYLUS_MODE` is false). `lib/main.dart` then
  runs `QuickNoteApp` instead of the app: its router only has the new note.
  Anything that tries to go elsewhere (the editor's back arrow, "Open
  settings", another note) saves the note and closes the activity. It
  doesn't start a full sync, but saving the note uploads it as usual if
  you're logged in to Nextcloud.
- Lock screen privacy: there is no route to other notes, the settings or
  the home screen in that engine. When the activity is hidden while the
  device is locked, or the screen turns off, the note is saved and the
  activity closes, so the next launch over the lock screen is a new note.
  If it was left while unlocked and then appears over the lock screen
  again, it restarts with a new note. It's excluded from recents.
- Stylus mode starts with a pen (if the last tool was the text tool);
  keyboard mode starts with the text tool. This changes the "last tool"
  preference like picking a tool does.

## Saved format

No changes. Quick notes are normal `.sbn2` notes (paged: `sbnVersion` 19;
the infinite canvas shortcut: 20, as before). No new keys, no new
preferences.

## Native changes

- New: `QuickNoteActivity.kt`, `QuickNotePlugin.kt`,
  `QuickNoteShortcutActivity.kt`, `QuickNoteTileService.kt`,
  `res/xml/shortcuts.xml`, `res/values/strings.xml` (labels, English only),
  `res/drawable/ic_quick_note.xml`, `ic_shortcut_*.xml`.
- `MainActivity.kt`: adds the plugin in `configureFlutterEngine`.
- `AndroidManifest.xml`: the shortcuts meta-data on `MainActivity`, the two
  activities and the tile service.
- No new permissions or packages. (`BIND_QUICK_SETTINGS_TILE` protects the
  tile service; it isn't requested by the app.)
- `shortcuts.xml` names the package `com.adilhanney.saber.fork`: change it if the
  `applicationId` changes.

## Samsung (One UI)

Not verified on a device. What's known:

- The S Pen's Air command "Create note", Screen off memo and the pen
  button's note actions open Samsung Notes; I found nothing that lets
  another app take them over.
- Whether One UI offers Android's notes role is unknown. If it doesn't,
  Settings → Quick note shows only the tile, and `CREATE_NOTE` is only
  reachable by `adb` or other apps.
- What should work: the launcher shortcuts (One UI Home supports them,
  and they can be dragged to the home screen) and the Quick note tile,
  including on the lock screen.
- Not done: a second launcher icon ("Quick note") would let One UI's
  lock screen shortcuts and Air command open a quick note, at the cost of
  a second app icon.

## Unverified

Nothing here has run on a device or emulator yet. The Kotlin was only
type-checked with `kotlinc` and the resources linked with `aapt2`.
In particular:

- Two Flutter engines in one process (the app and a quick note open at
  the same time): plugins that keep global state may misbehave.
- When a quick note opened while unlocked is left with Home, it stays in
  the background (it's not in recents). Opening it again may bring back
  that note rather than a new one; over the lock screen it always
  restarts with a new note.
- Static shortcuts that target a non-exported activity
  (`QuickNoteShortcutActivity`).
- `requestAddTileService` and the notes role on One UI.

## Not done

- Home-screen widget: a launcher shortcut dragged to the home screen does
  the same in one tap.
- Content capture (`ACTION_LAUNCH_CAPTURE_CONTENT_ACTIVITY_FOR_NOTE`),
  multiple floating quick notes at once, and showing earlier notes on the
  lock screen.

## Testing on a device

Build and install as usual, then:

1. Shortcuts: long-press Saber's icon → **New note**. With the app open on
   another note, the new note opens on top and Back returns to that note.
   Repeat after `adb shell am force-stop com.adilhanney.saber.fork` (cold
   start) and with **New canvas** (an infinite canvas opens).
   Same without the launcher:
   `adb shell am start -n com.adilhanney.saber.fork/com.adilhanney.saber.MainActivity -a com.adilhanney.saber.action.NEW_NOTE`
2. Tile: Settings → Quick note → Quick note tile (or edit Quick Settings).
   Tap it while unlocked: the app opens a new note.
3. Tile on the lock screen: lock, wake the screen, open Quick Settings,
   tap **Quick note**. A new note opens over the lock screen. Check that:
   - the back arrow, the Back gesture and Home all return to the lock screen;
   - turning the screen off and on shows the lock screen, not the note;
   - nothing leads to other notes, settings or the home screen;
   - after unlocking, the note is in Recent notes with what you wrote.
4. Notes role intent (works on any Android version, even without the role):
   `adb shell am start -a android.intent.action.CREATE_NOTE --ez android.intent.extra.USE_STYLUS_MODE true`
   and with `false` (starts with the text tool). For the lock screen: lock,
   `adb shell input keyevent KEYCODE_WAKEUP`, then the same command.
5. Notes role (Android 14+): if Settings → Quick note shows **Default notes
   app**, tap it and accept. Check with
   `adb shell cmd role get-role-holders android.app.role.NOTES`.
   On Pixels, Developer options → "Force enable Notes role" makes it
   available; then the stylus tail button / lock screen note shortcut
   should open Saber.

Dart tests: `flutter test test/quick_note_test.dart
test/quick_note_app_test.dart test/quick_note_settings_test.dart
test/quick_note_android_files_test.dart`.
