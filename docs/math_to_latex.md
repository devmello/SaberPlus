# Handwritten math → LaTeX: investigation and design proposal

Status: **approved 2026-12-12** with every recommendation below (self-hosted
server with TexTeller, `sbnVersion` stays 19, `HistoricReplace`, replace
handwriting by default, Mathpix later). Implementation in progress.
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
5. Canvas: fill white, then `translate(pad, pad)`, `scale(s)`, `translate(-bounds.left, -bounds.top)`, and draw every stroke **in black** regardless of its colour, because contrast matters more than colour for OCR. Pencil strokes become plain fills (no shader).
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

- `ServerMathRecognizer` uses `package:http` (already a dependency): `POST {url}/v1/recognize` with `Content-Type: image/png` and an optional `Authorization: Bearer`, plus a configurable timeout (default 30 s). It's tested with `http/testing.dart`'s `MockClient`.
- `MockMathRecognizer` lives in `test/utils/` for widget tests (scripted results, errors and delays).
- `normalizeLatex()` strips `$…$`, `\[…\]`, `\(…\)`, code fences and `equation` wrappers. `validateLatex()` parses with flutter_math's `TexParser` and returns `null` or the parse error.

### Typesetting in Flutter

**flutter_math_fork 0.7.4**: a pure-Dart KaTeX port, Apache-2.0 (compatible with GPL-3), no WebView. It has a parser API (`TexParser(...).parse()` throws `ParseException`) that I'd use for validation, and `Math.tex(..., onErrorFallback:)` for display. It depends on `flutter_svg >=2.0.0+1 <3.0.0`, which matches Saber's `^2.0.0`.

It is **not** well maintained:

- Last release May 2025 ("support Flutter 3.32"), and no code commits since.
- Issue #119 (`RenderConstrainedLayoutBuilder ... can't be mixed in`, July 2025) is an open compile error on newer Flutter, and PR #127 ("Support Flutter 3.38") is unmerged.
- It imports the in-framework `package:flutter/material.dart`, which Flutter plans to deprecate (Saber has already moved to `material_ui`).

**It probably doesn't compile on Saber's Flutter 3.50 as published. I couldn't check: there's no Flutter SDK on this machine.**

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
| Backend: Off / Self-hosted server (Mathpix only after you approve it) | **Off** | `PlainStow` |
| Server URL, e.g. `http://192.168.1.20:8765` | empty | `PlainStow` |
| Access token | empty | `SecureStow` |
| [Test connection] → `GET /v1/health` | – | – |
| After converting: Replace handwriting / Keep handwriting | Replace | `PlainStow` |

Nothing is sent anywhere until you choose a backend and enter a URL.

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

### Risks

1. **flutter_math_fork on Flutter 3.50**: unverified and likely broken as published; fallback is a fork or vendored copy (see above). The planned deprecation of in-framework Material could break it again later; `MathTypesetter` limits the damage to one file.
2. **Older clients strip the LaTeX on save**: the equation degrades to an image and is recoverable from the PNG chunk.
3. **Accuracy is unknown** until the bake-off. VLMs may "fix" maths instead of transcribing it. The editor preview and manual entry are the safety net.
4. **Plain HTTP on Android 16** is unverified (see network notes). iOS needs the local-network permission key.
5. **The Mac must be awake and reachable.** Errors say so clearly, and typing LaTeX by hand always works.
6. **Upstream merges**: about 10 small additive edits. The generated `strings*.g.dart` files will conflict whenever upstream updates translations; fix by regenerating with `dart run slang`.

### Not done yet

- No app code.
- No Flutter build or tests: there's no Flutter SDK or `adb` on this PC, and the pinned `submodules/flutter` isn't checked out.
- No recognition accuracy or latency measurements.
- No check of flutter_math_fork compiling, Android cleartext behaviour, or the Qwen licence for a specific model tag.
- Mathpix prices come from their blog, not their pricing page.

### Decisions needed

1. Approve option 1 (server, TexTeller default) and the typesetting plan?
2. Keep `sbnVersion` 19 (old versions show an image; recommended) or bump to 20 (old versions open read-only)?
3. Add `HistoricReplace` (one undo step) or accept two undo steps with no history change?
4. Default after converting: replace handwriting (proposed) or keep it?
5. Mathpix: add as an opt-in backend now, or later?
6. Toolchain: may I check out the pinned Flutter (`git submodule update --init submodules/flutter`, Flutter 3.50.2, a large download) and install Android platform-tools here to build and test? Or will you build on the Mac?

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
