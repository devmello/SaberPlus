# Scanning and text from photos

## Scan

In a note, open the menu (the "…" button), then **Import > Scan**. The
scanner finds the page edges, crops and straightens each page, and can
erase stains and fingers. You can scan up to 20 pages at a time, or pick
photos from the gallery instead of taking new ones.

- In a paged note, each scan becomes a new page at the end of the note,
  with the scan as its background, like an imported PDF. The page has the
  scan's shape, so you can write on it as on paper. A message says how many
  pages were added.
- On an infinite canvas, the scans are added as images in a column,
  centered where you're looking.

One undo removes all the scanned pages.

The text on each page is found right after scanning (a progress bar shows
"Finding text…") and saved with the page, so "Copy text" is instant and the
note's text can be searched.

Like photos, scans are scaled down to the "Max image size" setting (1000
pixels by default) when they're added. The text is found on the original,
full-size scan.

## Text from photos

With the select tool, tap a photo, scan or PDF page and long-press it to
open its menu. For a page background, open the note's menu instead; the
buttons are under the background image's options:

- **Copy text** copies the image's text.
- **Insert as text** adds it to the page's typed text: on the first line
  below the image, or, if it doesn't fit there, on the line where the image
  starts (for a page background: the top of the page). One undo removes it.

The first time, the text is found on the device and saved with the image.
Equations, graphs and SVG images don't have these actions.

For a PDF page, the PDF's own text is used if it has any. Otherwise (a
scanned PDF) the page is rendered at 2000 pixels and its text recognized.

## Where it works

| Platform | Scan | Find text | Copy / insert saved text |
|---|---|---|---|
| Android with Google Play services | Yes | Yes | Yes |
| Android without Google Play services | No (shows a message) | Should work (bundled model), untested | Yes |
| iOS | Hidden | Hidden | Yes |
| macOS, Windows, Linux | Hidden | Hidden | Yes |

"Copy / insert saved text" means images whose text was already found on
another device, e.g. a scan made on the tablet and opened on a laptop.

ML Kit's document scanner doesn't exist for iOS. ML Kit's text recognition
does, but needs the same untested Xcode setup as handwriting recognition,
so it's off there.

## How it works and privacy

- Scanning uses the Google ML Kit document scanner
  (`google_mlkit_document_scanner`). Its camera screen, models and logic
  run inside Google Play services, which downloads them the first time
  (this needs an internet connection once). Google documents that the
  whole scanner flow runs on the device. Saber doesn't need the camera
  permission: Play services has it, and only the pages you confirm come
  back to Saber, as JPEG files in Saber's cache folder. Saber deletes them
  after adding the pages to the note.
- Text recognition uses Google ML Kit text recognition
  (`google_mlkit_text_recognition`) with the Latin-script model, which is
  bundled in the app (no download, works offline). Other scripts (Chinese,
  Devanagari, Japanese, Korean) aren't included.
- This feature doesn't send images or text anywhere. Google's ML Kit
  terms say ML Kit doesn't send the images or results to Google, but its
  APIs do send usage and performance metrics to Google, and may download
  updates. This is the same for the handwriting recognition that Saber
  already uses (ML Kit Digital Ink). There is no setting to turn the
  metrics off.
- ML Kit is proprietary and needs Google Play services for scanning.
  Upstream's F-Droid build removes proprietary dependencies
  (`patches/pre/remove_proprietary_dependencies.sh`); that script doesn't
  handle these two yet.
- The scanner needs a device with at least 1.7 GB of RAM.

## File format and sync

One new, optional key on image entries (`.sbn2`, any `sbnVersion`; the
versions are unchanged):

| Key | Type | Meaning |
|---|---|---|
| `ocr` | string | The text found in the image, lines separated by `\n`. An empty string means the image was checked and has no text. Missing means it hasn't been checked. |

It's on the image entry itself, in a page's `i` list or its background
`b`, next to the existing keys (`e`, `x`, `y`, `a`, …). Images without text
are saved exactly as before.

A scanned page is a normal page with a normal background image (`.jpg`
extension, PNG or JPEG bytes in the asset file), so nothing else changes.

- **Older Saber versions** open these notes normally: the scans show as
  background images and photos as photos. They ignore `ocr` and drop it
  when they re-save the note. The text is then found again the next time
  someone uses Copy text or Insert as text on the image.
- **Nextcloud sync** is unaffected: notes are still uploaded as whole files.
- Search and the AI tools in this fork are meant to read the `ocr` key
  (they're built separately).
- A malformed `ocr` (not a string) is ignored when loading.

## Code

New files:

- `lib/data/scan/scan_backend.dart`: scanner and recognizer interfaces,
  picks a backend per platform
- `lib/data/scan/mlkit_scan.dart`: the only file that imports the two ML
  Kit plugins
- `lib/data/scan/image_text.dart`: finds the text of an image (PNG, JPEG,
  PDF page) and where inserted text goes
- `lib/components/scan/scan_to_note.dart`: the Scan action
- `lib/components/scan/image_text_actions.dart`: Copy text and Insert as
  text, and the buttons for a page background

Small edits to upstream files (check these when merging upstream):

- `pubspec.yaml`, `pubspec.lock`: `google_mlkit_document_scanner`,
  `google_mlkit_text_recognition`
- `lib/components/canvas/image/editor_image.dart`: the `ocr` field, read
  in `fromJson` and written in `toJson`
- `lib/components/canvas/image/png_editor_image.dart`,
  `pdf_editor_image.dart`: `copy()` keeps `ocr`
- `lib/components/canvas/canvas_image_dialog.dart`: two menu items
- `lib/components/toolbar/editor_bottom_sheet.dart`: optional `editor`,
  the Scan button and the background's text buttons
- `lib/pages/editor/editor.dart`: passes `editor: this` to the menu
- `android/app/proguard-rules.pro`: `-dontwarn` for the non-Latin text
  recognition models, which the plugin refers to but which aren't
  included (otherwise R8 fails on missing classes in release builds)
- `lib/i18n/en.i18n.yaml`: a new top-level `scan` section
- `lib/i18n/strings_en.g.dart`: generated; if it conflicts, run
  `dart run slang`

No Android permissions, manifest changes or native code of our own. The
release build is untested with these plugins. The plugins add
their own Gradle dependencies: `com.google.mlkit:text-recognition` (the
bundled Latin model, a few MB per ABI) and
`com.google.android.gms:play-services-mlkit-document-scanner` (small; the
scanner itself comes from Play services).

## Known limits

- Inserted text uses the page's text lines, so it can overlap the image
  when it doesn't fit below it, and long text can run past the bottom of a
  page (as typed text can).
- The text of photos added before this feature is found on the scaled-down
  image saved in the note, which can miss small print.
- Text is found in Latin script only.
- New scanned pages go at the end of the note, like imported PDFs.

## Try it on the tablet

Build and install as in `docs/handwriting_to_text.md`, then:

- Open a note, menu > Import > Scan. The first time, Play services may
  download the scanner. Scan two pages and tap Save: two pages appear at
  the end with "Added 2 scanned pages…". Undo removes both.
- On a scanned page, open the menu: under the background image's options,
  Copy text, then paste in another app. Insert as text puts the text at
  the top of the page.
- Insert a photo of printed text (Images), tap it with the select tool,
  long-press it: Copy text and Insert as text. Turn on airplane mode: it
  still works.
- In an infinite canvas, Scan: the pages appear where you're looking.
- Open the note on another device or in an older Saber: the scans show
  as page backgrounds.

Logs: `adb logcat -s flutter`.

## Tests

```
flutter test test/scan_and_text_test.dart
```

`test/utils/mock_scan.dart` stands in for ML Kit.
