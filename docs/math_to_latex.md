# Handwritten math → LaTeX: investigation and design proposal

Status: **approved 2026-12-12** with every recommendation below (self-hosted
server with TexTeller, `sbnVersion` stays 19, `HistoricReplace`, replace
handwriting by default, Mathpix later). **Implemented** on branch
`feature/math-to-latex`; see [Implementation status](#implementation-status)
and [Build, install and test on the tablet](#build-install-and-test-on-the-tablet).
Fork state investigated: upstream Saber v1.38.0 + translation commits (`4f965d62`).

---

## Part 1 — Investigation

### 0. Is there an existing "Convert to text"?

No. This fork has no handwriting recognition, no ML Kit dependency, and no
recognizer interface. The only "recognizer" in the codebase is
`one_dollar_unistroke_recognizer`, which the shape pen uses to snap strokes to
lines, circles and rectangles. So `MathRecognizer` would be the first
recognizer interface, and there is no selection flow, loading/error UI,
undo handling or settings to reuse beyond what's described below.

### a) How strokes, images and text are represented, stored and rendered

| Concept | Class (file) | Notes |
|---|---|---|
| Note | `EditorCoreInfo` (`lib/data/editor/editor_core_info.dart`) | pages, background colour/pattern, line height, `nextImageId`, `AssetCache`. `sbnVersion = 19`. |
| Page | `EditorPage` (`lib/data/editor/page.dart`) | `strokes`, `images`, `quill` (one rich-text document per page), `backgroundImage`, `size`. |
| Stroke | `Stroke` (`lib/components/canvas/_stroke.dart`), subclasses `CircleStroke`, `RectangleStroke` | points are `PointVector`s (x, y, pressure); outline polygon built with `perfect_freehand`, cached as `lowQualityPath`/`highQualityPath`. |
| Text | `QuillStruct` (in `page.dart`) | Not a positioned element: one Quill document per page, laid over the canvas. |
| Image | `sealed class EditorImage` (`lib/components/canvas/image/editor_image.dart`) with part files `PngEditorImage`, `SvgEditorImage`, `PdfEditorImage` | position `dstRect`, crop `srcRect`, `naturalSize`, `invertible`, callbacks for move/delete/misc change. |

Rendering:

- Strokes are painted by `CanvasPainter` (`lib/components/canvas/_canvas_painter.dart`): highlighters in a darken layer, then other strokes as filled paths (pencil uses a fragment shader; shapes are stroked).
- Images are widgets: `InnerCanvas` places a `CanvasImage` (`lib/components/canvas/canvas_image.dart`) per image at `dstRect`, which calls the subtype's `buildImageWidget()`. Tap activates it for move/resize; long-press opens `CanvasImageDialog` (invert, download, set as background, delete).

How a new element type would be added — two routes:

1. **A new list on `EditorPage`** (e.g. `equations`) — needs a painter or widget layer, selection, eraser, history, duplicate, export, thumbnail and JSON support: changes to ~8 core files. Older versions ignore the new page key, so the equation is invisible to them, and they delete it the next time they save the note.
2. **A new `EditorImage` subtype** — it inherits placement, move/resize, lasso selection, duplicate, delete, undo, thumbnails and PDF export. `EditorImage.fromJson` chooses the subtype from the `e` (extension) key and falls back to `PngEditorImage` for anything it doesn't recognize, so older versions show it as an image. **This is the route I propose.**

### b) Selection tool and actions

- `Select` (`lib/data/tools/select.dart`) records a lasso `Path`. On release, `onDragEnd` selects strokes with more than 70% of their polygon points inside and images with at least 70% of a 5×5 grid inside. The result is a `SelectResult {pageIndex, strokes, images, path}`, always on one page.
- `Toolbar` (`lib/components/toolbar/toolbar.dart:242`) shows `SelectionBar` (`lib/components/toolbar/selection_bar.dart`) once a selection is finished. It has two buttons, Duplicate and Delete; their callbacks are written inline in `EditorState.build` (`lib/pages/editor/editor.dart:1560-1624`). Picking a colour while a selection exists recolours its strokes.
- Undo: `EditorHistory` (`lib/data/editor/editor_history.dart`) holds a sealed `Historic` (Add, Delete, Move, page insert/delete, Quill change, colour change, background pattern change). `EditorState.undo` (`editor.dart:344`) switches over the types; redo is `undo(historic.reverse())`. **There is no compound or "replace" item**, so "remove these strokes and add an equation" can't be one undo step without a new `Historic`.

### c) Rendering a selection to an image

The existing raster path, `EditorExporter.screenshotPage` (`lib/data/editor/editor_exporter.dart:160`), renders a whole page (background, lines, images, text) through `CanvasPreview` and the `screenshot` package. That's the wrong input for OCR.

Instead, draw only the selected strokes with a `ui.PictureRecorder`:

1. Take the selected strokes, skipping highlighter and laser strokes.
2. `bounds` = union of `stroke.highQualityPath.getBounds()` (the circle/rect bounds for shape strokes).
3. Scale `s` so the ink is about 192 px tall, clamped to 0.25–4×, and so the longer side is at most 1600 px.
4. Padding: `max(16 px, 10% of the longer side)` on every side.
5. Canvas: fill white, then `translate(pad, pad)`, `scale(s)`, `translate(-bounds.left, -bounds.top)`, and draw every stroke **in black** regardless of its colour, because contrast matters more than colour for OCR. Pencil strokes become plain fills (no shader). A stroke whose pen is wider than 15% of the line's median stroke size (the longer side of the box around a stroke's points) is drawn with that narrower pen (`maxPenFraction`): small writing in a thick pen otherwise blurs once it's scaled up. A small tilted `1+1=` (about 50 page units tall, written in the default pen, about 7.4 wide with pressure) was read as `\mathbf{H^{1}}` before this and is read as `1+1=` now (`math_on_device_test`). Normal writing, with strokes at least 5 pen widths long, is drawn as it is.
6. `picture.toImage(w, h)`, then `toByteData(format: png)`.

This takes a few milliseconds on the main isolate, and the function depends only on the strokes, so it can be unit-tested (output size, white corners, ink present). The numbers above are starting values to tune against the sample set.

### d) Save and sync format, and what a new element does to it

On disk, a note is:

- `<name>.sbn2` — BSON of `{v: 19, ni, b, p, l, lt, z: [pages], c}`. Each page is `{w, h, s: [strokes], i: [images], q: quillDelta, b: backgroundImage}`, and each image is `{id, e, i, v, f, x, y, w, h, [sx, sy, sw, sh], [nw, nh], a: assetIndex}`.
- `<name>.sbn2.0`, `.1`, … — asset bytes (image files), indexed by `a`.
- `<name>.sbn2.p` — PNG thumbnail of page 1.
- `.sba` export — a zip of the same files.

Versioning: if a file's `v` is greater than the app's `sbnVersion`, the note opens read-only ("version too new"). Unknown keys are **ignored on read and dropped on write**, because every `toJson` builds a fresh map from fields.

Sync (`lib/data/nextcloud/saber_syncer.dart`): every file in the data folder is encrypted and uploaded as an opaque blob, and the newer modification time wins per file. There is no merging and no knowledge of the format. **A new element therefore changes nothing in how sync works.** The only risk is what an *older* Saber client does when it opens and re-saves a synced note — see "Saved format" below.

---

## Part 2 — Proposal

### Recognition backends

Accuracy columns are **expectations, not measurements**. I found no published handwriting benchmarks for these exact setups, and nothing has been run yet.

| | 1. Self-hosted server (Mac, LAN) | 2. On-device model (ONNX/TFLite) | 3. Mathpix (cloud, opt-in) |
|---|---|---|---|
| Model | TexTeller 0.3B (default); local VLM via Ollama (e.g. Qwen2.5-VL 7B); pix2tex | Only small models fit: Texo / TeXlet ~20M params, ~22 MB int8. TexTeller's ONNX is ~2 GB. | Mathpix `v3/strokes` (sends ink, not an image) or `v3/text` |
| Fractions, exponents | TexTeller good (trained with handwritten subsets); pix2tex weak on handwriting ("kinda done" in its README) | unknown: these models target printed formulas | very good |
| Integrals with limits | TexTeller good; VLM good | unknown | very good |
| Matrices / multi-line | hard for formula-OCR models when handwritten; VLMs handle 2-D layout better but may "correct" the math | likely poor | best of the three |
| Latency | LAN round trip ~50–100 ms + inference (TexTeller roughly 1–3 s on CPU, unmeasured; VLM 3–15 s) | roughly 0.3–1 s on the tablet (extrapolated from TeXlet's ~330 ms browser encoder) | ~1 s + network |
| Setup | Python venv on the Mac, ~1.2 GB download; enter URL and token in Saber | Largest app effort: ONNX Runtime plugin, Dart pre-processing, tokenizer, autoregressive decode loop, model download/storage; +25–40 MB per ABI | API key and a billing account |
| Offline | Yes, if the Mac is reachable (same network, or Tailscale) | Fully offline | No |
| Licensing | TexTeller Apache-2.0 (code and weights), pix2tex MIT, Qwen2.5-VL per model card. Runs in a separate process, so no mixing with GPL code. | ONNX Runtime MIT; Texo/FormulaNet weights AGPL-3.0, which needs checking before shipping inside the app | Proprietary service and terms |
| Platforms | Every platform: the app just makes an HTTP call | Native runtime per platform | Every platform |
| Cost | Free | Free | First 1K strokes sessions/month free, then about $0.01 each (from a Mathpix blog post; check the pricing page) |
| Privacy | Stays on your network | Stays on the device | Note content goes to Mathpix |

**Recommendation: option 1, with TexTeller as the default engine.**

- Best accuracy for the effort: a 0.3B model trained on 80M formula images, including handwritten sets, which can't ship inside an app.
- No APK size increase, nothing leaves your network, and the licensing is clean.
- The same server also runs a local VLM (`--engine ollama`) or pix2tex, so you can compare engines on *your* handwriting by restarting the server, with no app change. The sample set from Step 4 doubles as that benchmark.
- `MathRecognizer` makes options 2 and 3 drop-in later. Option 2 is worth revisiting only if a small handwriting-trained model appears. Option 3 is the accuracy ceiling and fits Saber well, because its strokes endpoint takes ink directly. I'd add it only after you approve it, as an off-by-default backend with a warning.

The server is already drafted: [`scripts/math_server/`](../scripts/math_server/) (`server.py`, README with run instructions, requirements files). It uses only the standard library, offers optional bearer-token auth, has an 8 MB limit and serializes model calls. I smoke-tested its HTTP contract with the mock engine (health, auth, 404/400/413/415/500, output cleanup: 19 checks pass). I have **not** run TexTeller, pix2tex or Ollama through it.

**Update (13 Dec 2026): option 2 is implemented with TexTeller itself.** The estimate above was wrong about size. onnx-community publishes an int8 TexTeller ONNX export that is 318 MB (88 MB encoder, 229 MB decoder), not 2 GB. On the 20 samples it gives exactly the same LaTeX as the full PyTorch model. See "On-device backend" below. The server stays available as a backend.

Network notes for option 1:

- **Android**: the app has no network-security config. I believe Flutter's `dart:io` HTTP client isn't bound by Android's cleartext-traffic policy (Flutter briefly enforced it in 1.22 and then reverted), but I haven't verified this on Android 16. I'll test on the tablet first. If plain HTTP is blocked, the fallbacks are Tailscale HTTPS (no app change) or a network-security config allowing cleartext, which can't be limited to a user-entered IP.
- **iOS**: needs `NSLocalNetworkUsageDescription` in `ios/Runner/Info.plist` for the local-network permission prompt (one key).
- **macOS**: `com.apple.security.network.client` is already in `Release.entitlements`.

### `MathRecognizer` interface

```dart
abstract interface class MathRecognizer {
  String get id; // e.g. 'server'
  Future<MathRecognition> recognize(MathInput input);
}

class MathInput {
  final Uint8List png;                  // rendered selection (section c)
  final List<List<PointVector>> strokes; // raw ink in page coordinates, for stroke-based backends
}

class MathRecognition {
  final String latex;      // normalized; may be invalid, the UI checks it
  final double? confidence; // null when the backend gives none (TexTeller doesn't)
  final String engine;
}

sealed class MathRecognitionException implements Exception {}
// MathServerUnreachable, MathTimeout, MathUnauthorized,
// MathServerError(status, message), MathBadResponse, MathEmptyResult
```

As implemented, `MathInput.strokes` holds the selected `Stroke` objects rather than raw points, because `Stroke.points` is protected upstream and no backend reads ink yet. Validation is `MathTypesetter.validate()`, so `flutter_math_fork` is imported in one file only.

- `ServerMathRecognizer` uses `package:http` (already a dependency): `POST {url}/v1/recognize` with `Content-Type: image/png` and an optional `Authorization: Bearer`, plus a configurable timeout (default 30 s). It's tested with `http/testing.dart`'s `MockClient`.
- `MockMathRecognizer` lives in `test/utils/` for widget tests (scripted results, errors and delays).
- `normalizeLatex()` strips `$…$`, `\[…\]`, `\(…\)`, code fences and `equation` wrappers. `validateLatex()` parses with flutter_math's `TexParser` and returns `null` or the parse error.

### Typesetting in Flutter

**flutter_math_fork 0.7.4**: a pure-Dart KaTeX port, Apache-2.0 (compatible with GPL-3), no WebView. It has a parser API (`TexParser(...).parse()` throws `ParseException`) that I'd use for validation, and `Math.tex(..., onErrorFallback:)` for display. It depends on `flutter_svg >=2.0.0+1 <3.0.0`, which matches Saber's `^2.0.0`.

It is **not** well maintained:

- Last release May 2025 ("support Flutter 3.32"), and no code commits since.
- Issue #119 (`RenderConstrainedLayoutBuilder ... can't be mixed in`, July 2025) is an open compile error on newer Flutter, and PR #127 ("Support Flutter 3.38") is unmerged.
- It imports the in-framework `package:flutter/material.dart`, which Flutter plans to deprecate (Saber has already moved to `material_ui`).

**Verified during implementation:** 0.7.4 as published compiles and renders on Saber's Flutter 3.50.2, so no fork or vendored copy is needed. `test/math_latex_test.dart` typesets 26 common expressions, including `\operatorname`, which the issue tracker reported as broken.

Plan:

1. Make the first Step 3 commit a compile spike.
2. If it compiles, depend on it as is. If not, point `dependency_overrides` at a git fork with the fix — the same pattern `pubspec.yaml` already uses for `flutter_quill` — or vendor it into `packages/flutter_math_fork` with a minimal patch. The second option is self-contained and never conflicts with upstream.
3. Put all typesetting behind one widget, `MathTypesetter`, in a new file, so switching later to `katex` (MIT, pure-Dart KaTeX port, mid-2026) or `val_latex_flutter` (BSD-3, released this month, too new to trust yet) changes one file.

Command coverage, according to its docs (to be verified by a render test list in Step 4):

- Should work: `\frac \dfrac \sqrt[n]{} ^ _ \int \iint \oint \sum \prod \lim \left( \right) pmatrix bmatrix vmatrix cases aligned array \mathbb \vec \hat \overline \partial \nabla \infty \text`.
- Known gaps: `gather`, `align` (use `aligned`), `Vmatrix`, `\operatorname` (reported broken, issue #106), several `\hline`s in one matrix, and `\cancel` renders differently from KaTeX.

### Saved format: exactly what changes

An equation is stored as one more entry in the page's existing `i` (images) list:

```jsonc
{
  // existing image keys, which every Saber version understands
  "id": 12, "e": ".png", "i": 0, "v": true, "f": 0,
  "x": 120.0, "y": 340.0, "w": 260.0, "h": 64.0,
  "sw": 1040.0, "sh": 256.0, "nw": 1040.0, "nh": 256.0,   // sx/sy omitted when 0
  "a": 3,                           // asset file <note>.sbn2.3 = fallback PNG
  // NEW keys, ignored by older versions
  "latex": "\\int_0^1 x^2\\,dx",    // LaTeX source (the source of truth)
  "latexColor": 4278190080          // ARGB ink colour, optional (default black)
}
```

- **New:** the two keys `latex` and `latexColor`, plus one PNG asset per equation (a transparent background and the equation in its ink colour, rendered at about 3× for sharpness). The PNG also carries an `iTXt` chunk, keyword `saber-latex`, holding the LaTeX source.
- **Unchanged:** `sbnVersion` stays 19. No new top-level or page keys, no new file types, nothing different in `.sba` or sync.
- **This version:** `EditorImage.fromJson` gets three lines: if `json['latex'] is String`, build a `MathEditorImage`. That class extends `PngEditorImage` in a new file and renders `latex` live (sharp at any zoom), falling back to the PNG if parsing fails. `srcRect` and `dstRect` are always set, so the old code path that resizes oversized images on first load (which would re-encode the PNG and lose the chunk) never runs.

What older Saber versions (and other synced devices that don't have this fork) do:

| Situation | Result |
|---|---|
| Open a note that contains equations | Opens normally (not read-only). Each equation appears as a normal image that can be moved, resized, inverted in dark mode, downloaded or deleted. |
| Edit and save that note | The `latex` and `latexColor` keys are dropped. The PNG is kept byte-for-byte, because `PngEditorImage` re-saves the asset bytes unchanged. |
| This version reopens a note re-saved by an old version | The equation is a plain image. Its image-options dialog offers "Edit equation" when the PNG's `saber-latex` chunk is present, which restores it. Nothing is lost except until you do that. |
| Sync conflict | Unchanged behaviour: the newer file wins. No corruption either way. |

Alternative: bumping `sbnVersion` to 20 would make old versions open such notes **read-only** instead of dropping the keys. I don't recommend it, because a read-only note on another device is worse than an equation that degrades to an image. It's your call.

Other risk: if upstream Saber ever adds its own image key called `latex`, the two would clash. That's unlikely, and I'll note it in the code.

### UI

Convert flow:

1. Lasso handwriting. `SelectionBar` gets a third button, **Convert math** (`Icons.functions`), enabled when the selection contains at least one non-highlighter stroke. Images in the selection are ignored and left as they are.
2. If the backend is **Off**, a dialog says recognition isn't set up and offers [Open settings] [Type LaTeX instead].
3. Otherwise the selection is rasterized and sent. A modal shows "Recognizing…" with [Cancel].
4. Results:

   | Outcome | What you see |
   |---|---|
   | Success | Editor dialog, filled in |
   | Server unreachable or timeout | "Couldn't reach the math server at `<url>`…" with [Try again] [Type LaTeX instead] [Settings] |
   | 401 | "The server rejected the access token" with [Settings] |
   | 5xx | The server's message, with [Try again] |
   | Bad response | "Unexpected response" with [Try again] |
   | Empty result | "No math recognized" with [Try again] [Type LaTeX instead] |
   | Invalid LaTeX | Editor dialog opens anyway, with the parse error shown and Insert disabled until it parses |

5. **Editor dialog:**
   - A thumbnail of the ink that was sent, so you can compare.
   - A monospace LaTeX field (FiraMono is already bundled).
   - A live typeset preview, debounced about 150 ms, with the parse error underneath when there is one.
   - Buttons: [Try again] [Copy LaTeX] [Cancel] [Insert].
6. **Insert:**
   - The equation is placed over the selection's bounds, scaled to the ink height and left-aligned. In "keep handwriting" mode it goes just below the selection instead.
   - It's drawn in the selection's dominant stroke colour (`Select.getDominantStrokeColor()` already exists).
   - In replace mode the strokes are removed.
   - One undo step restores the strokes and removes the equation.
   - The new equation becomes the selection, so it can be moved straight away.

Editing later: long-press an equation. `CanvasImageDialog` gains **Edit equation** (the same editor, filled in; saving re-renders the PNG; undoable) and **Copy LaTeX**. The existing **Download** item exports the PNG.

Undo: I propose a new `HistoricReplace({removedStrokes, removedImages, addedStrokes, addedImages})`. Its reverse swaps the two sides. It costs about 15 lines in `editor_history.dart` and about 12 lines in `EditorState.undo`. The alternative needs no history change but takes two undo steps (Delete + Add).

### Settings

A new "Math recognition" section in Settings (a widget in a new file, one line added to `settings.dart`):

| Setting | Default | Stored as |
|---|---|---|
| Backend: Off / Self-hosted server / On this device (Android) (Mathpix only after you approve it) | **On this device** on Android, otherwise **Off** | `PlainStow` |
| Server URL, e.g. `http://192.168.1.20:8765` | empty | `PlainStow` |
| Access token | empty | `SecureStow` |
| [Test connection] → `GET /v1/health` | – | – |
| After converting: Replace handwriting / Keep handwriting | Replace | `PlainStow` |
| Convert automatically (On this device only) | Off | `PlainStow` (`mathAutoConvert`) |

Handwriting is never sent anywhere until you choose the server backend and enter a URL. The on-device backend sends nothing; its only network use is downloading the model.

On Android the backend list also has **On this device**, and it is the default there. It shows a *Download model* button (318 MB, from a pinned huggingface.co revision, checked against SHA-256) and, once installed, *Delete model*. With *Convert automatically* on, or *Answers* on and the math solver on for the note, the model also downloads by itself the first time you write in the note or turn its math solver on, at most once per app run (a failed or deleted download is not retried until the app restarts). The model is stored in the app's support folder (`math/texteller3-int8/`), never in the notes folder, so it is not synced. The backend is stored as `MathBackend.onDevice`, which is appended to the enum so the stored values for Off and Server don't change.

### PDF export

`EditorExporter.generatePdf` rasterizes each page (images included, at 2× page resolution) and draws most strokes as vectors on top. Equations will therefore appear in exported PDFs **as raster images** (sharp at 2×), not as vector graphics or selectable text. I'll verify this in Step 4 and report the result. Vector equations in PDFs would mean converting glyph paths into PDF graphics, which is out of scope.

### Files

New files (isolated from upstream):

```text
lib/data/math/math_recognizer.dart          interface, models, exceptions
lib/data/math/server_math_recognizer.dart   HTTP backend
lib/data/math/latex_utils.dart              normalize + validate
lib/data/math/selection_rasterizer.dart     strokes -> PNG (section c)
lib/data/math/png_text_chunk.dart           read/write the iTXt chunk
lib/data/math/math_prefs.dart               4 settings (or appended to Stows)
lib/components/canvas/image/math_editor_image.dart
lib/components/math/math_typesetter.dart    the only file importing flutter_math_fork
lib/components/math/math_edit_dialog.dart
lib/components/math/math_conversion.dart    orchestration: rasterize, recognize, dialog, insert, history
lib/components/settings/math_settings.dart
scripts/math_server/*                       (already drafted)
test/math_*_test.dart, test/utils/mock_math_recognizer.dart
```

Edited upstream files (small, additive):

| File | Change |
|---|---|
| `pubspec.yaml` | `flutter_math_fork` (+ override if needed) |
| `editor_image.dart` | import + 3-line dispatch |
| `editor_history.dart` | `HistoricReplace` |
| `editor.dart` | undo case + one callback that delegates to `math_conversion.dart` |
| `toolbar.dart`, `selection_bar.dart` | pass through and add the button |
| `canvas_image_dialog.dart` | 2 items for equations |
| `settings.dart` | 1 line |
| `en.i18n.yaml` | a new top-level `math:` section, about 30 strings; other locales fall back to English via slang |
| `strings*.g.dart` | regenerated with `dart run slang` |
| `ios/Runner/Info.plist` | 1 key |
| `prefs.dart` | only if the settings can't live in their own file |

### Commit plan

1. Math server script + this doc.
2. flutter_math_fork compile spike on Flutter 3.50 (with an override or vendored copy if needed), plus `MathTypesetter` and LaTeX normalize/validate with tests.
3. `MathRecognizer`, the server backend and `MockClient` tests.
4. `MathEditorImage`, the PNG chunk, the dispatch, and serialization round-trip tests, including "old-version re-save then reload".
5. Selection rasterizer and tests.
6. `HistoricReplace` and its undo/redo test.
7. UI: SelectionBar button, conversion flow, editor dialog, image-dialog items, i18n strings, widget tests with the mock recognizer.
8. Settings, prefs and the iOS plist key.
9. PDF export check, build/install/test-on-tablet instructions and the sample equation set.

### Implementation status

Commits on `feature/math-to-latex` (none pushed):

| Commit | What |
|---|---|
| `8774cd65` | This document and `scripts/math_server/` |
| `a5462a58` | `MathTypesetter` (flutter_math_fork) and `normalizeLatex` |
| `b896824c` | `MathRecognizer`, `ServerMathRecognizer`, `MockMathRecognizer` |
| `c17aeb95` | `MathEditorImage`, `PngTextChunk` (`saber-latex` iTXt), the `EditorImage.fromJson` dispatch |
| `6301a3a6` | `SelectionRasterizer` and `HistoricReplace` (one undo step) |
| `ebf03528` | Convert math button, editor dialog, error handling, image-dialog items, settings, strings, iOS key |
| `bf2cdedc` | Export check and this guide |
| `3562cba9` | On-device recognizer: ONNX Runtime FFI binding, TexTeller preprocessing, tokenizer, generation, model download |
| `a4e3d4f9` | *On this device* backend in settings, model download/delete, ONNX Runtime in the Android build |
| `2a0fc090` | ONNX Runtime telemetry turned off (`DisableTelemetryEvents`) |
| `a7e3cdce` | Uncertain symbols underlined in the equation dialog, with one-tap alternatives |
| `682a00e1` | Automatic conversion after a pause in writing; on-device is the default on Android; the model downloads by itself |
| `9f560f06` | LaTeX command suggestions while typing in the equation dialog |
| `58c1a6f6` | Offline calculator for the recognizer's LaTeX (`LatexCalculator`) |
| `ac2446f7` | Answers in your handwriting: built-in digits, learning your own (`HandwritingGlyphs`) |
| `d52ca548` | Answers after `=`, variables, live updates, the `mx` page key, the *Answers* setting |
| `bbe6c16e` | Spaced-out lines (`1 + 2 =`) kept together; answers as thick as the ink |
| `e637ab32` | Lines read again when undo or redo puts strokes next to them |
| `79c712c0` | Graphs: graph button, `GraphEditorImage` (`graph` image key), graph view with sliders |
| `7bac3dc8` | Graphs redrawn when a note variable they use changes; graph changes saved |

The saved format is exactly as described in "Saved format" above: `sbnVersion` stays 19; an equation is a normal PNG image entry plus `latex` and `latexColor`; the PNG carries a `saber-latex` iTXt chunk. Answers add the page key `mx` and graphs the image key `graph` (see "Answers and variables" and "Graphs").

Verified on this PC (Windows, Flutter 3.50.2):

- `flutter analyze lib test`: no issues.
- New tests, all passing:
  - `math_latex_test`: normalization, validation, and typesetting of 26 expressions.
  - `math_recognizer_test`: request, response, every error, health check, and URL parsing, using `MockClient`.
  - `math_editor_image_test`: PNG chunk validity and CRCs; saving and loading a note; an old Saber version re-saving the note, with the LaTeX recovered from the PNG.
  - `math_conversion_core_test`: rasterizer scaling and output; `HistoricReplace` undo and redo in the editor.
  - `math_conversion_test`: placement; PNG rendering; the editor dialog; the whole Convert flow with the mock recognizer (insert, one undo step, redo, server unreachable leading to typing the LaTeX, cancel); editing, including an equation recovered from a plain image.
  - `math_export_test`: equations appear, in their ink colour, when a page is rasterized for export, and the PDF contains the page image.
- The whole suite has the same 53 failures on clean `main` and on this branch: golden screenshots that differ on Windows, and one file-locking error. No new failures.

PDF export: equations **do** appear in exported PDFs, but as part of the page's raster image at 2× resolution, not as vector graphics or selectable text. Strokes stay vector as before. PNG export is unaffected.

### On-device backend

TexTeller runs inside the app through ONNX Runtime. The handwriting never leaves the tablet.

| File | What |
|---|---|
| `lib/data/math/onnx_runtime.dart` | The ~20 ONNX Runtime C API functions needed, called through `dart:ffi` |
| `lib/data/math/texteller/texteller_image.dart` | TexTeller's preprocessing: blend onto white, grayscale, trim the border, resize to fit 448 × 448, normalize, pad |
| `lib/data/math/texteller/texteller.dart` | Token decoding (byte-level BPE plus LaTeX tokens), greedy generation with the decoder cache, the ONNX Runtime backend |
| `lib/data/math/texteller/texteller_model.dart` | The four model files, the pinned revision, download with size and SHA-256 checks, the settings status |
| `lib/data/math/on_device_math_recognizer.dart` | `MathRecognizer` that keeps the model loaded in a background isolate, and frees it after a minute without use or when you leave the note |

Why FFI and not a plugin: `flutter_onnxruntime` needs iOS 16 and macOS 14 (Saber supports iOS 15 and macOS 12), runs inference on Android's main thread, and, like every platform-channel plugin, can't run in `flutter test`. `fonnx` keeps its general session API private. The FFI binding works in tests on Windows with the `onnxruntime.dll` from the Python package. On Android the library comes from Maven (`onnxruntime-android` 1.32.0); other platforms don't offer the backend.

That Maven package also registers a start-up provider, `ai.onnxruntime.TelemetryInitializer`. When the app opens, before any Dart code runs, it creates a client for Microsoft's telemetry collector (`mobile.events.data.microsoft.com`), so `DisableTelemetryEvents` alone comes too late to stop it. `android/app/src/main/AndroidManifest.xml` removes the provider with `tools:node="remove"`, and the binding still calls `DisableTelemetryEvents` when it creates the runtime. With the provider removed, ONNX Runtime logs "Android telemetry is unavailable because the 1DS Java HttpClient was not initialized" and recognition works as before (checked on the emulator).

Preprocessing is pixel-exact against Pillow: it ports Pillow's integer alpha blend and its fixed-point bicubic resampling. Confidence is the geometric mean of the chosen tokens' probabilities.

Measured on this PC (Windows, 4 threads):

- All 20 samples (5 synthetic handwriting, 15 typeset) give exactly the LaTeX that TexTeller's own pipeline gives.
- Loading the model takes 1.5–2.2 s; reading a short line once it's loaded, about 0.4 s. So the model is loaded once and kept (see *Answers* below).
- About 0.6 GB more memory while the model is loaded (measured in Python with the same files).

To run the real-model tests:

```powershell
$env:SABER_ONNXRUNTIME = "<path to onnxruntime.dll, e.g. from pip install onnxruntime>"
$env:SABER_TEXTELLER_MODEL = "<folder with encoder.onnx, decoder.onnx, vocab.json, added_tokens.json>"
flutter test test/math_on_device_test.dart
```

Without these variables those three tests are skipped; the rest (preprocessing against Pillow output, tokenizer, generation, download) always run.

On Android (an x86_64 emulator, Android 16, on this PC): the model downloaded in the app and passed its checks, and Convert math on handwritten "1+2=3" gave `1+2=3`. The spinner was still showing at 2 s and the result was there at 6 s; the exact time wasn't measured, and the emulator is not representative of the tablet. With `682a00e1`, writing "1+2=3" with the pen and lifting it turned it into the equation by itself within about 6 s, with no lasso or dialog. One undo brought the ink back, and it was still ink 10 s later. Not yet run on the arm64 tablet.

### Uncertain symbols

Generation already scores every token at each step, so the runners-up cost nothing extra: no beam search, no extra model runs, no change to the model or its input.

- `MathRecognition.tokens` gives each symbol's position in the LaTeX, its probability, and up to four alternatives above 2% (on-device only; the server reports none). Alternatives that would unbalance braces are dropped.
- The equation dialog underlines symbols below 80% and lists their alternatives as chips (for example `x → \times`, `1 → l`). Tapping one swaps it in. Flags follow the text as you edit and disappear when you change their symbol.
- An alternative is the model's next choice *at that position*, given what came before. Swapping it doesn't re-decode the rest, so a swap that changes the structure (say `(` for `\left(`) can leave the remainder wrong. Beam search would fix that, at about k times the compute and cache memory.

On the 20 samples, 3 had a token below 95% and none below 80%, so clean input shows no flags.

### LaTeX command suggestions

`lib/data/math/latex_completions.dart`: typing a command in the equation dialog's LaTeX field shows chips for the matching ones. For example, `\fr` offers `\frac{}{}` and `\sq` offers `\sqrt{}` and `\sqrt[]{}`.

- Tapping a chip replaces what you typed and puts the cursor in the first blank. Commands without arguments, like `\alpha`, get a space after them so the next letter can't run into them.
- The list has 172 commands, most used first: structures, Greek letters, operators, relations, arrows, symbols, functions. Matching capitals come first (`\D` offers `\Delta` first). Every entry is checked to parse with flutter_math.
- Suggestions appear only when the cursor is at the end of a command name, never after `\\` (a line break).
- Matching is a prefix search over that list on each keystroke, on the UI isolate, which is cheap enough not to need its own isolate. It never calls the recognition model.
- The chips count as part of the text field, so the field keeps focus and the keyboard stays up. When the keyboard makes the dialog short, they scroll into view.

### Automatic conversion

Off by default (Settings → *Convert automatically*): handwriting stays ink, and Answers works without it. Its LaTeX is still used for search and, if you choose, PDF export (see "Math in PDFs and search").

`lib/components/math/math_auto_converter.dart`, hooked into the editor in three places (stroke start, stroke added, dispose):

1. Only strokes written since the note was opened are candidates, from the fountain pen, ballpoint pen or pencil. Highlighter strokes and shapes don't count. Existing notes are never converted when you open them.
2. When the pen has rested for 2 s (at once after an `=`, see *Answers*), candidates are grouped by distance. Strokes join a group within 0.6 line heights horizontally and 0.4 vertically, so symbols, superscripts and fractions stay together and separate lines don't. On the same line (centers within half a line height) they join within 1.2 line heights, because operators are often spaced out (`1 + 2 =`).
3. Each group that has new strokes is rasterized and recognized in the background isolate.
4. A group is converted only if all of these hold:
   - It looks like math: an operator or structure (`=`, `+`, `^`, `\frac`…) and at least three symbols.
   - It isn't words: TexTeller writes a handwritten word as a run of letters (`hello`, `meetingnotes`), so four letters in a row mean text.
   - Confidence is at least 90% and no symbol is flagged as uncertain.
5. What happens otherwise:
   - Text is never looked at again.
   - Anything unsure stays a candidate, so writing more next to it (`3x`, then `+1=7`) gets the whole group checked again.
   - Doubtful math is left as ink. Lasso it and use Convert math to see the dialog and its fixes.
6. Each conversion is one `HistoricReplace`: one undo brings the ink back. Undone ink is not converted again.
7. Starting a new stroke postpones the check. A result that arrives after you started writing again is thrown away and retried after the next pause.
8. It follows *Replace handwriting*, and it never runs for the server backend.

### Answers and variables

Like Math Notes on iPad: write `12×4=`, pause, and `48` appears after the `=` in your handwriting. All offline, on the on-device backend only. Setting: *Answers*, on by default.

**The math solver, per note.** Answers are written only in notes with the math solver on, and it's **off by default**, in new notes and in notes made before 15 Dec 2026. Turn it on or off in the ✨ (writing tools) menu in the note's top bar: *Math solver*, under the writing tools (`lib/components/math/math_solver_switch.dart`). It's shown on devices with the on-device backend (Android), and greyed out with a hint while *Answers* is off in settings or the backend isn't *On this device*. Turning it on answers what you wrote since opening the note. As always, handwriting from before the note was opened isn't read, so to get an answer for an older line, write it again. Turning it off stops answering; answers already written stay as ink. It isn't an undo step. While it's off, new strokes are only remembered (at most 200), so nothing is read and the model isn't loaded or downloaded for that note.

Saved format: one root key, `"mathSolver": true`, saved only while it's on (`EditorCoreInfo.mathSolverKey`). The file version doesn't change. Older versions and upstream Saber ignore the key when they open the note and drop it if they save the note, which turns the solver off again for that note. It syncs with the note (Nextcloud, SaberPlus Sync) like the rest of the file.

1. `lib/data/math/latex_calculator.dart` evaluates the recognizer's LaTeX:
   - numbers, `+ - × · ÷ /`, implied multiplication (`2x`, `2(x+1)`)
   - powers, roots, `\frac`, `| |`, `!`, `%`, degrees, π and e
   - `sin cos tan` (radians), their inverses and `sinh cosh tanh`, `ln`, `log`, `log_b`, `exp`
   - single-letter variables, with subscripts, and Greek letters

   Equations are solved separately (see "Solving equations" below). Answers are exact up to 10 significant digits, with no exponent; one that doesn't end by then, like 22/3 or π, keeps 6 (`7.33333`), so it fits beside the line; there's no answer for division by zero, overflow or an unknown variable.
2. After a pause, `MathAutoConverter` reads each new group of strokes as before. A line that ends in `=` (`2+3=`, or `x=2+3=`, which also defines x) or that defines a variable (`x = 5`, `y = 2x + 1`) stays ink, with recognition confidence of at least 60%. Everything else is converted as before (if *Convert automatically* is on).
3. `lib/components/math/math_answers.dart` evaluates the lines in reading order (by page, then top to bottom), so a definition applies to the lines below it. A later definition overrides an earlier one.
4. Live updates: `autosaveAfterDelay` runs after every change, including erasing, moving, undo and redo, and calls `MathAutoConverter.onNoteChanged`:
   - Writing next to a line reads the line and the new strokes again together.
   - Erasing part of a line reads what's left again.
   - Deleting a line removes its answer; undo brings both back.
   - Strokes that undo, redo or paste put next to a line get the line read again.
   - When a definition changes, every answer that depends on it is rewritten at once. Only the edited line is recognized again.
   - If a line moves, its answer is rewritten next to it.
   - If you write your own answer (`2+3=5`), the line is no longer answered and stays ink. It isn't converted to an equation either.
5. Answers are ordinary strokes in the pen, color and size of the line's ink, as tall as its digits. They aren't undo steps: they follow from the lines. `EditorHistory.markChangedOutsideHistory` makes sure they're saved.
6. Your handwriting: `lib/data/math/handwriting_glyphs.dart` learns your digits, `-`, `.`, `=`, `,` and lowercase letters from lines that were recognized confidently and split cleanly into one group of strokes per character. Up to 5 samples per character are kept, in the app's support folder (`math/glyphs.json`), on this device only, never synced or sent. Until a character has been learned, a built-in hand-drawn one is used. Repeated digits cycle through the samples so they don't look stamped. A learned digit is drawn at the line's digit height and on its baseline, whatever its size in the line it was learned from, so a 4 you once wrote big or low doesn't come out that way in every answer. Answers are as tall as the median digit of their line (when the line splits into characters as above), so one big digit, like a coefficient, doesn't make a big answer.
7. Your writing comes first. An answer appears as if written: its strokes one after another, each drawn left to right, 400 ms a stroke and at most 1.6 s (`lib/components/canvas/stroke_reveal.dart`, a clip in `CanvasPainter`; only the screen is animated, the strokes are saved whole at once; off when the device turns animations off). If you put the pen down after the pause and before the answer appears, it isn't written, and the line is read again with what you wrote, so your own answer stays and none is added. An answer is never written over your ink. A calculation, a line ending in `=` (`12+30=`, `x+1=` after `x=4`, or `y = 3+4 =`), is answered on its line, after the `=`, and nowhere else, so it reads as one equation (`x+1=5`): a value alone on the next line would mean nothing. If your strokes are after the `=` or the answer would run off the page, it's left out, since an answer cut off at the edge could read as another number. Only a solution, written in full (`x = 3`), goes on the next line (see "Solving equations"). If you later write over an answer, a calculation's is removed; a solution's moves to its other place, or is removed if that's taken too. If you write your own answer after one of ours, ours is removed.
8. Speed. A line is read as soon as its `=` is finished instead of after the usual 2 s pause, when the last two strokes look like an `=`: both flat, about as long, one above the other (`MathAutoConverter.looksLikeEquals`). Its answer still waits until the pen has rested for 0.8 s, so you have time to start writing your own; if the pen touches down before then, the read is thrown away as usual. A stroke you finish while a line is being read (the `9` of `2x=9`, when the read of `2x=` started before you lifted the pen) is read with that line as soon as the read ends; before 14 Dec 2026 it was dropped, and the line kept `2x=` with no solution. So the answer appears after 0.8 s or after the read, whichever is later. Not with automatic conversion on, which would typeset the first half of an equation. The on-device model starts loading in the background with your first stroke in a note and stays loaded, so reading the line takes about 0.4 s instead of about 2 s (measured on the PC, 4 threads). On the Galaxy Tab S10 FE the answer starts about 0.9 s after the `=` is finished, and 1.0 s for the first answer after opening the app (it was 1.7 s while the read waited for the pause, and 4.7 s while the model was loaded for every read); drawing it takes another 0.3 s. Timed inside the app there (14 Dec 2026), a read takes about 0.65 s: 0.47 s for the encoder, 0.16 s for six decoder steps and 0.03 s to prepare the image, plus 0.04 s to rasterize the strokes. 4 threads is the fastest of 1 to 8 (1: 1.65 s, 2: 1.0 s, 3: 0.74 s, 5 to 8: 0.71 to 0.76 s), and 4 is the default. ONNX Runtime 1.32 already uses the CPU's int8 matrix instructions. So the 0.8 s pause, not the read, sets when the answer appears; only a shorter pause would make it sooner.

**Saved format.** `sbnVersion` is unchanged. Each page with calculations gets one new key, `mx`, ignored by older versions. Stroke numbers are indices into the page's `s` list:

```jsonc
"mx": {"l": [
  {"t": "12\\times4=", "s": [0, 1, 2, 3, 4, 5], "a": [6, 7], "r": "48"},  // ink, answer strokes, answer
  {"t": "x=5", "s": [8, 9, 10, 11]}                                       // a definition: no answer
]}
```

| Situation | Result |
|---|---|
| Older Saber opens the note | The answers are ink, like everything else. |
| Older Saber saves it | `mx` is dropped. Back in this version, the answers are plain ink and the lines aren't known until you edit one. |
| Stroke indices don't match (e.g. edited elsewhere) | That line is skipped on load. Nothing else changes. |

### Solving equations

Like Samsung Notes' math solver, but live and in your handwriting: write `2x + 3 = 7`, pause, and `x = 2` appears after it. All offline. Setting: *Solve equations*, on by default; it needs *Answers*.

1. `LatexCalculator.parseLine` reads `left = right` with at least one variable as an `EquationLine` (before, these were "anything else" and could be converted to an equation image). Definitions (`x = 5`, `y = 2x + 1`) are unchanged.
2. An equation is solved when exactly one of its variables has no value at that point in the note (`ax + 1 = 7` with `a = 3` above it is solved for x), and that variable is a single lowercase letter. Then the line stays ink, like a calculation.
3. `lib/data/math/equation_solver.dart` finds the real solutions:
   - Polynomials up to degree 10 (`3(x-1) = 2x+5`, `x^2 = 2`, `(x-1)(x-2)(x-3) = 0`): exactly, up to rounding. Quadratics by formula; higher degrees by bracketing each root between the roots of the derivative.
   - Anything else (`\sqrt{x} = 3`, `2^x = 8`, `\frac{1}{x} = 4`, `|x| = 5`, `\log x = 2`): searched numerically between -10,000 and 10,000, closer together near 0. A sign change is narrowed down by bisection and kept only if the sides really meet there (so `\frac{1}{x}` jumping at 0 isn't a solution); touching 0 without crossing is found too.
   - Results within 10⁻⁹ of a whole number are rounded to it, then written like answers (see above).
4. The solution is written on the next line, under the equation's left edge, as you would by hand (beside the equation, on its baseline, if that's taken by your ink or off the page): `x = 2`, or `x = -2, 2` for several, in the line's pen and color. Nothing is written when there's no real solution (`x^2 = -1`), every number is one (`x = x`), or there are more than 4 (`\sin x = 0.5` repeats forever).
5. Working out an equation step by step doesn't repeat the solution on every line: a solution is left out when the next step says the same (`2x + 3 = 7`, then `2x = 4`, then `x = 2`: only the last line, a definition, is left, and it gets nothing written). The next step is the next line below in the same column, so an equation written beside another, in a second column, keeps its solution.
6. A solution doesn't define the variable. `x = 2` from one equation doesn't stop the next equation in x from being solved.
7. With *Solve equations* off, equations are converted to equation images as before (if *Convert automatically* is on). With it on, equations it can solve stay ink; equations with two or more unknowns (`x^2 + y^2 = 1`) are still converted.

Not done: systems of equations, complex solutions, solutions beyond ±10,000 for non-polynomials, Greek or subscripted unknowns (`\theta`, `x_1`), and uppercase unknowns.

**Saved format.** Nothing new: an equation and its solution are an `mx` line like a calculation, e.g. `{"t": "2x+3=7", "s": [...], "a": [...], "r": "x = 2"}`. Older versions keep the solution as ink.

### Math in PDFs and search

The math Answers has read (the `mx` lines) stays ink in the note. Its LaTeX is used only here:

- **Search** (`NoteExtractor`): each line's LaTeX, plus the answer it wrote, is indexed as math, like equation images. The index's version went from 1 to 2, so it's rebuilt once. The index is only on the device and isn't synced.
- **PDF export**: if a note has math (`mx` lines whose strokes are all still there, or equation images), *Export as PDF* asks how math appears. From Home with several notes selected, it asks once, for the first note with math. Cancel stops the export.
  - *Handwriting*: as before.
  - *Typeset*: each line and its answer are replaced by an equation image, where the ink started, in the ink's colour. `12\times4=` with the answer 48 becomes `12\times4=48`; a solved `2x+3=7` becomes `2x+3=7\qquad x = 2`. This happens on a copy, so the note keeps the handwriting. A line that can't be typeset stays handwritten.
  - *Handwriting with hidden LaTeX*: looks like *Handwriting*, with each line's LaTeX as invisible text over it, stretched to the ink's bounds, so PDF readers can find and copy it. The PDF's built-in font only has ASCII, so other characters become spaces (the calculator's LaTeX is ASCII).
- Code: `lib/components/math/math_pdf_export.dart`; `EditorExporter.generatePdf` takes `math:` (default `.handwriting`).

### Graphs

Lasso a function such as `y = 2x + 1` and tap the graph button (after Σ in the selection bar). A graph appears below the ink, in one undo step; the ink stays. All offline.

- Graphable means `y = …` (any single-letter name) with exactly one variable the note doesn't define. That variable goes on the horizontal axis; any others (`y = ax^2` with `a = 2` written in the note) are parameters. `f(x) = …` isn't supported.
- Lasso a graph together with another function to add it to that graph, in a new colour.
- Select a graph and tap it again (or use *Open graph* in its image menu) to open the full-screen graph view:
  - drag to pan, pinch to zoom
  - touch a curve to read its value
  - one slider per parameter, which changes only the view
  - *Done* keeps the view you chose and redraws the graph on the page
- When a calculation changes a parameter's value, the graph is redrawn (`MathAnswers` calls `GraphEditorImage.refresh`).
- Curves break at asymptotes (`1/x`, `tan x`) and where they're undefined. The default view is x from −10 to 10, with y fitted to the curves.
- Files: `lib/components/math/math_graph.dart` (functions, sampling, viewport, painter, PNG rendering), `lib/components/math/math_graphs.dart` (graph button, placement, opening the view), `lib/components/math/graph_view.dart`, `lib/components/canvas/image/graph_editor_image.dart`.

**Saved format.** A graph is a normal PNG image entry (1080×720, transparent, drawn for a light page and inverted in dark mode like equations) plus one new key, ignored by older versions:

```jsonc
"graph": {"f": ["y=2x+1", "y=ax^{2}"], "v": [-10.0, 10.0, -6.5, 6.5]}  // functions, view: xMin, xMax, yMin, yMax
```

Older Saber shows the PNG as a picture and drops `graph` when it saves; the graph then stays a picture in this version too. Unlike equations, the functions aren't also stored inside the PNG.

### 3D graphs

Lasso a function of two variables, such as `z = x^2 - y^2` or `z = \sin(x^2 + y^2)`, and tap the same graph button. You get a 3D surface below the ink, in one undo step, also offline: a shaded surface with a light wireframe in a box with labelled axes, coloured by height (viridis).

- Graphable means `z = …` (any single-letter name) with exactly two variables the note doesn't define. The axes are `x` and `y` when those are used, otherwise the first two of `s, t, u, v`, otherwise the first two alphabetically. Any other variable the note defines is a parameter, as in 2D.
- Lasso a 3D graph together with another surface to add it to that graph. Several surfaces are coloured by function instead of by height, using the 2D graph colours.
- 2D and 3D functions can't share a graph. Lassoing a 3D function with a 2D graph, or a 2D function with a 3D graph, shows *"A graph can't have both 2D and 3D functions…"* and changes nothing.
- Select a 3D graph and tap it again (or use *Open graph*) to open the full-screen 3D view:
  - drag to rotate, pinch (or scroll) to zoom
  - tap the surface to read its point `(x, y, z)`
  - a reset button
  - parameter sliders that change only the view
  - *Done* keeps the rotation and zoom and redraws the picture on the page
- Rotating only re-projects and re-sorts the cached mesh. Zooming or moving a slider samples it again. The default view is x and y from −3 to 3, azimuth −60°, elevation 30°, with z fitted to the surface (2nd–98th percentile, so poles don't flatten the rest).
- Pure Dart: a 40×40 grid, two triangles per cell, sorted back to front and drawn in one `drawVertices` call.
  - Where the surface is undefined (`\sqrt{9-x^2-y^2}`), each triangle is cut at the domain's edge, found by bisection.
  - Triangles that jump across a pole (`y/x`) are left out.
  - The surface is cut at the top and bottom of the box.
- Variable changes redraw it like a 2D graph (`Graph3DEditorImage` is a `GraphEditorImage`, so `MathAnswers` refreshes it).
- Files: `lib/components/math/math_graph_3d.dart` (functions, viewport, mesh, projection, painter, PNG rendering), `lib/components/math/graph_3d_view.dart`, `lib/components/canvas/image/graph_3d_editor_image.dart`. Small hooks: `EditorImage.fromJson` and `MathGraphs`. `renderPainter`, `GraphPainter.paintPoint` and `GraphParameterSlider` are shared with 2D.

**Saved format.** Like a 2D graph, it's a normal PNG image entry (1080×720, transparent, inverted in dark mode), plus one new key:

```jsonc
"graph3d": {
  "f": ["z=x^{2}-y^{2}"],        // functions, as in 2D
  "v": [-3.0, 3.0, -3.0, 3.0],   // xMin, xMax, yMin, yMax
  "z": [-9.0, 9.0],              // zMin, zMax
  "r": [-60.0, 30.0]             // azimuth, elevation, in degrees
}
```

It deliberately isn't stored under `graph`. Builds of this fork with only 2D graphs would read `z = f(x, y)` there as a curve in `x`, with `y` as a parameter. They would redraw it as a 2D plot as soon as the note defined `y`, or when the graph was opened and closed with *Done*. They would also drop the 3D view on save.

The 3D key also has nothing in common with `sbnVersion` (unchanged). Each version treats it as follows:

| Version | Result |
|---|---|
| This version | Loads it as a 3D graph. Missing or invalid `v`, `z` or `r` fall back to the defaults, and non-string functions are skipped. |
| Older builds of this fork (equations, 2D graphs) and upstream Saber | They know neither `latex` nor `graph` on this entry, so it loads as a plain PNG image. The picture is shown as saved. It can be moved, resized and deleted, but it's never redrawn and has no *Open graph*. |
| Any of those saves the note | `graph3d` is dropped, and the PNG is kept byte for byte. The graph is a picture from then on, in this version too. |

### Build, install and test on the tablet

**Prerequisites on the build machine** (on this PC the Android SDK is in `D:\Android\Sdk`):

- Android SDK with platform 37, build-tools, platform-tools (`adb`) and the NDK (Android Studio's SDK Manager installs them). Gradle asks for NDK 28.2.13676358, Flutter's default. Saber's CI also sets `ANDROID_NDK` to 29.0.14206865; if the native build complains, install that one too and set `ANDROID_NDK_HOME` to it.
- JDK 25, which is what Saber's CI uses.
- Rust via [rustup](https://rustup.rs): `super_native_extensions` builds native code through `native_toolchain_rust`.
- The pinned Flutter in `submodules/flutter` (3.50.2).

**Build** (PowerShell, from the repo root):

```powershell
$env:PATH = "$PWD\submodules\flutter\bin;$env:PATH"
flutter doctor
flutter build apk --release --split-per-abi
```

If the repo and the pub cache are on different drives (here D: and C:), Kotlin's incremental compiler fails with "this and base files have different roots". Add `--android-project-arg=kotlin.incremental=false`; no file needs to change.

The arm64 APK is about 91 MB, of which 36 MB is ONNX Runtime (`libonnxruntime.so`, stored uncompressed).
The tablet's APK is `build\app\outputs\flutter-apk\app-arm64-v8a-release.apk`. On macOS the same commands work with `export PATH="$PWD/submodules/flutter/bin:$PATH"`.

**Signing — read before installing.** Without `android/key.properties`, the APK is signed with the repo's fallback key. If Saber from Google Play is installed on the tablet, `adb install` fails with `INSTALL_FAILED_UPDATE_INCOMPATIBLE`, because the app ID is the same and the signature is different. Uninstalling the Play version **deletes notes stored only on the tablet**. Sync them to Nextcloud or export them first.

**Install:**

1. On the tablet, enable Developer options (Settings → About tablet → Software information → tap *Build number* seven times).
2. Turn on *USB debugging*, connect the tablet, and accept the prompt.
3. Run:

```powershell
adb devices
adb install -r build\app\outputs\flutter-apk\app-arm64-v8a-release.apk
```

**On-device (no server):** open Settings → Math recognition. *On this device* is selected. Tap *Download model*, or just write in a note and wait: it downloads by itself, 318 MB, so use Wi-Fi. When it says *Installed*, skip to "Test with the S Pen".

**Start the server** (only for the server backend) on the Mac, following `scripts/math_server/README.md`:

```sh
export SABER_MATH_TOKEN="$(openssl rand -hex 16)"
python server.py --engine texteller
```

It prints its LAN URL.

**Configure Saber** under Settings → Math recognition:

1. Set Backend to *Self-hosted server*.
2. Enter the URL, e.g. `http://192.168.1.20:8765`, and the token.
3. Tap *Test connection*. **Do this first.** It's also the check that Android 16 allows plain HTTP from the app. If it reports "Couldn't reach", but `curl` from another machine works, the most likely cause is cleartext blocking. The workaround is Tailscale HTTPS (`tailscale serve 8765`) with the `https://….ts.net` URL.

**Test with the S Pen:**

1. In a new note, write an equation from the list below.
2. Lasso it with the Select tool and tap **Convert math** (the Σ icon in the selection bar).
3. Compare the preview with your handwriting, fix the LaTeX if needed, and tap Insert. The equation replaces the ink in the same colour and at about the same height.
4. Undo once: the handwriting comes back and the equation goes. Redo brings the equation back.
5. Long-press the equation. Check *Edit equation* (change something and save, then undo) and *Copy LaTeX*.
6. Try dark mode: the equation inverts like ink.
7. Export as PDF and check that the equation is there.
8. Error cases:
   - Stop the server, then convert: you see "Couldn't reach…"; tap *Type LaTeX instead*.
   - Use a wrong token: "rejected the access token".
   - Set Backend to Off: "isn't set up".
9. Sync, then open the note in an older Saber or on another device: the equation shows as a plain image, and the note isn't read-only.
10. Settings → *Replace handwriting* off: the equation goes below the ink and the ink stays.
11. Automatic conversion (on-device), after turning on Settings → *Convert automatically*, which is off by default:
    - Write `x^2 = 4` and lift the pen. About 2 s later, plus recognition time, it becomes an equation. One undo brings the ink back, and it stays ink.
    - Write a word ("hello"): nothing happens.
    - Write `3x`, pause, then `+1=7` next to it: the whole line converts.
    - Start writing again during the recognition: nothing converts until you pause.
    - Settings → *Convert automatically* off: nothing converts by itself.
12. Suggestions: in the equation dialog, type `\fr` at the end of the LaTeX. A `\frac{}{}` chip appears below the field with the keyboard still up. Tap it, type `1`, and check you get `\frac{1}{}` and the preview updates.
13. Uncertain symbols: write something ambiguous (a sloppy `x`, `1` or `0`), lasso it, and tap Convert math. Underlined symbols appear with chips; tap one and check that the preview updates.

**Sample equations.** For each one, record whether the LaTeX was right as recognized, needed a small fix, or was wrong. These results are the benchmark for comparing engines (`--engine texteller`, `pix2tex` or `ollama`).

| # | Write | Expected LaTeX |
|---|---|---|
| 1 | 2x + 3 = 7 | `2x+3=7` |
| 2 | x² + y² = r² | `x^{2}+y^{2}=r^{2}` |
| 3 | (a+b)/c as a stacked fraction | `\frac{a+b}{c}` |
| 4 | √(x²+1) | `\sqrt{x^{2}+1}` |
| 5 | Quadratic formula | `x=\frac{-b\pm\sqrt{b^{2}-4ac}}{2a}` |
| 6 | ∫₀¹ x² dx = 1/3 | `\int_{0}^{1}x^{2}\,dx=\frac{1}{3}` |
| 7 | Σ 1/n² from n=1 to ∞ = π²/6 | `\sum_{n=1}^{\infty}\frac{1}{n^{2}}=\frac{\pi^{2}}{6}` |
| 8 | lim x→0 of sin x / x = 1 | `\lim_{x\to 0}\frac{\sin x}{x}=1` |
| 9 | e^(iπ) + 1 = 0 | `e^{i\pi}+1=0` |
| 10 | d/dx (x³) = 3x² | `\frac{d}{dx}\left(x^{3}\right)=3x^{2}` |
| 11 | α + β = γ | `\alpha+\beta=\gamma` |
| 12 | F = m a with vector arrows | `\vec{F}=m\vec{a}` |
| 13 | 2×2 matrix in parentheses | `\begin{pmatrix}a&b\\c&d\end{pmatrix}` |
| 14 | Piecewise \|x\| | `\begin{cases}x&x\geq 0\\-x&x<0\end{cases}` |
| 15 | ∇·E = ρ/ε₀ | `\nabla\cdot\vec{E}=\frac{\rho}{\varepsilon_{0}}` |

### Risks

1. **Plain HTTP on Android 16** is still unverified (see "Configure Saber" above).
2. **Older clients strip the LaTeX on save**: the equation degrades to an image. *Edit equation* restores it from the PNG chunk.
3. **Accuracy is unknown** until the sample set has been run through the real engines. The editor preview and typing the LaTeX by hand are the safety net.
4. **flutter_math_fork is unmaintained.** It works on Flutter 3.50.2, but a future Flutter (e.g. the removal of in-framework Material) could break it. `MathTypesetter` limits the damage to one file.
5. **Upstream merges**: the edits to upstream files are small and additive (`editor_image.dart`, `editor_history.dart`, `editor.dart`, `toolbar.dart`, `selection_bar.dart`, `canvas_image.dart`, `canvas_image_dialog.dart`, `settings.dart`, `en.i18n.yaml`, `strings_en.g.dart`, `Info.plist`, `pubspec.yaml`/`.lock`). `strings_en.g.dart` conflicts whenever upstream changes English strings; fix it by regenerating with `dart run slang`. The infinite-canvas and handwriting-to-text branches also edit `editor.dart`, `canvas_image.dart` and `canvas_image_dialog.dart`.
6. **Golden screenshots on Linux CI**: the settings page has a new section near the bottom. If the `4_settings` screenshot shows that area, its golden needs regenerating on Linux (`flutter test --update-goldens`), which can't be done from Windows.
7. **APK size and memory**: ONNX Runtime adds 36 MB per ABI to the APK. The model (about 0.6 GB) stays loaded in a background isolate while you write, and is freed a minute after its last use, when you leave the note, or when it's deleted.
8. **Automatic download**: with *Answers* or *Convert automatically* on, the first stroke in a note starts a 318 MB download from huggingface.co. It doesn't check whether the connection is metered, so it can use mobile data. No handwriting or other user data is sent, but huggingface.co sees the request (IP address, app user agent).
9. **Automatic conversion can be wrong or early**:
   - A 2 s pause in the middle of an equation can convert the first half. The second half then becomes its own group.
   - Handwriting that only looks like math (a date such as `1/2`, a list numbered `1-3`) can convert. One undo fixes both cases.
   - Every pause after new strokes costs one recognition (well under a second of CPU once the model is loaded), which uses battery. Answers checks after 0.8 s instead of 2 s when the last two strokes look like an `=`, so a hesitation right after an `=` costs one more.
10. **F-Droid**: the build now pulls the prebuilt `onnxruntime-android` AAR from Maven Central. F-Droid may not accept prebuilt native libraries; its patch script doesn't remove this one. Unverified.
11. **The model download comes from a third party**: the files are pinned to a revision and checked against SHA-256, so a changed file is rejected, not run. If Hugging Face removes them, new installs can't get the model.
12. **Answers change the note without an undo step**: they are strokes the app adds and removes as lines change. If you erase an answer yourself, it stays gone until its line or a variable it uses changes. Undo, redo and lasso moves are handled, but unusual sequences could leave a stray answer stroke, which you can erase like any ink.
13. **Wrong answers from misread handwriting**: an answer is only as good as the recognition (at least 60% confidence is required, versus 90% for converting). Lasso the line and use Convert math to see what was read.
14. **`mx` and `graph` keys**: if upstream Saber ever adds a page key `mx` or an image key `graph`, they would clash. Upstream merges touch `page.dart` (4 lines), `editor_history.dart` (8 lines) and one line in `autosaveAfterDelay`.


### Not done
- Answers and graphs: checked on the emulator with synthetic strokes, not with an S Pen. The graph view's gestures are only tested in Flutter tests.
- Answers: no solving for unknowns (`2x=4`), no units, no `f(x) = …` functions. Lines that an older Saber re-saved (no `mx`) aren't re-read until you edit them.
- Graphs: opening one takes two taps (select, then tap), because images only react to the select tool. *Done* in the graph view isn't an undo step. A graph re-saved by an older Saber stays a picture.
- Learned digits stay on the device that learned them; they aren't synced.

- Not run on the real tablet: the APK was built and run on an x86_64 emulator only. No arm64 timing, no S Pen test, no Android cleartext check for the server backend.
- No accuracy numbers on real handwriting: the 20 samples are synthetic or typeset.
- Mathpix is not implemented; it is deferred until you approve it.
- LaTeX suggestions complete command names only: no snippets for whole expressions, no learning from what you type, and no keyboard shortcut to accept one (tap only).
- No beam search; alternatives are per position only (see "Uncertain symbols").
- The automatic download doesn't wait for Wi-Fi.
- Automatic conversion never merges new writing into an equation it already converted.
- No backend uses `MathInput.strokes` yet.
- Strings exist only in English; other languages fall back to English until translated.
- Equations have no screen-reader label with their LaTeX.
- On iOS, the image-options grid has a fixed height for two rows, so with an equation's two extra items it scrolls. Not built or run on iOS or macOS.
- Mathpix prices come from their blog, not their pricing page.

### Sources

- flutter_math_fork: [pub.dev](https://pub.dev/packages/flutter_math_fork), [changelog](https://pub.dev/packages/flutter_math_fork/changelog), [repo](https://github.com/simpleclub/flutter_math), [issue #119](https://github.com/simpleclub/flutter_math/issues/119), [issue #110](https://github.com/simpleclub/flutter_math/issues/110), [unsupported list](https://github.com/simpleclub/flutter_math/blob/main/doc/unsupported.md)
- Material decoupling: [Flutter blog](https://flutter.dev/blog/decoupling-material-cupertino), [migration guide](https://docs.flutter.dev/release/breaking-changes/material-ui-and-cupertino-ui)
- TexTeller: [repo](https://github.com/OleehyO/TexTeller), [docs/API](https://oleehyo.github.io/TexTeller/api.html), [model card](https://huggingface.co/OleehyO/TexTeller), [paper](https://arxiv.org/abs/2508.09220v1)
- pix2tex: [repo](https://github.com/lukas-blecher/LaTeX-OCR)
- Texify (archived, moved to surya): [repo](https://github.com/VikParuchuri/texify), [datalab-to/texify card](https://huggingface.co/datalab-to/texify)
- Small on-device models: [Texo paper](https://arxiv.org/abs/2602.17189), [FormulaNet weights](https://huggingface.co/alephpi/FormulaNet), [TeXlet](https://huggingface.co/aloudreader/texlet)
- VLMs on handwritten math: [Qwen3-VL HMER adaptation](https://arxiv.org/pdf/2611.27208), [OmniHandwritingOCR](https://arxiv.org/pdf/2608.18586)
- Mathpix: [strokes API](https://docs.mathpix.com/reference/post-v3-strokes), [pricing](https://mathpix.com/pricing/api), [digital ink](https://mathpix.com/digital-ink)
- Alternatives: [katex](https://pub.dev/packages/katex), [val_latex_flutter](https://pub.dev/packages/val_latex_flutter)
