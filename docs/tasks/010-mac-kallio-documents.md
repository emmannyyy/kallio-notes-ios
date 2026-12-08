# 010 — Mac: `.kallio` is the native format (open lazily, append-save, import `.xopp`/PDF)

Phase 9, Lead M. **Hard card (file I/O + concurrency + NSDocument): Sonnet 5.5.** Needs cards 002, 003, 006, 008 and
Lead F's PR #138 (`XoppKallio`: `KallioNotebook`) merged. Spec: `kallio-qa/specs/kallio-format.md` (§1 identity,
§5 saving, §7 versions, §8 errors). Lead F's iPad cards `docs/tasks/105-kallio-library.md` (rules 3–9, "Notes from
card 104") and `106-kallio-filetype.md` (rule 1) describe the same flow on the iPad: follow them where they apply.
Speed targets: `kallio-qa/specs/performance-targets.md` T1, T1a, T1b, T6, T6a, T6b, T10, T11.

> **The "Amendments" section at the end of this card overrides any rule above that it contradicts.**

## Shared rules (read first)
- Clean-room rule: read only this repo's current working tree, the files named here, the hub specs and public Apple
  documentation. Never open Xournal++ or Rnote source, the `kallio-notes-macos`, `-linux`, `-windows` forks, any
  folder named `kallio-qa/wt/macos*`, `wt/linux*`, `wt/windows*`, `wt/ios*`, or `~/Desktop/All Repos/xournal-ios`.
  Never read git history before commit `f164ddf`.
- Work only in your clone. Branch from `origin/master`. Every build, test and app run goes through
  `"/Volumes/Regular Files/Repos/kallio-qa/bin/kallio-heavy" <label> <command...>` in the foreground, with
  `-test-timeouts-enabled YES -default-test-execution-time-allowance 60` on `xcodebuild test` and
  `perl -e 'alarm 900; exec @ARGV' …` around long runs. DerivedData under `kallio-qa/tmp/`.
- `project.yml` + `xcodegen generate`. No licence files, no secrets, commit only your paths, no `git stash`.
- **Don't change `Packages/XoppKit/Sources/KallioKit*`, `XoppKallio*`, `XoppCore/Format/`, `XoppCore/Model/`**
  (Lead F). If the bridge lacks something, write the smallest Mac-side workaround and list the gap in the PR.

## Files
| File | What |
|---|---|
| `project.yml` | `KallioMac` and `KallioMacTests` depend on `XoppKallio` and `KallioKit`; Info.plist types (rule 1) |
| `Mac/Info.plist` | regenerated |
| `Mac/Document/NotebookDocument.swift` | native type `.kallio`; `KallioNotebook` session; read/save (rules 2–7) |
| `Mac/Document/KallioSaver.swift` | one serial writer queue; plan → write → didSave; compaction (rules 5–6) |
| `Mac/App/NotebookDocumentController.swift` | `.xopp` and PDF open as untitled `.kallio` documents (rule 3) |
| `Mac/Document/NotebookDocument+Export.swift` | `backgroundPDFURL` uses the extracted PDF asset (rule 8) |
| `Mac/Canvas/PdfBackdropSource.swift` | same |
| `Mac/Canvas/CanvasViewController.swift` | load lazy pages on the main thread before rendering them; prefetch (rule 9) |
| `Mac/Sidebar/NotesLibrary.swift` | new notebooks are `Untitled.kallio` (rule 10) |
| `Mac/Support/Bench.swift` | `kallio` section (rule 11) |
| `MacTests/KallioDocumentTests.swift` (+ update `NotesLibraryTests`, `NotebookDocumentTests`) | tests; resource `example.kallio` copied from `kallio-qa/specs/kallio-tools/example/example.kallio` into `MacTests/Fixtures/` |

## Behaviour (numbered rules)
1. **Types.** Add the `com.studyszn.kallio` declaration exactly as in card 106 rule 1 (conforms to `public.data`,
   `public.composite-content`; extension `kallio`; MIME `application/vnd.kallio.notebook+zip`) to
   `UTExportedTypeDeclarations`, keeping `com.studyszn.xopp`. `CFBundleDocumentTypes`, in this order: `Kallio
   notebook` (Editor, Owner, `com.studyszn.kallio`, `NSDocumentClass: KallioMac.NotebookDocument`), `Xournal++
   notebook` (now **Viewer**, **Alternate**: `.xopp` is import-only), `PDF` (Viewer, Alternate). `NotebookDocument`:
   `static let kallioType = "com.studyszn.kallio"`; `readableTypes = [kallio, xopp, pdf]`, `writableTypes =
   [kallio]`, `isNativeType` true only for kallio, every init's `fileType = kallioType`.
   `NotebookDocumentController.typeForContents(of:)` maps `kallio` → `kallioType` first.
2. **Open** (`read(from url:ofType:)` for kallio, NOT `read(from data:)`): `KallioNotebook.open(url)` (reads only the
   central directory + manifest; pages are lazy). `model = notebook.document`. Errors (spec §8, iPad 105 rule 3):
   `.tooNew` → `CocoaError` whose `localizedDescription` is `This notebook was made by a newer version of Kallio
   Notes. Update the app to open it.`; `.damaged`, `.notKallio`, `.invalid` → `This notebook is damaged and can't be
   opened.` (use `NSError(domain: NSCocoaErrorDomain, code: NSFileReadCorruptFileError, userInfo:
   [NSLocalizedDescriptionKey: …])`). `readOnly` → the document opens; `NotebookDocument.isReadOnly == true`;
   saving does nothing; show once (after the window appears) an informational sheet `This notebook needs a newer
   Kallio Notes to edit. It opened read-only.`; the ink controller must not draw when `isReadOnly` (add a check at
   pen down if card 004's `InkController` exists, else a TODO). `recovered` → show once `Kallio Notes recovered this
   notebook from an interrupted save.` Then off the main thread `notebook.warmPdfKey(pdfURL)` when it has a PDF
   (rule 8).
3. **Import (`.xopp`, PDF).** Opening a `.xopp` or a PDF never writes to it. `makeDocument(withContentsOf:ofType:)`
   for `xopp`: read it (`XoppCore.read(data:)`), make an untitled `NotebookDocument` whose model is that document,
   `displayName` = file name without extension, `pdfSourceURL` = the PDF beside it if `PdfLookup` finds one, marked
   edited. PDF: as today (card 002). The first ⌘S asks where to save and writes a `.kallio` (rule 4).
4. **First save / Save As / Save To / autosave elsewhere** (any operation where the destination is not the
   notebook's current file): `KallioNotebook.create(at: <dest>.writing, from: model, notebookId: <current id or
   nil>, input:)` then rename `<dest>.writing` → `<dest>` (replace an existing file at `<dest>`); the returned
   notebook's `document` is `model` itself, so the canvas and undo history stay valid. `input`: `title` =
   `displayName`, `bookmarks` = the notebook's current bookmarks (empty for a new one), `pdf` = the background PDF
   URL (so the PDF is embedded; no PDF is copied beside the file any more: remove that card-002 code), `cover: nil`,
   `generator: "Kallio Notes Mac <CFBundleShortVersionString> (<CFBundleVersion>)"`, `now: Date()`.
   For `.saveToOperation` (a copy) keep the current notebook as it is.
5. **Ordinary save and autosave in place** (destination == current file): an append save, never a full rewrite.
   On the main thread `planSave(input)` (nil → nothing to write, treat as saved; skip entirely when `isReadOnly`);
   on `KallioSaver`'s serial queue `plan.write()` inside `NSFileCoordinator().coordinate(writingItemAt: url,
   options: [])`; back on the main thread `notebook.didSave(result, plan:)`, set `fileModificationDate` from the
   file's new date (so AppKit doesn't think another app changed it), and complete. Integrate with NSDocument by
   overriding `save(to:ofType:for:completionHandler:)`: decide rule 4 vs rule 5 on the main thread; for rule 5 do
   the work inside `performAsynchronousFileAccess` and call the completion handler yourself, then
   `updateChangeCount(.changeCleared)` for user saves / `.changeAutosaved` for autosaves; for rule 4 prepare on main
   and call `super` so AppKit updates `fileURL`, Open Recent and the title, doing the actual write in
   `writeSafely(to:ofType:for:)` (rule 4's create + rename). Saves never overlap: one in flight, the next waits.
   Main-thread time per save ≤ 4 ms on a 500-page notebook (T6a): measure it.
6. **Compaction** (spec §5.4, iPad 105 rule 9): after a save, when the document has had no edit for 30 s, or when it
   closes: `planCompact(force: false)` on main → `run()` on the saver queue → `didCompact(_:)` on main. A save that
   arrives during compaction waits for it (T11: never more than 100 ms: if `run()` takes longer on the bench file,
   say so in the PR).
7. **Moves.** `NSDocument` follows a rename/move of its file (`presentedItemDidMove`); after that, re-point the
   session: if `KallioNotebook` keeps the URL it opened, close and `KallioNotebook.open(newURL)` lazily on the next
   save (keep `model` identity: if the bridge can't re-attach an existing document to a re-opened archive, list
   it as a bridge gap and fall back to a rule-4 full write to the new URL on the next save).
8. **PDF.** A notebook with `pdfAsset`: on a background queue `extractPdf(to:)` into
   `~/Library/Caches/com.studyszn.xournal/pdf/<notebook id>/<sha>.pdf` (skip if already there), then
   `backgroundPDFURL` and `PdfBackdropSource` use that file (card 003 already reloads tiles when the PDF arrives
   late). An untitled import keeps using `pdfSourceURL`.
9. **Lazy pages.** A lazy `Page` loads on the main thread the first time `layers`/`node` is read (see
   `XoppCore/Model/Page.swift`). The canvas must never let a render job on the raster queue be the first reader:
   when a page is mounted (card 003's mount), read it on the main thread first (or call
   `notebook.prefetch(pageIndexes:)` for mounted pages ± 2 and wait for it before queueing that page's tiles; read
   the bridge to see which). Opening still does no per-page work (T1b ≤ 1.3). Export, Export for Xournal++, Print
   load all pages on the main thread inside `NotebookExport.snapshot` as today; that is allowed.
10. **Notes panel.** `NotesLibrary.createNotebook` writes `Untitled.kallio` / `Whiteboard.kallio` with
    `KallioNotebook.create` (via `.writing` + rename). Listing already accepts `kallio` and `xopp`; keep both.
    Update `NotesLibraryTests` to expect `.kallio` and to open the file with `KallioNotebook.open`.
11. **Benchmark** (`Bench.swift`, new `kallio` object): build `milestoneLinedDocument(pageCount: 500)`, `create`
    it as a `.kallio` in `kallio-qa/tmp/mac-bench/`, then report `open_ms` (`KallioNotebook.open` + canvas `load`
    until the first page's tiles land; also for a 5-page file and the ratio = T1b), `manifest_ms` (open only, T1a),
    `save_after_stroke_ms` (add one stroke on page 250, time planSave → didSave, T6), `save_main_ms` (main-thread
    part, T6a), `save_bytes` (file growth, T6b), `import_xopp_500_ms` (write the same document as `.xopp`, then
    import → create `.kallio` → open, T10), `compact_ms` after 200 single-stroke saves (T11).

## Tests (`MacTests/KallioDocumentTests.swift`; every file in a fresh temp folder removed in teardown)
- Open `example.kallio`: no error, page count equals its manifest's page count; reading the document does not load
  pages (`page.isLoaded == false` for all) until a page's `layers` is read.
- Edit + save in place: add a stroke to page 0 through `XoppCore` edit functions, `save(to: fileURL, .saveOperation)`
  (wait for completion): the file grew by > 0 and ≤ 256 KB; `KallioNotebook.open` of it shows the stroke on page 0;
  the original page count is unchanged.
- `.xopp` import: opening `doc.xopp` via `NotebookDocumentController.makeDocument` gives an untitled document with
  `fileType == kallioType`; `doc.xopp`'s bytes are unchanged afterwards. Saving it to `a.kallio` (rule 4) → the
  file starts with the `.kallio` magic (spec §1.1) and re-opens with the same page count.
- PDF import + save → `KallioNotebook.open(…).pdfAsset != nil` and NO `three-pages.pdf` file is written beside it.
- Save As to a second location, edit, save again: the second save is an append to the new file (the new file grows,
  the old file is unchanged).
- Error mapping: a random-bytes file named `x.kallio` → the damaged message; (if the bridge offers a way to make a
  too-new manifest in tests) the too-new message.
- Notes panel: `createNotebook` → `Untitled.kallio` that opens with 1 page.

## Build and test commands (through the queue; `H`, `DD` from the task message)
1. `KALLIO_DD="$DD" "$H" mac-build scripts/build-mac.sh`
2. `"$H" mac-test perl -e 'alarm 900; exec @ARGV' xcodebuild -project Xournal.xcodeproj -scheme KallioMac
   -destination 'platform=macOS' -derivedDataPath "$DD" -jobs 4 test -test-timeouts-enabled YES
   -default-test-execution-time-allowance 60 -only-testing:KallioMacTests`  (the whole Mac suite: this card touches
   the document type every suite uses)
3. Release bench: build Release, run `-kallioBench "/Volumes/Regular Files/Repos/kallio-qa/tmp/mac-bench-010.json"`.
4. iPad build: `"$H" ipad-build xcodebuild -project Xournal.xcodeproj -scheme Xournal -destination
   'generic/platform=iOS Simulator' -derivedDataPath "$DD" -jobs 4 -quiet build CODE_SIGNING_ALLOWED=NO`
5. Smoke: `-kallioSmoke` on `MacTests/Fixtures/example.kallio`, `App/Resources/Sample/doc.xopp` and
   `App/Resources/three-pages.pdf` all print ok (the smoke closes documents without saving).
6. `python3 "/Volumes/Regular Files/Repos/kallio-qa/specs/kallio-tools/kallio.py" check <file>` passes on a file the
   Mac app saved twice (rule 4 then rule 5).

## Done means
All commands pass; the bench JSON is in the PR with each T-number against its target (misses explained); one PR
`Mac: .kallio documents (card 010)`, ending with `🤖 Generated with [Claude Code](https://claude.com/claude-code)`.
Don't merge.

## Do not touch
Lead F's packages (see shared rules), `App/`, `Mac/Toolbar/`, `Mac/Settings/`, licence files.

## Amendments (card check, binding)
G1. **No `.writing` + rename for `.kallio`.** `KallioZipWriter.writeNew` already writes a sibling temp file, fsyncs
    and renames atomically, and `KallioNotebook.url` is immutable. So rule 4 calls `KallioNotebook.create(at:
    <final destination>, …)` directly, inside an override of `writeSafely(to:ofType:for:)` (which receives the
    final URL; never `create` inside `write(to:ofType:…)`, which gets a temporary URL). Same for rule 10
    (`NotesLibrary.createNotebook` creates at the final URL).
G2. **Coordinate as the presenter:** every write and compaction on the open file uses
    `NSFileCoordinator(filePresenter: self)`, never `NSFileCoordinator()` (that would ask the document itself to
    relinquish and deadlock inside `performAsynchronousFileAccess`).
G3. **Change counts:** capture `let token = changeCountToken(for: saveOperation)` on the main thread with
    `planSave`; after `didSave` on main call `updateChangeCount(withToken: token, for: saveOperation)` BEFORE the
    completion handler, so edits made during the write stay dirty. Call `performAsynchronousFileAccess`'s
    completion on every path (success, nil plan, error).
G4. **Versions:** override `preservesVersions` to return `false` (append saves don't make `NSFileVersion`
    snapshots; Browse Versions is out of scope; Revert to Saved still works). Say so in the PR.
G5. **Which rule:** decide rule 4 vs 5 by `destination.standardizedFileURL == kallioNotebook?.url.standardizedFileURL`
    (not by `fileURL`), so after a Finder move the next save is a rule-4 full write to the new place with the same
    notebook id. Rule 7 becomes only this (remove "close and re-open": `KallioNotebook` has no `close()` and
    `open` makes a new document). List "re-point an open notebook after a move" as a bridge gap in the PR.
G6. **Rule 4 details:** `.saveToOperation` and `.autosaveElsewhereOperation` never replace the live session.
    `notebookId: nil` (new id, spec §3.1) for Save As and Save To; keep the current id only for the post-move
    rewrite. `input.title = DocumentTitle.notebookName(url.lastPathComponent)`.
G7. **Serialise planning:** one gate on the main thread: no `planSave`/`planCompact` while a write or compaction is
    in flight (queue the request and run it after `didSave`/`didCompact`). Compaction is coordinated (G2) and
    updates `fileModificationDate` in `didCompact`. A compaction started at close keeps the session alive until it
    finishes. Read-only: Save is disabled in `validateUserInterfaceItem`; `save(…)` still calls its completion
    handler (`nil` for autosave, an error with the read-only message for an explicit save). Never return without
    calling the completion handler.
G8. **PDF extraction:** create the cache folder first; run `extractPdf` on the saver queue (it reads `manifest`/
    `archive`, so it must not race `didSave`/`didCompact`); on a cache hit call `try? notebook.warmPdfKey(cacheURL)`.
    When extraction finishes, tell the canvas to re-run its PDF open (add `CanvasViewController.pdfDidChange()`);
    `PdfBackdropSource.url(for:)` and `backgroundPDFURL` prefer `extractedPDFURL` for `.kallio` documents. Before a
    rule-4 write of a notebook with `pdfAsset`, make sure extraction is done (synchronously on the saver queue) so
    `input.pdf` is set and the PDF is never dropped.
G9. **Lazy pages (replaces rule 9):** the canvas already reads pages only on the main thread (`PageSnapshot`), so no
    raster-queue race. Add fire-and-forget `notebook.prefetch(pageIndexes:)` for mounted pages − 8 … + 8 each time
    the mounted range changes, before `prefetchPreviews` runs. Don't wait on it.
G10. **More call sites:** `EditorViewController`'s drop filter accepts `kallio`, `xopp`, `xoj`, `pdf`;
    `NotebookExportTests` loads its fixture the new way (open a `.xopp` through the controller or the model
    directly); export names strip `.kallio` via `DocumentTitle.notebookName` before `ExportNames.exportBaseName`.
G11. **Revert / re-read:** `read(from:ofType:)` on an existing document first drains the saver queue, cancels the
    compaction timer, and resets `kallioNotebook`, `extractedPDFURL`, `pdfSourceURL`, `isReadOnly`, the recovered
    flag and `history`.
G12. **Tests (fixes):** use `NotebookDocument(contentsOf:ofType:)` to open, and `save(to:ofType:for:
    completionHandler:)` with an expectation. Append check: the file's first `oldSize` bytes are unchanged after the
    save and `0 < growth ≤ 256 KB`. Magic: bytes `0..<4` are `PK\x03\x04` and bytes `30..<73` are
    `mimetypeapplication/vnd.kallio.notebook+zip` (spec §1.1). `isLoaded == false` is checked right after open,
    before anything (like `isWhiteboard`) touches layers. Too-new: build a manifest with version 99 using KallioKit
    (`KallioManifest` + `KallioZipWriter.writeNew`) — no "if". Error wording follows the spec §8 exactly
    (`.notKallio` → `This file isn't a Kallio notebook.`; too new → the spec's sentence); rule 2's sentences are
    replaced by the spec's. Declare `MacTests/Fixtures/example.kallio` as a test resource in `project.yml`.
G13. **Bench:** temp files under `<output folder>/mac-bench/` (created and removed); `T1`/`T1b` = `open` +
    canvas `load` (layout only); tiles-landed is reported separately as `T2`.
