# M2c review — document session, local library, import/share, autosave

Commit `33a9cc5` against its parent. Read-only review: nothing was built or run. Line numbers are from that commit.

Verdict: the save pipeline follows the M2a/M2b rules. `saver.xml` runs on the main thread, gzip and the write run on one serial queue, the write is temp file + `replaceItemAt`, reads are plain `Data(contentsOf:)` (no `.mappedIfSafe`), dirty clears only when the written generation is still current, and a file that fails to parse never becomes a session, so nothing autosaves over it. The gaps are around the pipeline: a failed save is never shown and the session is thrown away anyway, UI tests can wipe the real library, one in-editor button loses edits, a notebook can vanish from the grid, and every share is called `doc.xopp`.

Autosave cadence (25 s / 2 min versus 2 s) is being changed separately and is not covered here.

## Must-fix

1. **A failed save is silent, and leaving the notebook then discards the edits** — `App/Session/DocumentSession.swift:267-278`, `App/Session/AppModel.swift:146-155` (also `:68`, `:141`, `:247`, `:317`).
   `fail()` stores `lastError`, but nothing reads it except `kickNext` (`DocumentSession.swift:281`). On a full disk the user sees nothing. `closeEditor()` calls `saveAndWait()` and then sets `session = nil` without checking the result, so every edit since the last good save is dropped. The same happens if the 30 s spin at `:247` times out.
   Fix:
   - `DocumentSession.saveAndWait()` returns `Bool`: `return loadFailed || document.generation == savedGeneration`.
   - `AppModel.closeEditor()`, `open(_:)`, `newBlank()`, `importXopp`, `importPDF`: `guard session?.saveAndWait() ?? true else { showSaveFailed(); return }`. Keep `session` and `route` as they are.
   - `showSaveFailed()`: alert titled "Couldn't save this notebook", message from `session.lastError` plus "Free up space on this iPad, then try again.", buttons **Try again**, **Share a copy** and **Discard changes** (destructive). "Share a copy" gzips the main-thread XML snapshot into `tmp/` and opens the share sheet, so the work can leave the device even when the store cannot be written.
   - In the editor, show a banner while `session.lastError != nil`. `session.onChange` already fires at `:271`; `CanvasViewController.swift:833-835` only republishes debug. Reuse `missingLabel`'s slot, text "Not saved – storage is full".
   - Map `NSFileWriteOutOfSpaceError` / `ENOSPC` to "This iPad is out of storage." at `DocumentSession.swift:270`. Today every error reads "The notebook could not be saved."

2. **`-xwResetLibrary` deletes the real library, and UI tests write into it** — `App/Session/LocalStore.swift:18-21, 50-59`, `App/Session/AppModel.swift:31-35`, `AppUITests/LibraryTests.swift:48-49, 69`.
   The app is now signed for the owner's iPad. Running `LibraryTests` on that iPad removes `Application Support/Notebooks` and every real notebook in it. The legacy-route tests also add a notebook to the real library on each `debugDraw` (`CanvasViewController.swift:843-858`).
   Fix: in `LocalStore.root`, use `"Notebooks-UITest"` in place of `"Notebooks"` when the arguments contain `-xwUITest`. `reset()` then only removes that root. Wrap the reset call at `AppModel.swift:32-34` in `#if DEBUG`. Skip `migrateIfNeeded()` when `-xwUITest` is set, so a test run never moves the real `current/` notebook into the test root.

3. **"New from PDF" inside an open notebook loses pending edits and shows the new notebook without its PDF** — `App/Canvas/CanvasViewController.swift:860-867, 899-932`, `App/Session/AppModel.swift:51-53`, `App/RootView.swift:29`.
   The M3a button is still visible in the library-opened editor (`:718`, never hidden). Its path creates a new notebook and calls `installOpenedPDF`, which replaces `session` without saving the old one (`:928`). The old session is released and its pending autosave closure finds `nil`. Then `AppModel.adopt` changes `model.session`, `.id(session.notebookId)` changes, and SwiftUI builds a second `CanvasViewController`. That one calls `AppModel.shared.takePDF()` (`:121`) and gets `nil`, because `adopt` never set `restoredPDF`. From reading the code, the PDF pages are then white with no "Pick its PDF" banner until the notebook is reopened from the library. Confirm on the simulator.
   Fix: at the top of `newFromPdf()` add `if session != nil, case .editor = AppModel.shared.route { AppModel.shared.newFromPDF(); return }`. `AppModel.importPDF` already saves first and passes the handle through `present`. Also add `session?.saveAndWait()` as the first line of `installOpenedPDF` for the legacy route.

4. **A notebook folder with no readable `meta.json` disappears from the library** — `Packages/XoppKit/Sources/XoppSync/LocalLayout.swift:138`, `:157-161`, `:269-295`.
   `list()` skips any folder whose meta is missing, undecodable, or has a different id. Three ways to get there:
   - `migrateLegacy` moves `doc.xopp` (`:276`) and writes the meta last (`:292`). A crash or throw in between leaves the notebook in `Notebooks/migrated-current/` with no meta. The next launch finds no legacy `doc.xopp` and returns nil. The old notebook is on disk but can never be opened.
   - `storeNotebook` writes the document, then the meta. `importXopp` (`AppModel.swift:276`) does not clean up when that throws.
   - Any later release that adds a non-optional field to `LocalNotebookMeta` makes every existing meta undecodable, so the whole library looks empty.
   Fix: in `list()`, when `readMeta` fails but `doc.xopp` exists, build a meta (`id` from the folder name, title "Notebook", `pageCount` 0, both dates from the file's modification date, `hasBackground` from `hasBackground(id:)`), try to write it, and include it. In `migrateLegacy`, write the meta before moving `doc.xopp`. Add a `LocalLayoutTests` case for a folder with a document and no meta.

5. **Every shared notebook is named `doc.xopp`, and the PDF is left behind** — `App/Canvas/CanvasViewController.swift:1082-1091`, `App/Session/ShareController.swift:5-12`.
   The share sheet gets `Notebooks/<uuid>/doc.xopp`. AirDrop, Mail and Save to Files all show "doc.xopp", so the M2c iPad check (share back to the Mac, open in desktop Xournal++) produces `doc.xopp`, `doc 2.xopp`, and so on. It also hands other apps the live store file. For a notebook made from a PDF, the `.xopp` refers to the PDF by name and the PDF is not shared, so desktop Xournal++ asks for it.
   Fix: in `shareNotebook`, after the save, on the save queue: create `tmp/Share/<UUID>/`, copy `doc.xopp` to `<safe title>.xopp`, and if `background.pdf` exists copy it under the basename the document refers to (`PdfLookup.basename` of the first PDF page's `filename`). Present `[xoppURL, pdfURL]`. Safe title: replace `/`, `:`, `\` and control characters with `-`, trim, cap at 80 characters, fall back to "Notebook". Remove `tmp/Share` in `completionWithItemsHandler` and at launch. With fix 1, do not share when the save failed.

## Should-fix

1. **`saveAndWait` spins a nested run loop on the main thread** — `DocumentSession.swift:98-108, 246-251`. `RunLoop.run(mode: .default)` delivers touches and timers, so a second tap on a notebook or on Library re-enters `open` or `closeEditor` while the first call is still on the stack. Replace it with `save(completion:)`: set `openingText = "Saving…"` (it blocks touches), change the route in the completion. M5d needs the same shape ("leaving the editor waits for the pending save, writes a cover if due").

2. **The cover is rendered inside every save** — `DocumentSession.swift:145, 226-234`.
   - It runs before `didWrite` is dispatched, so `running` stays true, the background task stays open, and closing the notebook waits on a PNG encode. Dispatch `didWrite` first, then render.
   - It makes a new `ImageCache()` every time, so every image on page 1 is decoded again on each autosave. Render only when page 1's `revision` differs from the last one rendered, and at most once a minute plus on close (plan section 5.9, "Covers").
   - Nothing writes a cover on import, New blank or New from PDF, so those cards are white until the first edit. Render one in `AppModel.present` when `thumb.png` is missing.
   - 160 px wide is blurry in a 160 pt cell on a 2× screen. The plan says about 240 pt × screen scale.

3. **`verifyRoundTrip` runs on every Share** — `CanvasViewController.swift:1086`, `DocumentSession.swift:173-190`. It computes `modelSignature` of the whole document on the main thread, then reads and parses the file again, before the share sheet appears. On a 20 MB notebook that is a visible stall. Run it only when `debug.uiTest`, and otherwise present straight away.

4. **The background save depends on the `dirty` flag** — `DocumentSession.swift:87`. `dirty` is only refreshed by `noteEdit()`. An edit path that forgets to call it (the M4 tools are coming) skips the background save. Use `document.generation != savedGeneration || running || pending`. Also call `saveForBackground()` on `.inactive` at `RootView.swift:56-60`. It is a no-op when clean, and it gives the save a head start when the user swipes the app away.

5. **Switching notebooks does not flush the outgoing session in one place** — `AppModel.swift:350-367`. Each caller saves before starting its background load; `present` then replaces `self.session`. The opening overlay blocks touches, so the window is small, but one line removes it: in `present`, `if let old = self.session, old !== session { _ = old.saveAndWait() }`.

6. **Retry behaviour after a failure** — `DocumentSession.swift:202-212, 218-225, 267-278`.
   - `fail()` pokes the scheduler with no back-off, so a full disk re-serialises the document on the main thread at every idle interval. Use `backoffDelay(attempt:)` from `SaveScheduler.swift:95`.
   - When `mayWrite` is false because the gzip was empty (`:208-211`), nothing schedules a retry until the next edit. Call `fail(...)` there.
   - `updateListing` throwing after `writeDocument` succeeded (`:218`) is reported as a failed save and `savedGeneration` is not advanced. Make the listing `try?` and still call `didWrite`.

7. **Import has no size or space check** — `AppModel.swift:253-254`, `LocalStore.swift:106`. `Data(contentsOf:)` plus gunzip plus the tree is about 3× the XML size. A very large file ends in a jetsam kill with no message. Before reading, check `fileSizeKey` and refuse above a cap (for example 250 MB compressed) with "That notebook is too large to open on this iPad." Check `volumeAvailableCapacityForImportantUsageKey` against the file size (plus the PDF) before copying.

8. **"Open in" copies are never deleted** — `RootView.swift:50-52`, `AppModel.swift:131-138`. With `LSSupportsOpeningDocumentsInPlace` false, iOS copies each file to `Documents/Inbox/`. The app copies it again into the store and leaves the Inbox copy. The disk fills, the copies go into iCloud backup, and a repeated file arrives as `name-1.xopp`, which becomes the title. After a successful import, remove the source when its path is inside `Documents/Inbox` or the app's `tmp`.

9. **Failed import leaves a half notebook** — `AppModel.swift:276-280`. If `stagePDF` or `commitStagedPDF` throws after `makeNotebook`, the user sees "Couldn't open the notebook" but the notebook stays in the grid with `hasBackground: true` and no PDF. In the `catch`, call `LocalStore.removeNotebook(id)` (declare `id` before the `do`), as `createFromPDF` does at `LocalStore.swift:180-183`.

10. **Drops from Files** — `AppModel.swift:175-196`. Only `public.file-url` is accepted, and the file is read without `NSFileCoordinator`. A drag of an iCloud Drive file that is not downloaded gives a placeholder and `Data(contentsOf:)` fails. Read through `NSFileCoordinator().coordinate(readingItemAt:options:[.withoutChanges])` with the security scope held, and also accept `com.studyszn.xopp` and `.pdf` through `loadFileRepresentation`, copying the temp file inside the handler. Needs an iPad check; the simulator cannot drag from Files.

11. **Notebook ids are upper-case UUIDs and one is not a UUID** — `AppModel.swift:72, 256`, `LocalStore.swift:157`, `CanvasViewController.swift:846`, `LocalLayout.swift:79`. `UUID().uuidString` is upper case; Postgres returns lower case; the iOS volume is case-sensitive. In M5d the same notebook would get two folders. Use `UUID().uuidString.lowercased()` everywhere now, and give the migrated notebook a real UUID in place of `migrated-current`.

12. **The session can be released on the save queue** — `DocumentSession.swift:148-169`. The gzip closure holds a strong `self` while it runs. If the main-thread block finishes first, the last release, and with it the free of the whole document tree and history, happens off the main thread. Capture only `xml` in the queue closure and hop back with `[weak self]`.

13. **`stagePDF` deletes its own source when source equals the staged file** — `LocalStore.swift:99-105` (carried over from `NotebookStore`). The delete at `:99-101` runs before the equality check at `:102`. No caller hits it today. Move the equality check above the delete.

14. **No flush before the rename** — `LocalLayout.swift:186-192`. `data.write(to: temp)` then `replaceItemAt` survives an app kill. For a power loss or a hard reset, open the temp file with `FileHandle`, write, call `synchronize()`, close, then rename.

## Checked and fine

- No `.mappedIfSafe` anywhere; `LocalDirectory.readDocument` is a plain read (`LocalLayout.swift:165-170`).
- Import stores the original bytes, not a re-serialised copy (`AppModel.swift:276`), and parses before anything is written, so an unreadable file never enters the store.
- Parse failure on open clears `session` (`AppModel.swift:234-241`); nothing can autosave over the file. `markUnreadable()` is unused.
- The picker uses `asCopy: true` and "Open in" delivers a copy, so there is no long-lived security scope to manage. `startAccessingSecurityScopedResource` is taken on the main thread and released in the background `defer` (`AppModel.swift:249-251, 319-321`).
- `DocumentSession` state is main-thread only; the save queue sees only `xml`, `data`, ids and a `PageSnapshot`. One save runs and one is pending.
- Ids are checked as a single path component (`LocalLayout.swift:53-60`).
- Back to the library: every closure the canvas hands out captures `self` weakly, there is no display link or timer, and `AppModel` clears `restoredPDF`. From reading, the controller, tiles, previews, image cache and PDF handle are released when the route changes. Not measured: add a `deinit` log to `CanvasViewController` and check the memory graph once.
- Default file protection (until first unlock) lets the background save finish with the screen locked. Do not add the Data Protection "complete" entitlement without revisiting this.

## Later notes

- **iCloud backup**: `Application Support/Notebooks` is backed up, which is right while a local notebook is the only copy. In M5d, set `isExcludedFromBackup` on a notebook's folder once it has a cloud row and no unsent edits, and clear it when it turns dirty. Set it on the folder, not on files: an atomic replace creates a new file and drops the flag. Exclude `thumb.png` always.
- The library has no delete, rename or share. A notebook that fails to parse (including a migrated one) can be neither removed nor exported. M5c brings the actions; until then at least a long-press "Share file" and "Delete" on the card.
- `NotebookThumb` loads the PNG on the main thread in `body` (`LocalLibraryScreen.swift:57-58`). Fine for a few dozen cards; `CoverLoader` replaces it in M5c.
- The cover has no PDF backdrop (already listed as a deviation). Pass `pdf:` to `Thumbnailer.png` from the open handle.
- `UIPrintInteractionController.shared.printingItem` keeps the last exported PDF bytes alive after printing (`CanvasViewController.swift:1027`, from M3b). Set it to nil in the completion handler.
- `DocumentSession.title` is not written into the `<title>` node. Rename in M5c must edit the node (M2b review, notes for M5).
- `session.replace(document:)` is unused; remove it or use it for the legacy route.

## What M5c and M5d need from this store

So the store is extended, not rewritten:

1. **Version the meta now.** Add `schemaVersion: Int` (default 1) to `LocalNotebookMeta` with a hand-written `init(from:)` that uses `decodeIfPresent` for everything after `id`. All later fields are optional. With must-fix 4, an old or damaged meta never hides a notebook.
2. **Fields M5 will add** (all optional): `owner` (user id; nil means local-only), `cloudId` if it ever differs from `id`, `baseVersion` (server version of the bytes on disk), `unsent` (true from the first local write after the last upload; must be on disk, because `generation` restarts at launch), `folderId`, `starred`, `trashedAt`, `lastOpenedAt` (for the 2 GB oldest-first cap), `byteSize`, `coverUpdatedAt`.
3. **Accounts.** Nothing ties a folder to a user. Either `Notebooks/<owner or "local">/<id>/` or the `owner` field plus a filter in `list()`. Decide before M5b signs anyone in, or a second account sees the first one's cached notebooks.
4. **Upload the bytes that were written.** Add `var onLanded: ((Data, Int) -> Void)?` to `DocumentSession`, called from `didWrite` with the same `data` and `generation`. `CloudSession` uses that; it must not serialise again (M2b review). `SaveTicket.bytes` is passed as empty `Data()` at `DocumentSession.swift:139`; either fill it or drop the field so nobody uploads it by mistake.
5. **One writer per notebook.** Each `DocumentSession` creates its own queue. The downloader and the pending-save store will also write `doc.xopp`. Move the serial queue into `LocalDirectory` (one queue, or one per id) so a download can never replace the file under an open session. Refuse a download for the id that is open.
6. **Store operations M5c calls**: rename (meta plus `<title>`), duplicate (copy the folder under a new id), trash and restore (`trashedAt`), delete, and `storeNotebook` for downloaded bytes (exists). Put them on `LocalDirectory` in `XoppSync` with tests, not in the app-side `LocalStore` enum, and make `LocalDirectory` usable behind the `NotebookDirectory` protocol so `LibraryStore` can merge local and cloud rows.
7. **Timestamps.** `LocalLayout.timestamp` has whole seconds and `Z`. Postgres sends microseconds and `+00:00`. Parse both and compare as `Date`, not as strings (`LocalLayout.swift:141-144` sorts strings).
8. **Pending saves** live beside the notebook (`Notebooks/<id>/pending.json`) so deleting the folder deletes its queue entry.
9. **Leaving the editor** must be completion-based (should-fix 1) before the cloud save and cover upload are chained onto it.
10. **Deep links.** `onOpenURL` already ignores non-file URLs (`AppModel.swift:132`), so `xournal://auth-callback` and `xournal://notebook/<uuid>` can be routed in front of it without touching import.
