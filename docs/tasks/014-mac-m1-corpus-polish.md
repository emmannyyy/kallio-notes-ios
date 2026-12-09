# 014 — Mac M1 completion: conformance corpus, corpus bench, damaged pages, insert image, polish

Phase 9, Lead M. All M1 feature cards (001–013) are merged. This card completes M1 (`specs/kallio-corpus/README.md`, `specs/performance-targets.md`, `.kallio` spec §8 damaged-page overlay, `IMG-01` insert image from disk, dark-mode popover secondary-label readability polish, and M1 screenshots at small `1024×700` and large `1728×1080` light/dark).

> **Any "Amendments" added after review override earlier rules in this card.**

## Shared rules (read first)
- Clean-room rule: read only this repo's current working tree, the files named here, the hub specs (`kallio-qa/PHASE9.md`, `kallio-qa/UI_SPEC.md`, `kallio-qa/FEATURE_CATALOGUE.md`, `kallio-qa/specs/performance-targets.md`, `kallio-qa/specs/kallio-corpus/README.md`) and public Apple documentation. Never open Xournal++ or Rnote source, the `kallio-notes-macos`, `-linux`, `-windows` forks, any folder named `kallio-qa/wt/macos*`, `wt/linux*`, `wt/windows*`, `wt/ios*`, or `~/Desktop/All Repos/xournal-ios`. Never read git history before commit `f164ddf`.
- Work only in your clone. Branch from `origin/master`. Every build, test and app run goes through `"/Volumes/Regular Files/Repos/kallio-qa/bin/kallio-heavy" <label> <command...>` in the **foreground**, with `-test-timeouts-enabled YES -default-test-execution-time-allowance 60` on `xcodebuild test` and `perl -e 'alarm 900; exec @ARGV' …` around runs. DerivedData under `kallio-qa/tmp/`.
- Run `xcodegen generate` whenever files are added or removed (never hand-edit `Xournal.xcodeproj`; do NOT add package dependencies back to `KallioMacTests` in `project.yml`). No licence files, no secrets, commit only your paths, no `git stash`, do NOT spawn subagents.
- Don't touch `Packages/` at all, `Mac/Sidebar/`, `Mac/Settings/`.
- If `/Volumes/Regular Files` stops responding, stop immediately and report.

## Reference files to read first (current working tree)
- `App/Canvas/DamagedPageOverlayView.swift` (`DamagedPageOverlayView.message` and styling)
- `App/Canvas/CanvasViewController.swift` lines ~740–770 (`refreshDamageOverlays(mounted:)`)
- `App/Tools/ImageInsertController.swift` (`createImage`, pixel-bomb check, 2400 px cap, 80% page / 65% whiteboard sizing)
- `Packages/XoppKit/Tests/XoppKallioTests/KallioCorpusCheckTests.swift` (how `valid/*.expected.json` and `invalid/*.expected.json` are decoded and checked)
- `Packages/XoppKit/Sources/XoppRender/Page/PageRenderer.swift`, `PageRasterizer.swift`
- `Mac/Canvas/CanvasViewController.swift`, `MacPageLayers.swift`, `Mac/Canvas/SelectionController.swift` (whiteboard/page image sizing helper), `Mac/Toolbar/{BarColors.swift,InkPopover.swift,EraserPopover.swift,TextPopover.swift,SelectPopover.swift}`
- `Mac/Support/{Bench.swift,BenchKallio.swift,LaunchArgs.swift}`, `Mac/Document/{NotebookDocument.swift,KallioSaver.swift,EditorViewController.swift,EditorWindowController.swift}`

## Files
| File | What |
|---|---|
| `Mac/Canvas/MacDamagedPageOverlayView.swift` | `NSView` (`wantsLayer`, `zPosition = 60`, `hitTest` nil) showing `"This page is damaged and can't be shown. The other pages are fine."` in light `muted` ink |
| `Mac/Canvas/CanvasViewController.swift` | mount/update/remove `MacDamagedPageOverlayView` for damaged mounted pages (`refreshDamagedOverlays`), fire `onDamagedPageSeen: (() -> Void)?` |
| `Mac/Document/KallioSaver.swift` & `EditorViewController.swift` | `KallioMessage.damagedPage` + one-time non-blocking sheet alert when damaged page is first encountered (`announcedDamagedPage` reset on `reloadNotebook`) |
| `Mac/Tools/ImageInsertController.swift` | `final class ImageInsertController` (`NSOpenPanel` + `CGImageSource` header check + EXIF-upright 2400 px PNG + `insertElements` + `repaint(page:boxes:fromRevision:)` + `ink.push`) + read-only/damaged guard |
| `Mac/App/KallioActions.swift`, `MainMenu.swift`, `Mac/Toolbar/BarMenus.swift`, `EditorViewController.swift`, `EditorWindowController.swift` | wire `insertImage(_:)` under `Journal → Insert Image…` and File popover menu (`validateMenuItem` respects `notebook != nil && !isReadOnly` and `!damaged`) |
| `Mac/Toolbar/{BarColors.swift,InkPopover.swift,EraserPopover.swift,TextPopover.swift,SelectPopover.swift}` | improve dark-mode popover `muted` label contrast over translucent glass (e.g. `BarColors.popoverMuted` using high-legibility secondary colour so `"12 pt"` / width readouts remain clearly legible in dark mode) |
| `Mac/Support/BenchCorpus.swift`, `Bench.swift`, `LaunchArgs.swift` & `Mac/App/AppDelegate.swift` | `-kallioBenchCorpus <corpusDir> <out.json>` benchmark runner over `specs/kallio-corpus/bench/` notebooks, make `BenchResults` internal (`final class`) in `Bench.swift`, and gate/invoke `BenchCorpus` in `AppDelegate.swift` |
| `MacTests/ImageInsertTests.swift` | unit tests for normalization, pixel-bomb refusal, sizing, undo/redo, read-only & damaged guards |
| `MacTests/KallioCorpusTests.swift` | conformance corpus test over `valid/*.kallio` (open, metadata, re-save, 1 px/pt render comparison vs iPad PNGs) and `invalid/*.kallio` (`expected.json` reactions) |

## Behaviour (numbered rules)
1. **Damaged-page overlay & one-time notice (spec §8):**
   - `MacDamagedPageOverlayView`: non-hit-testing (`hitTest` returns `nil`), flipped `NSView`, `wantsLayer = true`, `layer?.zPosition = 60`, transparent background, centred wrapping `NSTextField(wrappingLabelWithString:)` with text `"This page is damaged and can't be shown. The other pages are fine."`, 15 pt system font, fixed light-mode `KallioPalette.muted.light` (`#4F566A`) text colour (because paper stays white in dark mode).
   - `CanvasViewController`: keep `[Int: MacDamagedPageOverlayView]` subviews in `documentView`. On each frame/mount pass where `mountedPages` updates, remove overlays for unmounted pages, call `page.load()` on mounted pages (unless already loaded), add & position `MacDamagedPageOverlayView` at `pageFrame(index)` whenever `page.damage != nil`, and call `onDamagedPageSeen?()` the first time any mounted page in the open document has `damage != nil`. Remove all overlays in `unload()` and update frames in `reloadLayout()`.
   - `EditorViewController`: track `announcedDamagedPage = false` (reset in `reloadNotebook()`). On `onDamagedPageSeen` (and if `view.window != nil` and not under headless tests/shots), show a one-time `NSAlert` sheet with `messageText = "A page in this notebook is damaged."` and `informativeText = "The rest of the notebook can still be viewed and edited."`.
2. **Insert Image (`IMG-01`):**
   - `ImageInsertController`:
     - `static func normalizedImage(at url: URL) -> (data: Data, width: Int, height: Int)?` and `static func normalizedImage(data: Data) -> (data: Data, width: Int, height: Int)?`: read image properties via `CGImageSourceCopyPropertiesAtIndex` first (refuse if `!isDecodableImageSize`), decode upright (`kCGImageSourceCreateThumbnailWithTransform: true`) capped at `2400` px via `cappedImagePixels`, re-encode PNG.
     - `func presentOpenPanel(from editor: EditorViewController)`: opens `NSOpenPanel` with `.allowedContentTypes = [.png, .jpeg, .tiff, .heic, .gif, .bmp]`, allows multiple = false; calls `insert(data:pixels:onPage:)` on picked URL.
     - `func insert(data: Data, width: Int, height: Int, into canvas: CanvasViewController, pageIndex: Int? = nil)`: refuses if `canvas.isReadOnly`, or target page doesn't exist / `page.damage != nil`. Sizes the image centred in `visibleRect` intersection with page up to 80% of page width/height (or `min(page * 0.8, visible * 0.65)` on whiteboard), inserts via `insertElements`, calls `canvas.repaint(page:boxes:fromRevision:)` FIRST then `canvas.ink?.push([edit])`, switches `state.tool = .select` if present, and selects the inserted image.
   - Menu & validation: add `@objc optional func insertImage(_ sender: Any?)` to `KallioActions`; add `Insert Image…` in `MainMenu` (`Journal` menu) and `BarMenus.fileMenu`; add `#selector(KallioActions.insertImage(_:))` to `EditorWindowController.editorActions`; disable in `EditorViewController.validateMenuItem` when `notebook == nil || notebook?.isReadOnly == true` or current page `damage != nil`.
3. **Dark-mode popover contrast polish:**
   - In `BarColors.swift`, add `var popoverMuted: Color { isDark ? Color(white: 0.90) : muted }` (or `Color(rgba: KallioColor_ink_or_high_contrast)` / `.secondary` — check visually in dark popover screenshot over white paper that labels like `"12 pt"` and `"0.85"` in `TextPopover` and `InkPopover` are crisp and readable). Apply it to secondary readout text in `TextPopover`, `InkPopover`, `EraserPopover` (`Color.primary` / `colors.popoverMuted`).
4. **Conformance corpus test (`MacTests/KallioCorpusTests.swift`):**
   - Locate corpus directory from `ProcessInfo.processInfo.environment["KALLIO_CORPUS_DIR"]`, else fallback to `specs/kallio-corpus` resolved relative to `#filePath` (`URL(fileURLWithPath: #filePath)` ascending 2 levels → repo root → `../../specs/kallio-corpus`). Throw `XCTSkip` only if that path does not exist on disk.
   - **Temp copy rule:** Copy each tested `.kallio` file into a unique subfolder of `FileManager.default.temporaryDirectory` (`UUID`) before opening (never open `.kallio` files directly from the source directory).
   - **Valid notebooks (20 files in `valid/`):**
     1. Open via `KallioNotebook.open(copyURL)`. Verify `title`, `pageCount`, per-page `id`, `width`, `height`, `background`, `bookmark` label, and after loading every page verify `damage == nil`, `layers.count`, and total `elements` count match `<name>.expected.json`.
     2. Re-save unchanged to `copyURL` using `planSave(KallioSaveInput(...))` + `didSave(...)`; reopen and verify page count, bookmarks, and element counts are preserved cleanly (`forward-compat` retains unknown manifest/page keys and unknown entries).
     3. **Render comparison:** For every `page-<n>.png` listed in `expected.renders` (inside `valid/<name>/`), decode the reference PNG (`CGImage`), render that 0-based page at 1 px/pt (`scale = 1`, `width = Int(page.width.rounded())`, `height = Int(page.height.rounded())`, using `BitmapContext`, `PageRenderer.render`, `ImageCache`, `PdfAssetBag` with extracted PDF if present) and compare RGBA pixels:
        - Check `maxChannelDiff > 48` pixel fraction ≤ `0.015` (≤ `0.06` for `text`, `unicode`, `latex`) and mean absolute channel difference ≤ `2.0` (≤ `4.0` for `text`, `unicode`, `latex`). Print a per-notebook summary line `[CORPUS] <name>: pages=<n> maxOver48=<pct>% mae=<val>` so numbers can go into `phase9-mac.md`.
   - **Invalid notebooks (12 files in `invalid/`):**
     - Verify `KallioNotebook.open(copyURL)` produces the expected `reaction` (`not-kallio` → `.notKallio`, `too-new` → `.tooNew`, `damaged` → `.damaged`, `read-only` → `notebook.readOnly == true`, `recovered` → `notebook.recovered == true`, `page-damaged` → 1-based damaged page indexes after `page.load()` equal `expected.pages`).
5. **Official corpus benchmark (`Mac/Support/BenchCorpus.swift`, `-kallioBenchCorpus <corpusDir> <out.json>`):**
   - Add `-kallioBenchCorpus <dir> <out.json>` launch arg handling in `LaunchArgs.swift` + `AppDelegate.swift`.
   - Copies `<dir>/bench/{bench-500,bench-pdf-300,bench-dense,bench-images}.kallio` (plus extracts 5 pages for the T1b control or reuses `KallioBench`) into `temporaryDirectory` (never mutating the source corpus), runs in an on-screen `1440×900` window (`window.tabbingMode = .disallowed`, watchdog `600s`), and records JSON with `BenchResults` to `<out.json>`:
     - `T1`, `T1a`, `T1b` on `bench-500.kallio` vs a 5-page `.kallio` (both full `NotebookDocument` open + `CanvasViewController.load`)
     - `T2` first tiles sharp on page 1 of `bench-500.kallio` and `bench-pdf-300.kallio`
     - `T3` scroll through `bench-500.kallio` (100 pages down & back at 8,000 pt/s: frame delta p95, hitches, >100 ms frames, blank frames) and `bench-pdf-300.kallio` (50 pages down & back)
     - `T4a` 240 Hz pen (2,400 samples = 10 s) on `bench-dense.kallio`: `dropped`, `event_p99_ms`, `event_max_ms`
     - `T5` erase on `bench-dense.kallio` (600 moves whole-stroke & split-stroke, 100 corner moves): `stroke_p95_ms`, `standard_p95_ms`, `corner_p95_ms`, `max_ms`
     - `T6`, `T6a`, `T6b` 20 saves after 1 stroke on `bench-500.kallio`
     - `T7` PDF export of 100 pages of `bench-pdf-300.kallio`
     - `T8` peak resident memory across `bench-500` scroll + `bench-images` open
     - `T11` save during background compaction of `bench-500.kallio`
   - Clean up temporary directory before quitting.

## Tests and Verification
All commands through `"$H"` in `/Volumes/Regular Files/Repos/kallio-qa/wt/mac-<slot>` (use `DD` for your clone):
1. Copy corpus once to internal `/tmp/kallio-corpus-local` if `/Volumes/Regular Files` triggers TCC for XCTest:
   `rm -rf /tmp/kallio-corpus-local && cp -R "/Volumes/Regular Files/Repos/kallio-qa/specs/kallio-corpus" /tmp/kallio-corpus-local`
   (Remove `/tmp/kallio-corpus-local` when done so internal disk space stays clean!)
2. `KALLIO_DD="$DD" "$H" mac-build scripts/build-mac.sh`
3. `"$H" mac-test perl -e 'alarm 900; exec @ARGV' env KALLIO_CORPUS_DIR=/tmp/kallio-corpus-local xcodebuild -project Xournal.xcodeproj -scheme KallioMac -destination 'platform=macOS' -derivedDataPath "$DD" -jobs 4 test -test-timeouts-enabled YES -default-test-execution-time-allowance 60 -only-testing:KallioMacTests/KallioCorpusTests -only-testing:KallioMacTests/ImageInsertTests`
4. Full `KallioMacTests` (`-only-testing:KallioMacTests` excluding `KallioCorpusTests` if slow, or including it once verified fast).
5. Build Release (`KALLIO_DD="$DD" "$H" mac-build-rel scripts/build-mac.sh Release`) and run corpus benchmark:
   `"$H" mac-bench perl -e 'alarm 900; exec @ARGV' "$DD/Build/Products/Release/Kallio Notes.app/Contents/MacOS/Kallio Notes" -kallioBenchCorpus /tmp/kallio-corpus-local "/Volumes/Regular Files/Repos/kallio-qa/tmp/mac-bench-m1-corpus.json"`
6. Capture M1 screenshots (inspect ALL of them visually and fix any clipping/overlap/contrast defect):
   - `014-text-dark-fixed.png` (or overwrite `013-text-dark.png` check — put as `reports/phase9-shots/mac/014-popover-dark.png` with `-kallioOpenPopover text`)
   - `reports/phase9-shots/mac/m1-small-light.png` & `m1-small-dark.png` (`-kallioShot App/Resources/three-pages.pdf ... -kallioSize 1024x700`)
   - `reports/phase9-shots/mac/m1-large-light.png` & `m1-large-dark.png` (`-kallioShot App/Resources/three-pages.pdf ... -kallioSize 1728x1080 -kallioShowPages`)
   - `reports/phase9-shots/mac/014-damaged-light.png` & `014-damaged-dark.png` (`-kallioShot /tmp/kallio-corpus-local/invalid/bad-page-crc.kallio ... -kallioSize 1024x700`)
7. iPad build check:
   `"$H" ipad-build perl -e 'alarm 900; exec @ARGV' xcodebuild -project Xournal.xcodeproj -scheme Xournal -destination 'generic/platform=iOS Simulator' -derivedDataPath "$DD" -jobs 4 -quiet build CODE_SIGN_ALLOWED=NO`

## Done means
All corpus checks (20 valid + 12 invalid) pass (or any real renderer discrepancy is documented cleanly with exact pixel stats), corpus benchmark JSON written to `kallio-qa/tmp/mac-bench-m1-corpus.json`, screenshots inspected and unclipped, `ipad-build` rc=0, one PR `Mac: M1 corpus, damaged overlay, insert image and polish (card 014)` ending with `🤖 Generated with [Claude Code](https://claude.com/claude-code)`. Don't merge.

## Amendments (card check, binding)

### L1. Damaged-page overlay styling, layer animation, and `NSAlert` gating
- `KallioPalette.muted.light` in `Packages/XoppKit/Sources/KallioEditor/KallioPalette.swift:47` is `XoppCore.Rgba`, not `NSColor`. In `MacDamagedPageOverlayView`, import `KallioEditor` and construct `NSColor(srgbRed: CGFloat(c.r) / 255, green: CGFloat(c.g) / 255, blue: CGFloat(c.b) / 255, alpha: 1)` (never `Palette.muted`, which turns light `#C5CADA` in dark mode).
- Set `wantsLayer = true`, `layer?.zPosition = 60` (below `SelectionController.sprite = 100` and `TextToolController` `overlay = 200`), and `layer?.actions = NoAnimation.actions` so `reloadLayout()` frame updates don't animate. Return `nil` from `hitTest(_:)`, `isFlipped = true`, and make the `NSTextField(wrappingLabelWithString:)` non-editable/non-selectable with transparent background.
- Call `refreshDamagedOverlays(mounted: range)` inside `CanvasViewController.refresh()` right after mounting/unmounting (`Mac/Canvas/CanvasViewController.swift:867-875`), remove overlays in `unmount(_:_:)` and `unmountAll()`, and re-frame in `reloadLayout()`.
- Add `KallioMessage.damagedPageTitle = "A page in this notebook is damaged."` and `KallioMessage.damagedPageBody = "The rest of the notebook can still be viewed and edited."` to `Mac/Document/KallioSaver.swift:174`.
- Add a single `LaunchArgs.isAutomatedRun` helper (`smokePath != nil || shotDocument != nil || shotSettings != nil || benchPath != nil || benchCorpus != nil || inkDemoPath != nil || ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil`) and gate the damaged-page `NSAlert` sheet on `view.window != nil && !LaunchArgs.isAutomatedRun` so sheets never block tests, shots, or `BenchCorpus`.

### L2. `014-damaged-*.png` screenshot requires `-kallioPage`
- In `specs/kallio-corpus/invalid/bad-page-crc.expected.json:2-4`, the damaged page is **page 5** (1-based, index 4); pages 1–4 are intact. Running `-kallioShot .../bad-page-crc.kallio` lands on page 1 and will not show the overlay.
- Add `-kallioPage <1-based>` to `Mac/Support/LaunchArgs.swift` (calling `editor.goToPage(page - 1)` in `runShotIfRequested()` before the capture delay) and pass `-kallioPage 5` for `014-damaged-{light,dark}.png`.

### L3. `ImageInsertController` compile-time breaks & reuse of `SelectionController` / `MacClipboard`
- `CanvasViewController` does not store `state: EditorState`, and `SelectionController.setSelection(_:)`, `pasteImage(_:)`, `insertPasted(_:pageIndex:)`, `visibleCentre(_:page:)`, and `writablePage(_:)` are all `private`.
- **Pin exact API:** Expose an internal helper on `SelectionController`:
  ```swift
  @discardableResult
  func insertImage(data: Data, width: Int, height: Int, pageIndex: Int? = nil) -> Bool
  ```
  reusing `SelectionController`'s existing `writablePage`, `visibleCentre`, whiteboard/page sizing (`min(page * 0.8, visible * 0.65)` vs `page * 0.8`), and `insertPasted` (which already calls `canvas.repaint` → `canvas.ink?.push([edit])` → `state.tool = .select` → `setSelection` in the exact required order, since `state.onToolChange` synchronously clears selection if `tool != .select`). Have `ImageInsertController.insert(data: Data, width: Int, height: Int, into canvas: CanvasViewController, pageIndex: Int? = nil) -> Bool` delegate to `canvas.selection?.insertImage(...)`.
- For `normalizedImage(at url: URL)` / `normalizedImage(data: Data)`: mirror `Mac/Canvas/MacClipboard.swift:91-110`, using `CGImageSourceCreateWithURL` for URLs (so pixel bombs are rejected from the header without reading the whole file into `Data`), reading `kCGImagePropertyPixelWidth`/`Height` via `(… as? NSNumber)?.intValue`, checking `isDecodableImageSize`, capping with `cappedImagePixels(..., maxEdge: 2400)`, decoding with `kCGImageSourceCreateThumbnailFromImageAlways: true` + `kCGImageSourceCreateThumbnailWithTransform: true` + `kCGImageSourceThumbnailMaxPixelSize: max(capped.width, capped.height)`, and returning the upright `CGImage`'s `image.width` / `image.height` + PNG bytes.
- In `presentOpenPanel(from editor: EditorViewController)`: use `panel.beginSheetModal(for: window)` when `editor.view.window != nil` (matching `Mac/Document/NotebookDocument+Export.swift:28`), else `panel.begin`.

### L4. `insertImage(_:)` menu validation must allow whiteboards
- Do **not** gate `insertImage(_:)` on `EditorViewController.canEditPages` (`Mac/Document/EditorViewController.swift:288-291`), because `canEditPages` returns `false` on whiteboards, whereas rule 2 explicitly supports inserting images on whiteboards.
- In `EditorViewController.validateMenuItem`: enable `#selector(insertImage(_:))` when `let notebook, !notebook.isReadOnly, notebook.model.pages.indices.contains(currentPageIndex)` and after `page.load()`, `page.damage == nil`.

### L5. Dark-mode popover contrast scope & vibrancy over white paper
- Only `Mac/Toolbar/InkPopover.swift:103` and `Mac/Toolbar/TextPopover.swift:78` use `colors.muted`. `EraserPopover.swift` and `SelectPopover.swift` have no `colors.muted` labels (leave them untouched unless contrast issues appear in screenshots).
- Because macOS `.popover` uses translucent vibrancy over white paper (`#FFFFFF`), `Color(white: 0.90)` can still wash out slightly in dark mode; pin `BarColors.popoverMuted` to `isDark ? Color(rgba: KallioPalette.ink.dark) : muted` (or `Color(white: 0.94)` in dark) and inspect `014-popover-dark.png` over white paper.

### L6. `KallioCorpusTests.swift` compile-time traps (imports & missing internal helpers)
- `KallioMacTests` links against the `KallioMac` host (`project.yml:282-291`) and **cannot** `@testable import XoppKallio` or access `internal` test helpers from `XoppKallioTests`.
- `backgroundJSON(_:)` and `CorpusError` used in `KallioCorpusCheckTests.swift` live in `XoppKallioTests/KallioCorpusGenerator.swift`. Define local `CorpusExpected`, `backgroundJSON`, and `jsonObject` directly inside `MacTests/KallioCorpusTests.swift`. Import only `XCTest`, `KallioKit`, `XoppCore`, `XoppKallio`, `XoppRender`, `KallioEditor`, `ImageIO`, `@testable import KallioMac`.
- Corpus fallback path from `#filePath` (`.../wt/mac/MacTests/KallioCorpusTests.swift`) requires **4** `deletingLastPathComponent()` calls (not 2) before appending `specs/kallio-corpus`. Check `KALLIO_CORPUS_DIR` first, then `KALLIO_CORPUS_OUT`, then `#filePath`.

### L7. `KallioCorpusTests.swift` runtime render comparison rules
1. **PDF backgrounds:** `PageRenderer.render` ignores `PdfAssetBag` for `.pdf` pages and requires `pdf: PdfPaint?`. Follow `KallioCorpusGenerator.swift:1582-1602`: if `notebook.pdfAsset != nil`, extract once with `try notebook.extractPdf(to: pdfURL)`, open `PdfDocumentHandle(url: pdfURL)`, and for each `.pdf(let pdfPage, _, _)` page call `PdfBackdropRenderer.renderPage(handle, pageIndex: pdfPage, zoom: 1)` and pass `pdf: PdfPaint(image: backdrop.image, placement: .page)`.
2. **`page-<n>.png` is 1-based, not 0-based:** `expected.renders` lists `"page-1.png"`…`"page-N.png"`. Parse `n` and index `notebook.document.pages[n - 1]`.
3. **Reference PNG decoding format:** Do not read raw `refCGImage.dataProvider?.data` bytes (PNGs may be RGB/non-premultiplied/padded stride). Draw `refCGImage` into a normalized 8bpc sRGB `premultipliedLast` RGBA `CGContext` (same format as `BitmapContext.swift:15-24`, `bytesPerRow = width * 4`) and compare byte-for-byte with `rendered` drawn into the same format (asserting identical width/height).

### L8. `KallioCorpusTests.swift` metadata, re-save, and invalid-file checks
- Compare bookmarks as optional `XCTAssertEqual(info.bookmark?.label, page.bookmark)` — do **not** coalesce `nil` to `""`, because `bookmarks.expected.json` distinguishes `null` (unbookmarked) from `""` (bookmarked with empty label).
- On unchanged re-save, `notebook.planSave(input)` legitimately returns `nil` when nothing changed; guard `if let plan = try reopened.planSave(input) { ... }` as in `KallioCorpusCheckTests.swift:138`, and verify semantic equality (manifest minus `modified`/`generator`/`cover`/`thumb`, page contents, and all unknown/asset entries byte-for-byte).
- For `invalid/*.kallio`, assert copy bytes are unchanged (`before == after`), map **both** `KallioOpenError.damaged` and `.invalid` to `"damaged"`, and evaluate in the exact precedence of `KallioCorpusCheckTests.swift:171-186`: `readOnly` → `page-damaged` (after `page.load()`) → `recovered` → `ok`, plus verify `interrupted-save` matches `valid/appended`.

### L9. `BenchCorpus.swift` compile-time & AppKit launch-arg traps
- `BenchResults` in `Mac/Support/Bench.swift:20` is `private final class`. Change it to `final class` (internal) in `Mac/Support/Bench.swift`, or `BenchCorpus.swift` will not compile.
- In `Mac/App/AppDelegate.swift:22-56`:
  1. Call `BenchCorpus.runIfRequested()` in `applicationDidFinishLaunching`.
  2. Add `&& LaunchArgs.benchCorpus == nil` to `applicationShouldOpenUntitledFile(_:)`.
  3. Add `LaunchArgs.benchCorpus == nil, LaunchArgs.benchPath == nil` to `application(_:openFile:)` — otherwise AppKit tries to open `<corpusDir>` and `<out.json>` CLI arguments as documents and blocks the run with a modal error alert.
- Point `NotebookDocument.pdfCacheRoot` at the run's temporary folder (restoring on exit) so `bench-pdf-300` doesn't pollute `~/Library/Caches/com.studyszn.xournal/pdf`.

### L10. `BenchCorpus.swift` measurement rules (T2 PDF, T7 100-page slice, T4a/T5)
- **T2 on `bench-pdf-300.kallio`:** Embedded PDF extraction is async, so `canvas.tilesReady(page: 0)` initially becomes `true` on blank white pre-PDF tiles. T2 for `bench-pdf-300` MUST wait for `canvas.rasterizer.pdfDocument != nil && canvas.tilesReady(page: 0)`.
- **T7 (100 pages of `bench-pdf-300.kallio`):** Do **not** call `NotebookExport.benchmarkExport(slice)` (which writes all 300 pages in XML). Instead, slice `document.pages.prefix(100)` into `XoppDocument(...)`, extract the PDF via `try doc.requiredPDFURL()`, open `PdfDocumentHandle(url:)`, and call `PdfExporter.makePDF(document: slice, pdf: handle, cache: ImageCache(), assets: PdfAssetBag())` directly.
- **T1b control:** Build the 5-page control `.kallio` via `KallioNotebook.create(at: smallURL, from: milestoneLinedDocument(pageCount: 5), notebookId: nil, input: KallioSaveInput(title: "Benchmark 5", generator: KallioSaver.generator))`.
- **T4a / T5 on `bench-dense.kallio`:** Wait for page 0 tiles to settle before starting T4a (`dropped` = samples where delivery wait or work exceeds `4.17 ms` = 1/240 s). For T5, call `page.load()`, compute a verified ink-free corner point via `strokePointBounds` (like `KallioBenchTests.swift:325-350`), undo between `.stroke` and `.standard` passes, and assert `changed > 0`.

### L11. Parallel coordination with Card 015
- Place damaged-page overlay helpers in a dedicated `// MARK: Damaged pages` section/extension in `CanvasViewController.swift` and `EditorViewController.swift` so Card 015 rebases cleanly.
