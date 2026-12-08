# 105 — App: `.kallio` is the library format (open, save, migrate)

Worktree: `/Volumes/Regular Files/Repos/kallio-qa/wt/ios-f105`, branch `kallio/105-library`.
Depends on card 104 (`XoppKallio`). Spec: `/Volumes/Regular Files/Repos/kallio-qa/specs/kallio-format.md`.
Rules: `docs/tasks/1xx-RULES.md`. Read `AGENTS.md` (machine rules) and `docs/tasks/104-kallio-bridge.md` (the API).

## Goal

Every notebook in the iPad library is stored as `doc.kallio` (self-contained, PDF embedded) and saved by append.
Existing `doc.xopp` notebooks are converted the first time they are opened, safely. The cloud keeps receiving
`.xopp` exactly as today (the web and Android apps read it; changing the cloud format is a later cross-app step).

## Today (read these first)

- `App/Session/LocalStore.swift`, `Packages/XoppKit/Sources/XoppSync/LocalLayout.swift` (`LocalNotebookName`,
  `LocalDirectory`: `makeNotebook`, `storeNotebook`, `readDocument`, `writeDocument`, `list`, `rebuiltMeta`,
  migrations): a notebook is the folder `Application Support/Notebooks/<space>/<id>/` with `doc.xopp`,
  `background.pdf`, `meta.json`, `thumb.png`, `pending.json`.
- `App/Session/AppModel.swift`: `openExisting` (reads `doc.xopp` on a background queue), `createAndOpen`,
  `importXopp`, `importPDF`, `downloadCloudNotebook`, `reloadFromCloud`, `shareStored`, `shareRecoveryCopy`.
- `App/Session/DocumentSession.swift`: `save()` serialises `.xopp` on the main thread, gzips and writes on the
  store's `writer` queue, then `onLanded(bytes, generation)` hands the bytes to the cloud
  (`App/Cloud/CloudSession.swift`). `verifyRoundTrip` re-reads the file.
- Bookmarks: `BookmarkStore` in `App/Tools/SidebarPanels.swift` (UserDefaults, by page object).

## `.xopp`-only code that must learn `doc.kallio` (Neon review, 8 Dec)

Each of these reads or checks `doc.xopp` directly today; make each work when the folder has only `doc.kallio`, and
list them in the PR body: `App/Cloud/CloudSession.swift` (`attach` when `unsent`, `drainUnsent`),
`App/Cloud/NotebookDownloader.swift` (the branch that calls `makeNotebook` when `doc.xopp` is missing would throw
`.exists` for a `.kallio` folder: use `storeNotebook`/check the folder), `App/Session/AppModel.swift`
(`fileIsOnDisk`, `shareRecoveryCopy`, `shareStored`), `App/Library/LibraryStore.swift` (`rename`, `duplicate`,
`saveCopy`), `App/Session/DocumentSession.swift` (`readSaved`), `XoppSync/LocalLayout.swift`
(`migrateFlatNotebooks`, `rebuiltMeta`, `list`). Where the cloud needs `.xopp` bytes for a notebook that only has
`doc.kallio` (an unsent upload after relaunch), add `KallioXopp.bytes(fromKallioAt: URL) throws -> Data` in
`XoppKallio`: opens its **own** `KallioNotebook` instance on the calling background queue (not shared with any
session), loads every page, `write(document)`. You may add `KallioKit` to `XoppSync`'s dependencies in
`Package.swift` so `LocalLayout` can read a manifest.

## Behaviour (numbered rules)

### Storage
1. Add `LocalNotebookName.kallio = "doc.kallio"`, `kallioWriting = "doc.kallio.writing"`,
   `legacyBackup = "doc.xopp.migrated"`. A notebook folder is valid if it has `doc.kallio` **or** `doc.xopp`
   (`LocalDirectory.list`, `rebuiltMeta`: when only `doc.kallio` exists, rebuild the meta from its manifest:
   `title`, page count, `hasBackground` = it has a PDF asset).
2. `doc.kallio` wins when both exist, except rule 9 (cloud download).

### Opening (`openExisting`)
3. If `doc.kallio` exists: `KallioNotebook.open` on the background queue (it reads only the directory and manifest).
   If the notebook has a PDF asset: make sure `background.pdf` is the working copy of it — if the file is missing,
   or `meta.pdfHash` differs from the asset key, `extractPdf(to:)` into `incoming.pdf` then move it over
   `background.pdf` (so the rest of the app, which opens PDFs by URL, is unchanged); set `meta.pdfHash`. Then
   `PdfDocumentHandle` as today. Hand the `KallioNotebook` to the `DocumentSession` (new stored property).
   - `recovered` → open with the banner "This notebook was recovered from an interrupted save. Your last few seconds
     of changes may be missing." (use the existing `banner:` path of `present`).
   - `readOnly` → banner "Made with a newer version of Kallio Notes. Update the app to edit it." and the session
     refuses saves (like `loadFailed`).
   - `KallioOpenError.tooNew` → the open fails with "This notebook was made with a newer version of Kallio Notes.
     Update the app to open it."; `.damaged`/`.notKallio`/`.invalid` → "This notebook is damaged and can't be
     opened." The file is never written in these cases.
4. Bookmarks: for a `.kallio` session, `BookmarkStore` is loaded from `notebook.bookmarks` (page id → label; map to
   the page objects by `page.id`) instead of UserDefaults, and is no longer written to UserDefaults for it. Add
   `BookmarkStore.labelsByPageId(pages:) -> [String: String]` for saving.
5a. Find (`App/Tools/FindInkSession.swift` `prepare`, which snapshots every page on the main thread) must not load
   lazy pages at open: index only pages where `isLoaded` is true, and index the others as they load (hook the
   loader through a notification or a callback on `KallioNotebook`). `CanvasViewController.publishDebug` (UI tests)
   likewise only reads loaded pages. Search for any other `document.pages` loop that reads `layers` at open
   (`grep -n "pages" App/Canvas/*.swift App/Tools/*.swift`) and fix or list it.
5. Prefetch: after the first page is shown, call `notebook.prefetch(pageIndexes:)` for the visible pages ± 2, and
   again when the visible page changes (find the existing "visible page changed" hook in `CanvasViewController`).

### Saving (`DocumentSession.save`)
6. For a session with a `KallioNotebook`: on the main thread `planSave(KallioSaveInput(title:, bookmarks:
   labelsByPageId, pdf: background.pdf URL if `store.hasBackground(id:)`, cover: nil, generator: "Kallio Notes iPad
   <CFBundleShortVersionString> (<CFBundleVersion>)", now: Date()))`; nil → nothing to write (treat as saved).
   On `store.writer`: `plan.write()`; back on main: `notebook.didSave(result, plan:)`, update the listing
   (`updateListing` as today) and continue with the existing landed/dirty logic. Keep the existing sequencing
   (`SaveSequencer`, `running`/`pending`, retries, `-xwFailSaves`).
7. Cloud: only when `onLanded` is set (the session is attached to a cloud controller), also build the `.xopp`
   bytes exactly as today (`document.saver.xml` on main + `encodeXopp` on the writer queue) and pass **those**
   bytes to `onLanded`. Without a cloud controller no `.xopp` is built. (Known cost: for a signed-in user the first
   save after opening a big notebook loads every page to build the `.xopp`; record this in the PR body.)
8. `verifyRoundTrip` for a `.kallio` session: re-open the file with `KallioNotebook.open` on the writer queue and
   compare page count and the list of page ids with the live document (coordinates are quantised in the file, so
   `modelSignature` would differ). Match → `fileMatchesModel = true`.
9. After a successful save, if the notebook has been open for > 30 s of idle (no edit for 30 s), or when the tab
   closes or the app goes to the background, run `notebook.compactIfNeeded(force: false)` on `store.writer`.

### New notebooks
10. Every path that creates a library notebook writes `doc.kallio` with `KallioNotebook.create(at:from:notebookId:
    input:)` instead of `doc.xopp`: `createAndOpen` (blank, whiteboard, photos, camera scan), `createFromPDF`
    (after the PDF is staged as `background.pdf`, pass it as `input.pdf`), `importXopp` (after the `.xopp` is read and
    its PDF found as today). Write to `doc.kallio.writing` and rename to `doc.kallio` (so a crash never leaves a
    half file under the real name). The `XoppDocument` passed in becomes the session's document.
11. `.xopp` import keeps the user's file untouched (the picker already copies it): the library gets a new `.kallio`
    notebook. Nothing in the library folder is `.xopp` for a new notebook.

### Migration of existing notebooks (never lose data)
12. Opening a notebook that has only `doc.xopp`: migrate **inside `openExisting`'s background block, before the
    session is created and presented** (so no edit can happen during migration), on that same queue:
    a. `KallioNotebook.create(at: doc.kallio.writing, from: <a fresh read of the same doc.xopp>, notebookId: id, input:
       title, bookmarks from UserDefaults (the old `BookmarkStore` key for this notebook, mapped by index to the new
       page ids), pdf: background.pdf if present)`;
    b. **verify**: open `doc.kallio.writing`, load every page, and check with `KallioVerify.matches(original:
       reopened:)` (write this helper in `App/Session/KallioMigration.swift`: same page count, sizes, backgrounds,
       layer and element counts and kinds, every stroke point within 0.006 pt, text strings equal, image payload
       sizes equal);
    c. only if it matches: rename `doc.kallio.writing` → `doc.kallio`, rename `doc.xopp` → `doc.xopp.migrated`, and
       from then on the open session uses the `.kallio` (re-open it; the user sees no change);
    d. if anything fails: delete `doc.kallio.writing`, keep `doc.xopp`, keep working on `.xopp` for this session
       (exactly today's code path), and log `kallio-migration-failed <id> <reason>` to the console. It is tried again
       next time.
    e. because it runs before `present`, there are never unsaved edits; the user sees "Opening…" a little longer
       the first time (log the migration time).
13. `doc.xopp.migrated` is deleted at launch when it is more than 14 days old and the notebook's `doc.kallio` opens
    (`KallioNotebook.open` succeeds). Put this in `LocalStore.migrateIfNeeded` on a background queue.
14. Free space: before 12a, if `volumeAvailableCapacityForImportantUsage` < 2 × (doc.xopp size + background.pdf
    size) + 50 MB, skip the migration (rule 12d) with reason `low-space`.

### Cloud coexistence
15. Any code that writes a downloaded or reloaded cloud `.xopp` into the notebook folder (`writeDocument` callers in
    `NotebookDownloader`, `reloadFromCloud`, `keepMineAsCopy`, …): after writing `doc.xopp`, move an existing
    `doc.kallio` aside to `doc.kallio.stale` (delete any older `.stale`), so the next open reads the fresh `.xopp` and
    migrates it (rule 12). List every caller you changed in the PR body. If a reload is abandoned (the user edited
    during `reloadFromCloud` and the old session resumes writing), move `doc.kallio.stale` back to `doc.kallio`
    and delete the downloaded `doc.xopp` before the session's next save, or the session's next append fails
    ("file changed on disk") and the cloud copy would win at the next launch.
16. `shareRecoveryCopy` and `shareStored` keep working (card 106 changes what they share).

## Tests

Unit tests, `Packages/XoppKit/Tests/XoppSyncTests/` (for `LocalLayout` changes) and a new
`App`-independent helper test where possible:
1. `LocalLayoutKallioTests.testListAcceptsKallioOnly`: a folder with only `doc.kallio` (made with
   `KallioNotebook.create`) and no `meta.json` → `list()` rebuilds the meta with the manifest title and page count.
2. `testKallioWinsOverXopp` and `testStaleAfterCloudWrite` for rules 2 and 15 (whatever layer you put the logic in;
   if it is app-only, test it through a small pure function you add to `XoppSync`).
3. `KallioMigrationTests` (put `KallioVerify` in `XoppKallio` if that makes it testable from SwiftPM; then the test
   goes in `Tests/XoppKallioTests`): every fixture `.xopp` → migrate into a temp folder → `doc.kallio` exists,
   `doc.xopp.migrated` exists, verify matches; a forced failure (make `create` throw by passing a read-only folder)
   leaves `doc.xopp` in place and no `.writing` file.

UI test (one, with Xcode 27, see `docs/tasks/1xx-RULES.md` and `README` of kallio-qa): run the existing smoke test
that creates a notebook, draws and reopens it (find it in `AppUITests/`; probably `SmokeTests`), unchanged, and it
must pass. Then check by hand in the simulator log that the notebook folder has `doc.kallio` and no `doc.xopp`.

## Commands

```bash
cd "/Volumes/Regular Files/Repos/kallio-qa/wt/ios-f105"
xcodegen generate
"/Volumes/Regular Files/Repos/kallio-qa/bin/kallio-heavy" kallio-105 scripts/test.sh --filter "XoppKallioTests|XoppSyncTests"
"/Volumes/Regular Files/Repos/kallio-qa/bin/kallio-heavy" kallio-105-app scripts/build-app.sh
"/Volumes/Regular Files/Repos/kallio-qa/bin/kallio-heavy" kallio-105-ui env DEVELOPER_DIR="/Volumes/Regular Files/Xcode/Xcode-27.app/Contents/Developer" scripts/uitest.sh -only-testing:XournalUITests/<the smoke test you chose>
```

`project.yml`: add the `XoppKallio` product to the app target's dependencies (next to `XoppSync`).

## Done

Tests and the build pass; the UI smoke test passes; PR `App: .kallio library storage, migration and saves (card
105)` whose body lists each changed `writeDocument`/`storeNotebook` caller and the rule it follows.

## Do not touch

`KallioKit` and `XoppKallio` sources (report bugs instead), the cloud upload format, Supabase tables, licence files.
Never delete a user's `doc.xopp` except by the rename in rule 12c and the 14-day cleanup in rule 13.

## Notes from card 104 (merged as #138; read `Sources/XoppKallio/KallioNotebook.swift`)

- Compaction is `planCompact(force:)` (main) → `KallioCompactPlan.run()` (writer queue) → `didCompact(_:)` (main);
  `compactIfNeeded` does not exist. The app triggers it (rule 9).
- Call `notebook.warmPdfKey(backgroundPdfURL)` on the background queue when opening (rule 3) and after the PDF
  changes (Append PDF pages, `CloudSession.backgroundPdfChanged`), so `planSave` never hashes a big PDF on the main
  thread.
- Pass `input.pdf` on **every** save of a notebook that has `background.pdf`, or duplicated PDF pages lose their
  asset.
- Check `readOnly` before `planSave` (it asserts).
- `create(at:from:)` on a document opened from another `.kallio` drops unknown data: "Duplicate notebook"
  (`LibraryStore.duplicate`) must copy `doc.kallio` (then give the copy a new id with `create` only if it has no
  unknown data — simplest: copy the file and keep its manifest id; the library meta uses the folder id).
- Hiding/showing a layer does not bump `document.generation`: treat a layer visibility change as an edit for the
  save scheduler (find `setLayerVisible`'s callers in the app and call the session's `noteEdit()` after it).
