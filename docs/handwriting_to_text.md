# Handwriting to text

Select handwriting with the lasso tool, then tap **Convert to text**
(the "T" icon in the selection bar). The recognized text goes into the
page's typed text, on the line where the handwriting was written.

Recognition runs on the device with Google ML Kit Digital Ink Recognition.
It works offline once the language model (about 20 MB) is downloaded.

## Where it works

| Platform | Status |
|---|---|
| Android | Enabled |
| iOS | Off: ML Kit supports it, but the Xcode setup (linker flags, resource bundle) is untested |
| macOS, Windows, Linux | No backend: the button and settings section are hidden |

`HandwritingBackend._forPlatform()` picks the backend. To add one (a server,
an ONNX model), implement `HandwritingRecognizer` and return it there.

## File format and sync

No change. Recognized text is stored in the page's existing Quill text
(`q` key), and removed strokes are just deleted. Older Saber versions open
these notes normally, and Nextcloud sync is unaffected. The two new settings
(`handwritingLanguage`, `handwritingReplaceStrokes`) are local only.
Language models live in ML Kit's own storage, outside the notes folder.

## Code

New files:

- `lib/data/handwriting/handwriting_recognizer.dart`: interface and types
- `lib/data/handwriting/mlkit_recognizer.dart`: the only file that imports ML Kit
- `lib/data/handwriting/handwriting_backend.dart`: picks a backend per platform
- `lib/data/handwriting/ink_conversion.dart`: strokes to lines of ink
- `lib/data/handwriting/text_placement.dart`: where the text goes
- `lib/data/handwriting/handwriting_languages.dart`: language list
- `lib/components/handwriting/`: the action, dialogs and settings section

Small edits to upstream files (check these when merging upstream):

- `pubspec.yaml`, `pubspec.lock`: `google_mlkit_digital_ink_recognition`
- `lib/components/toolbar/selection_bar.dart`: optional button
- `lib/components/toolbar/toolbar.dart`: passes the callback through
- `lib/pages/editor/editor.dart`: import and a few lines of wiring
- `lib/pages/home/settings.dart`: import and one line
- `lib/data/prefs.dart`: two settings
- `lib/i18n/en.i18n.yaml`: a new top-level `handwriting` section
- `lib/i18n/strings_en.g.dart`: generated; if it conflicts, run `dart run slang`

ML Kit is proprietary. Upstream's F-Droid build removes proprietary
dependencies (`patches/pre/remove_proprietary_dependencies.sh`); that script
does not handle this one yet.

## Known limits

- Saber doesn't store when points were drawn, so timestamps are made up.
- Saber's stroke list isn't in drawing order, so strokes are ordered by
  position. Letters whose strokes depend on order may suffer.
- Lines are found by vertical position. Slanted lines, very tight line
  spacing, and two columns side by side can be split wrongly.
- Text always starts at the left margin. Headings and wrapped lines make the
  vertical placement approximate.
- ML Kit doesn't report download progress, so the progress bar is
  indeterminate.
- Undoing the inserted text opens the keyboard. Saber's undo does this for
  any text change; this feature doesn't change it.

## Try it on an Android tablet

1. Install the Android SDK with Android Studio (More Actions > SDK Manager),
   including "Android SDK Platform-Tools" and "Android SDK Command-line Tools".
2. Accept the licenses and build, using the Flutter version pinned in
   `submodules/flutter`:

   ```
   $env:PATH = "D:\Projects\saber\submodules\flutter\bin;$env:PATH"
   flutter doctor --android-licenses
   flutter build apk --release --target-platform android-arm64
   ```

   The APK is `build\app\outputs\flutter-apk\app-release.apk`. Gradle
   downloads the NDK and build tools it needs on the first build.

   If the project and the pub cache are on different drives (for example
   `D:` and `C:`), Kotlin's incremental build fails with "this and base
   files have different roots". Add `-P kotlin.incremental=false` to the
   build command.
3. On the tablet, turn on USB debugging (Settings > About tablet >
   Software information > tap Build number 7 times, then Settings >
   Developer options > USB debugging), plug it in and allow the computer.
4. Install:

   ```
   & "$env:LOCALAPPDATA\Android\Sdk\platform-tools\adb.exe" install -r build\app\outputs\flutter-apk\app-release.apk
   ```

   This APK is signed with the repo's fallback key, so it can't replace
   Saber from the Play Store (`INSTALL_FAILED_UPDATE_INCOMPATIBLE`).
   Uninstalling that deletes its local notes, so sync or export them first.

Things to check with the S Pen:

- Write two lines, pick the select tool, circle them, tap the "T" button.
  The first time, it asks to download the model (needs internet).
- Fix a word in the dialog, tap Insert: text appears at the handwriting's
  height. Undo removes it.
- Tick "Remove handwriting": the strokes go. Undo twice brings them back.
- Turn on airplane mode and convert again: it should still work.
- Settings > Handwriting recognition: change the language (another
  download), delete the model, turn on "Replace handwriting with text" as
  the default.
- Open the note on another device or an older Saber: the text shows as
  normal typed text.

Logs: `adb logcat -s flutter`.

## Tests

```
flutter test test/handwriting_ink_conversion_test.dart test/handwriting_text_placement_test.dart test/handwriting_languages_test.dart test/handwriting_convert_to_text_test.dart
```

`test/utils/mock_handwriting_recognizer.dart` stands in for ML Kit.
