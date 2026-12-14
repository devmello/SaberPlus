# Notes features in this fork

This page lists what each fork feature adds to a note file, and what older
Saber versions do with it. Feature details are in their own pages:
[math_to_latex.md](math_to_latex.md) (equations, answers, 2D and 3D graphs),
[scan_and_text.md](scan_and_text.md) (scanning, text from photos),
[quick_note.md](quick_note.md) (quick notes).

## Saved format

Notes are still `.sbn2` BSON files with the same version numbers: 19 for
paged notes, 20 for infinite canvases. Every addition is an extra key.
Older Saber versions ignore keys they don't know when they open a note, and
leave them out when they save it again.

| Feature | Where | Key | Older Saber versions |
|---|---|---|---|
| Tables | image entry (PNG) | `table`: `{"c": [[String]], "h": bool}` (cells by row, whether the first row is a header) | Show the table as a picture. Re-saving drops `table`, but the PNG keeps a copy in a `saber-table` text chunk, so "Edit table" in this fork gets the table back. |
| 3D graphs | image entry (PNG) | `graph3d`: `{"f": [String], "v": [xMin, xMax, yMin, yMax], "z": [zMin, zMax], "r": [azimuth, elevation]}` | Show the graph as a picture. Re-saving drops `graph3d`, so it stays a picture from then on. |
| Tags | note root | `tags`: `[String]` | Ignore the tags. Re-saving drops them. |
| Text from photos | image entry, or page background | `ocr`: String (`""` means checked, no text) | Ignore it. Re-saving drops it; the text is found again on next use. |
| Page templates | note root | `p` (Saber's background pattern key) can also be `graph`, `coordinate`, `polar`, `isometric`, `handwriting`, `checklist` or `planner` | Show a blank page: Saber reads a name it doesn't know as "no pattern". Re-saving writes `p: ""`, so the template is lost; the ink isn't affected. |
| Paper color | note root | `b` (Saber's own background color key, ARGB) | Show the color: Saber already reads and writes `b`, it just has no menu for it. White is saved as no color, as before. |
| Audio recordings | note root, plus one asset file per recording | `rec`: list of `{"a": asset number, "e": ".m4a", "d": duration ms, "s": start epoch ms, "tx": transcript, "sg": [[startMs, endMs, text]], "tp": ms transcribed so far, "ink": [[page, stroke, ms]]}`. `tx`, `sg` and `tp` appear once transcription starts; `tp` only while it is unfinished. The audio is `<note>.sbn2.<a>`, synced like image assets, always numbered after them. | Open the note normally. **Re-saving drops `rec`, and then deletes the audio files as unused assets; the deletion syncs.** |

Links between notes add no key. A link is an ordinary link in typed text,
`saber://note/<url-encoded path>`. In older versions, tapping it offers to
open `https://saber//note/...`, which goes nowhere.

Solving equations adds nothing new: a solution is saved like an answer,
in the `mx` page key (see [math_to_latex.md](math_to_latex.md)).

The AI tools, search and quick notes add nothing to note files. Strokes are
saved exactly as before; the times strokes were written during a recording
are kept in `rec[].ink`.

Saving changed in one way: every asset is now read before any is written, and
an asset already at its destination is not written again. So a long recording
(or a photo) is not rewritten and uploaded on every autosave.

## Data kept outside notes

These are on the device only and are not synced:

- `<app support>/tags/index.json`: a cache of each note's tags, for the tag
  filter on Recent and Browse. It is rebuilt from the notes.
- `<app support>/search/index.json`: the search index, including the text
  recognized from handwriting, in plain text. Deleted and rebuilt if damaged.
- `<app support>/math/glyphs.json`: samples of your handwriting for written
  answers. It now also keeps `=`, `,` and letters; an older build of this
  fork reads such a file as damaged and starts again without samples.
- `<app support>/audio/whisper-small-int8/`: the speech model (about 250 MB),
  downloaded from huggingface.co only after you confirm.
- AI settings: provider, models and server address in preferences; API keys
  in secure storage.

## Privacy

Note content leaves the device only through your own Nextcloud sync, or when
you turn on an AI assistant in Settings. Turning one on asks first and names
the service. After that, text is sent only when you use a writing tool
(Summarize, Format text, Translate, Check spelling), and only to the service
you chose.

Recordings and transcripts stay on the device and in your own Nextcloud
through Saber's sync. Speech is transcribed on the device with Whisper; the
model (250 MB) is downloaded from huggingface.co only when you ask for it.

Scanning, text recognition and handwriting recognition (also used by
search) run Google ML Kit on the device. ML Kit queues usage reports for
Google (device and app details, a per-install ID, which feature
ran, timings and error codes), and Google offers no switch to turn them off.
The Android manifest removes the upload backend (`CctBackendFactory`), so the
reports are deleted instead of sent. ML Kit still downloads a handwriting
language from Google when you ask for it. The document scanner
runs inside Google Play services, which the app doesn't control.

Translate needs an AI assistant: there is no offline translation. ML Kit
Translate was removed because, the first time it translated, it registered a
random per-install ID with Firebase (`firebaseinstallations.googleapis.com`)
and fetched Remote Config (`firebaseremoteconfig.googleapis.com`) with the
app's package name, signing-key hash and version, and the library has no
switch to stop it.

Upstream Saber can send crash reports to its own Sentry project if you agree
in a dialog. This fork never shows the dialog and never starts Sentry
(`isSentryAvailable` in `lib/data/sentry/sentry_init.dart`).

Upstream Saber's update check is off by default in this fork, because it
looks at upstream's releases, not this fork's (`UPDATE_CHECK` in
`lib/data/flavor_config.dart`). "Check for Saber updates" in Settings turns it
on: it then downloads upstream's version file from GitHub when the app starts,
which sends nothing about you or your notes.

The on-device math recognizer's ONNX Runtime library ships a Microsoft
telemetry client that starts with the app. The Android manifest removes it (see
"On-device backend" in [math_to_latex.md](math_to_latex.md)).
