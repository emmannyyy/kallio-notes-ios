# M4e/f/i/j select, gestures, layers, sidebar and M5b-fix/M5c/M5d library and sync review (Fable, read-only)

Read from `e4edd04`, `e8b6ed2`, `c1aa61b`, `a9e03ce`, `381bec3`, `2a680b3`, `3eeec3d`, `a187cf5`, and the web sources (`cloud/sync.ts`, `cloud/useCloud.ts`, `cloud/queue.ts`, `ui/Viewer.tsx` pointer and three-finger handlers, `ui/useMarkup.ts` undo/redo). Nothing was built or run. No sign-in was attempted.

Line numbers: `App/Cloud`, `App/Library`, `App/Session`, `App/Tools/CanvasStructure.swift`, `App/Tools/PageSidebar.swift`, `App/Canvas/SelectionController.swift`, `App/Canvas/MultiTouchCommandRecognizer.swift` and `XoppSync` are unchanged since `a187cf5`, so their numbers are exact. `CanvasInk.swift` and `CanvasViewController.swift` were changed by the later M4g and LaTeX commits while I read; for those I give the function name and the line at the time of reading.

Not reviewed: pixel look of the library, action bar, layer panel and sidebar against the web (only obvious gaps are listed), `TemplatePicker`, `LibrarySidebar`, the replay scripts, and the M4g text tool.

## Verdict

- **M5b fixes (`e4edd04`)**: the pinned directory, local-scope sign-out, `nextWhileProbing` and the `bridge` queue are right. One small race left (should-fix 21).
- **M5d sync (`e8b6ed2`)**: the engine logic in `XoppSync` matches the web and the upload does use the landed bytes. The app wiring around it is not finished: nothing the engine learns is written back to disk, so the second session of any cloud notebook breaks (must-fix 1 to 5). The iPad checks in `PROGRESS.md` will fail as written.
- **M5c library (`c1aa61b`, `a9e03ce`)**: this is a local library with cloud-shaped rows. It never lists, downloads, patches or deletes anything in Supabase. `NotebookDownloader` has no caller. `PROGRESS.md` marks M5c and M5d "done"; they are done to the UI-test acceptance only (must-fix 6).
- **M4e select, M4f gestures**: the edit functions and the classifier are right. The problems are around them: stale selection after undo, wrong tiles after undo/redo of a move, palm handling in the select recogniser, and a zoom jump from the three-finger hold (must-fix 9 to 14).
- **M4i/M4j layers, pages, sidebar**: `movePages`, `deletePages`, `setPageOrder` and the `structureGeneration` bumps are right. One blocking bug: the panels are only wired for the first notebook opened after launch (must-fix 8).

## Must-fix

### Sync and data safety (M5d, M5c, M5b)

1. **The cloud link is never saved, so a notebook can be saved to the cloud in one session only** — `App/Cloud/CloudSession.swift:42-58, 237-252`.
   `attach` decides linked or local from `meta.baseVersion`, but nothing ever writes `baseVersion` or `cloudId` to `meta.json` after a save (only `NotebookDownloader` and the preview seed set them). Result:
   - Local notebook, "Save to cloud", close, reopen: `baseVersion` is nil, so the chip says "Save to cloud" again and edits do not autosave. Tapping it sends `baseVersion 0` with the same id: `insertNew` upserts `v1.xopp` over the good object and the row insert fails on the primary key ("Save failed", shown under the title "Saved on another device").
   - A notebook with a stored `baseVersion` (once downloads exist): the first session saves v4, the file still says 3, the next session's first save sees server 4 ≠ 3 and makes a "(copy)" every time.

   Fix: add `var onLink: ((CloudLink) -> Void)?` to `CloudSyncController`, called at the end of `apply(_:)` (`SyncController.swift:293-309`) whenever `link` changes. In `CloudSession.makeController` set it to write, on `LocalStore.directory.pinned().writer`, `meta.cloudId = link.id`, `meta.baseVersion = link.version`, `meta.unsent = false`. In `attach`, pass `meta.cloudId ?? session.notebookId` as the id (after a conflict copy the cloud id is no longer the folder id) and treat `cloudId != nil && baseVersion >= 1` as linked. Add a test: save, build a new controller from the stored meta, edit, save, expect version 2 and no copy.

2. **The offline queue does not survive an app kill, or even opening another notebook** — `App/Cloud/CloudSession.swift:154-160`, `App/Cloud/PendingSaveStore.swift:19-22`, `App/Session/AppModel.swift:551-564`.
   - `PendingSaveStore.load` has no caller. Nothing is restored at launch or at `attach`.
   - `pending.json` is written only inside `landed`, and at that moment the queue is normally empty (the capture happens 25 s later in `performSave`). So an edit that was saved locally and then killed before the 25 s timer leaves no trace: the cloud is stale and nothing knows it.
   - `present()` replaces a session without calling `CloudSession.shared.leave()` (deep link, New, Import and drop while the editor is open). `attach` then swaps `controller`, and the old one's dirty flag and queue are dropped.
   - `clear(ids:)` uses the link id, which after a conflict copy is not the folder that holds `pending.json`.

   Fix (simpler than restoring byte copies): keep one flag, not a second copy of the file.
   - In `CloudSession.edited`, when the controller is linked, set `meta.unsent = true` once (through the same writer-queue patch as item 1). Clear it in the `onLink` write and when a snapshot is `.saved` with an empty queue.
   - In `attach`, after `attachCloud`, if `meta.unsent == true`: read `doc.xopp` and call `noteEdit(generation:)` then `noteLanded(bytes:generation:)` with the session's current generation, so the normal path uploads it against the stored `baseVersion`.
   - At launch and on reconnect, for each notebook in the space with `unsent == true` that is not open, do the same with a throwaway controller on `SyncEngine.shared.queue`.
   - In `AppModel.present` (line 551), after `old.saveAndWait()` succeeds, `await CloudSession.shared.leave()` before `attach`.
   - Delete `PendingSaveRecord` and `pending.json`, or keep them only for the title and base version. Today they would hold a base64 copy of the whole notebook (133% of its size) beside the file.

3. **A saved notebook has no PDF and one page in the cloud** — `Packages/XoppKit/Sources/XoppSync/SyncController.swift:66-68`, `App/Cloud/CloudSession.swift:170-185`.
   `pageCount`, `pdf` and `pdfName` on the controller are never set by the app, so every row is written with `page_count = 1` and no `pdf_path`. A PDF-backed notebook opens on the web with a missing background.
   Fix: in `CloudSession.landed`, before `noteLanded`, set `controller.pageCount = session.document.pages.count`. In `attach`, when `LocalStore.pdfURL(id:)` exists and the link has no `pdfPath`, load the PDF bytes on the sync queue and set `controller.pdf` and `controller.pdfName` (the name from `AppModel.pdfReference`). Clear `controller.pdf` once `link.pdfPath` is set. Persist `pdfPath` with the link in item 1.

4. **A notebook deleted on another device makes a new cloud notebook on every autosave** — `Packages/XoppKit/Sources/XoppSync/SavePlanner.swift:161-168`, `SyncController.swift:296`.
   When `getNotebook` returns nil with `baseVersion >= 1`, the save inserts under a new id and returns `.saved` with no `previousId`. `apply` then finds neither id relevant and keeps the old link, so the next save repeats the insert. The web has the same gap (`sync.ts:115-121`); fix it here and port it back.
   Fix: return `SaveOutcome(status: .saved, notebook: notebook, previousId: id)` on that path. Add a test: delete the row in `InMemoryStore`, save twice, expect one new notebook and version 2.

5. **A local-only notebook's cover is uploaded without the user asking** — `App/Cloud/CloudSession.swift:90-95, 124-146`.
   `leave()` calls `uploadCover` for any open notebook when someone is signed in. For a notebook that was never saved to the cloud this uploads page 1 as `owner/<id>/thumb.png` and patches a row that does not exist. The plan says a local file is not uploaded on its own.
   Fix: `guard linked` at the top of `uploadCover`. Also call it after `session.scheduleCover(force: true)` has written the file (`AppModel.swift:364-365` uploads the old cover first), and on the first successful save, which is the only time the plan's "first" reason applies.

6. **The library is not connected to the cloud, and the progress table says it is** — `App/Library/LibraryStore.swift:92-148, 166-190`, `App/Cloud/NotebookDownloader.swift`.
   Notebooks come from `LocalStore.list()`, folders from a local `folders.json`. Star, move, trash, restore, delete and new folder change local files only. A notebook that exists only in the cloud cannot be seen or opened, and `xournal://notebook/<uuid>` for it shows "Couldn't open the notebook". Trash is never purged after 30 days.
   Fix: either wire it or record it. To wire it: `LibraryStore.reload` merges `directory.list()` / `listFolders()` (on `SyncEngine.shared.queue`) with local metas by `cloudId`; each action calls `patchMeta` / `createFolder` / `remove` and falls back to a local patch plus `unsent` when offline; opening a row that is not on disk goes through `NotebookDownloader.download` with the "Downloading…" progress. Until then change the M5c and M5d rows in `PROGRESS.md` to "local half done, cloud list/open/patch not wired" and remove the iPad checks that need it.
   Before `NotebookDownloader.enforceCap` gets a caller, fix it: `idsToEvict` (`SyncController.swift:335-355`) picks by age only, so it would delete local-only notebooks and ones with unsent edits. Build the entries only from metas with `cloudId != nil && unsent != true`.

7. **Deep links and account switches can show or open the wrong account's rows** — `App/RootView.swift:21-28`, `App/Library/LibraryScreen.swift:44`, `App/Session/AppModel.swift:73-86, 355-359`.
   - The library reloads only when `model.notebooks.count` changes. Sign out of an account with 5 notebooks into a local space with 5 and the screen keeps the signed-out account's titles and folders.
   - `LibraryStore.folderId`, `selection` and `query` are kept across the switch.
   - A deep link on cold launch runs before `applyAccount`'s task has switched the space, so it reads the Local space, fails, and (if an editor was open) has already closed it without a cloud flush.

   Fix: give `AppModel` a `libraryEpoch` that `applyAccount` bumps after `useAccount`; `LibraryScreen` reloads on `.onChange(of: model.libraryEpoch)` and `LibraryStore` gets `resetForAccount()` (browse, no folder, no query, no selection). In `onOpenURL`, store the id in `model.pendingLink` and open it at the end of `applyAccount` (or at once when the space already matches and access is not `.checking`). `openNotebook` should return early when `session?.notebookId == id`, and should not set `route = .editor` until `openExisting` has the file.

### Structure, undo and tiles (M4e, M4i, M4j)

8. **Layers, page actions and the sidebar work only in the first notebook opened after launch** — `App/Tools/CanvasStructure.swift:11-13`.
   `wireStructureChrome` runs only when the static `FileMenu.pageHandler` is nil. After the first editor is closed the static still holds a closure whose `self` is gone, so the next `CanvasViewController` never wires its `layerPanel`, `pageSidebar` or the Pages button, and File > Layers / Pages do nothing. Each UI test launches fresh, which is why they pass.
   Fix: replace the check with a per-controller flag (`private var structureWired = false` on `CanvasViewController`; `if !structureWired { structureWired = true; wireStructureChrome() }`). Add a UI test that opens a notebook, goes back to the library, opens a second one and adds a layer.

9. **Undo and redo leave the selection pointing at other elements** — `App/Canvas/CanvasInk.swift` `performUndo` / `performRedo` (436, 460), `App/Tools/CanvasStructure.swift:246`.
   A `Selection` is a page index, a layer index and element indexes. Nothing clears it when the model changes underneath. Erase stroke 0, select the stroke now at index 1, two-finger tap to undo: index 1 is a different stroke, the box is drawn in the old place, and Delete removes the wrong ink. The same happens after page insert/delete/move and layer add/delete/move. The web clears it (`useMarkup.ts:1037, 1055`).
   Fix: call `selection?.clear()` at the top of `performUndo` and `performRedo`, and in `commitStructure` before the step is pushed. In the same three places clear `pageSidebar.selected` (stale page indexes there delete the wrong pages).

10. **Undo or redo of a move, resize, rotate, recolour, paste or duplicate paints the wrong tiles** — `App/Canvas/CommitCoordinator.swift:117-128`, `CanvasInk.swift` `performUndo` 441-453, `performRedo` 465-489, `refreshTiles`.
    The fast path was written for "one stroke was appended". `strokes(in:)` returns the `inserted` strokes of any edit, including a selection edit that also has `removed`.
    - Undo of a move: only the tiles under the new position are redrawn; `stampRevision` marks every other tile current, so the ink does not come back at its old position when that is a different tile.
    - Redo of a move: the stroke is appended on top at the new position and the old-position tiles are stamped current, so the ink shows in both places.
    - Several strokes in one step: the first `refreshTiles` stamps the tiles the second stroke crosses; if the second crosses more than four they are never redrawn.
    - Redo with no strokes (delete, text, image) discards the page list from `coordinator.redo()`.

    Fix: in `strokes(in:)` return `[]` unless the step is exactly one edit with `removed.isEmpty` and one inserted stroke. In `performRedo` keep `let pages = coordinator.redo()` and, when `strokes.isEmpty`, `for page in pages { invalidatePageTiles(page) }` (as `performUndo` already does). Add a UI test that moves a stroke by 300 pt at zoom 2, undoes, and checks pixels at both positions.

11. **The selection sprite has no size cap** — `App/Canvas/SelectionController.swift:359-398`.
    The sprite is rendered at `tilePixelScale` over the whole selection box, on the main thread. Select-all on an A4 page at 4x zoom on a 2x screen is 4760 × 6736 px, about 128 MB for one bitmap, and more at higher zoom. On a 16 GB Mac simulator that is a hitch; on an iPad it can end the app with a 2 s window of unsaved ink.
    Fix: `let area = (region.maxX - region.minX) * (region.maxY - region.minY)`; `let scale = min(max(1, canvas.scrollView.tilePixelScale), (8_000_000 / max(area, 1)).squareRoot())`. The sprite is only shown while moving, so 8 MP is enough.

### Gestures (M4e, M4f)

12. **A resting palm stops the select tool, and a palm that lands mid-drag cancels it** — `App/Canvas/SelectionController.swift:706-718, 751-757`.
    - A palm-sized first touch sets `.failed`. A failed recogniser gets no more touches until every finger lifts, so the Pencil cannot select while the palm rests.
    - Any second touch while one is tracked calls `failAndUnlock`, so a palm landing during a Pencil drag throws the move away.
    - `failAndUnlock` sets `.failed` after `.began`, which is not a legal transition.
    - A finger goes to `.began` on touch-down. That makes the scroll view's pan fail for the whole sequence, so a two-finger scroll in the select tool only moves once the pinch recogniser starts.

    Fix, modelled on `StrokeGestureRecognizer`:
    ```swift
    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent) {
        for touch in touches {
            let palm = touch.type == .direct && (touch.majorRadius * 2 >= palmSize || rejects?(touch) == true)
            if palm || accepts?(touch) == false { ignore(touch, for: event); continue }
            if let current = tracked {
                if current.type == .pencil { ignore(touch, for: event); continue }   // pen wins over fingers
                if touch.type == .pencil { controller?.pointerUp(cancel: true); track(touch); continue }
                cancelTracking(); return                                             // second finger: pinch/scroll
            }
            track(touch)        // pencil: .began now; finger: stay .possible until 8 pt or 150 ms
        }
    }
    ```
    `cancelTracking` sets `.cancelled` when the state is `.began`/`.changed` and `.failed` otherwise. Wire `rejects` to `palm.shouldReject` so the 1 s pen-quiet rule applies as it does on the web (`Viewer.tsx:2151-2159`).

13. **Three palm contacts sliding along a line can undo or redo while writing** — `App/Canvas/MultiTouchCommandRecognizer.swift:97-115, 152-176`.
    `blocked` is set from `penIsDown()` only when the first finger lands, and from contact size. The three-finger pinch and swipe commands never look at `lastPenAt`. A hand that rests with three small contacts between words and slides 70 pt gives `dx > 70`, which is an undo. The web never tracks a touch that lands while the pen is down or inside the pen-quiet window.
    Fix: in `accept`, case `.began` and `.moved`: `if penIsDown() { blocked = true }`, and in `.began` also `if rejectTouch(width: sample.major * 2, height: sample.major * 2, time: sample.time, lastPenAt: lastPenAt()) { blocked = true }`. Add classifier tests: fingers down, pen down and up, fingers swipe 80 pt, expect nil; fingers down 500 ms after pen-up, swipe, expect nil.

14. **The three-finger zoom hold can snap the page to an old zoom** — `App/Canvas/CanvasInk.swift` `holdZoomForThreeFingers` (1320).
    Both branches return early when `penDown`, without clearing `zoomBeforeThree`. If the hold starts with the pen up and ends with it down, the saved zoom stays. A later hold that starts with the pen down (so nothing new is saved) and ends with it up then calls `setZoomScale` with that stale value. Palm contacts count as fingers here, so this happens during ordinary writing. The hold also leaves the pan recogniser on, so a three-finger swipe scrolls the page while it undoes, and the restore puts back the zoom but not the offset.
    Fix:
    ```swift
    func holdZoomForThreeFingers(_ down: Bool) {
        if down {
            guard !penDown else { threeHold = nil; return }
            threeHold = (scrollView.zoomScale, scrollView.contentOffset)
            scrollView.pinchGestureRecognizer?.isEnabled = false
            scrollView.panGestureRecognizer.isEnabled = false
        } else {
            guard let hold = threeHold else { return }
            threeHold = nil
            guard !penDown else { return }          // setPenDown(false) re-enables both
            scrollView.pinchGestureRecognizer?.isEnabled = true
            scrollView.panGestureRecognizer.isEnabled = true
            scrollView.performWithoutEvents {
                scrollView.setZoomScale(hold.zoom, animated: false)
                scrollView.setContentOffset(hold.offset, animated: false)
            }
        }
    }
    ```

### Smaller, but destructive or seen on first use

15. **"Delete forever" has no confirmation** — `App/Library/LibraryScreen.swift:199-202`, `App/Library/NotebookCard.swift:59`.
    One tap removes the folder from disk. For a "not in cloud" notebook that is the only copy. Fix: a `.confirmationDialog("Delete “title” forever?")` with a destructive button before `store.deleteForever`.

16. **The layer panel acts on whichever page is centred now, not the page it shows** — `App/Tools/CanvasStructure.swift:109-162`.
    Every handler reads `currentPageIndex` when tapped, and the panel is not refreshed on scroll. Open the panel on page 2, scroll to page 5, tap "Delete layer 2": page 5 loses a layer. Fix: store `layerPanel.pageIndex` in `reload`, pass it through every callback, and call `refreshStructureChrome()` when `scrollView.pageNearestCenter` changes.

17. **Inserted photos can be sideways and very large** — `App/Tools/ImageInsertController.swift:105-122`.
    `pngData()` and `cgImage` ignore `imageOrientation`, so a portrait camera photo is stored rotated. A 12 MP photo becomes a 25 to 40 MB PNG (base64 adds a third), which pushes a notebook toward the 100 MB cloud limit, after which every save fails. Fix: draw through `UIGraphicsImageRenderer` (`format.scale = 1`) at a size capped to 2400 px on the long edge, take `pngData()` and the pixel size from that result, for Photos, Files and paste.

## Should-fix

### Sync

18. `CloudSession.apply` (`CloudSession.swift:237-252`) runs on every edit and calls `clearPending` or `setExcludedFromBackup` on the main thread each time. Do the file work only when `unsaved` or `phase` changes. Tag each snapshot with its controller and drop it when `controller !== self.controller`, so a late save of the previous notebook does not repaint the chip of the current one.
19. After a save error `performSave` (`SyncController.swift:232-236`) keeps the item and never retries until the next edit or reconnect. Schedule one retry with `backoffDelay`. `RootView.swift:97` shows every notice under "Saved on another device"; use "Couldn't save to the cloud" when the notice is an error.
20. After a conflict copy `unsaved` stays true (`SyncController.swift:238-240`), so the chip reads "Unsaved" although the copy is saved. Set `unsaved = false` and `savedAtMs` there too.
21. `DocumentSession` pins the space when it is created, but `openExisting` reads with the unpinned `LocalStore.directory` on a background queue and `applyAccount` does not bump `openToken`. An account switch during an open can pin a notebook from A into B. Bump `openToken` in `applyAccount`, pin once at the start of `openExisting`, and pass that directory into the session.
22. `leave()` waits for the upload with nothing on screen (`AppModel.swift:362-365`). A large notebook or a 60 s timeout looks like a dead Library button. Show "Saving to the cloud…" and stop waiting after about 10 s (the upload continues; item 2 keeps it safe).
23. `scenePhase == .inactive` triggers a cloud upload (`RootView.swift:33`). Control Centre and the app switcher both do that. Save locally on `.inactive`, upload on `.background`.
24. `LibraryStore.update` (`LibraryStore.swift:160-164`) reads and writes `meta.json` on the main thread while the session's `updateListing` does the same on the writer queue. Put every meta read-modify-write on `directory.writer` (a `patchMeta(id:_:)` helper), including the new link write in item 1.
25. The library top bar shows the cloud chip of the last notebook that was open (`LibraryScreen.swift:90`). Tapping "Save to cloud" there uploads that notebook. Hide the chip in the library, or clear `controller` in `leave()` after the flush.
26. Sign-out does not flush the open notebook first. With item 2 it uploads at the next sign-in; a flush before `signOut` is better.
27. The upload path `owner/id/v<next>.xopp` is written with upsert before the versioned row update. Two devices that both read version 3 inside the same second can overwrite each other's `v4.xopp`. The web has the same window. A random suffix in the object name (`v4-<8 hex>.xopp`) closes it on both.
28. `lastOpenedAt` is never written on open, so Recents does not change. Set it in `AppModel.present`.

### Selection, clipboard, history

29. The action bar and handles are placed once (`SelectionController.swift:555-595`). Scrolling or zooming with a selection leaves the bar in the old place and the handles at the old zoom. Cache the union box in `setSelection` and call a cheap `viewportChanged()` from `scrollViewDidScroll` / `scrollViewDidZoom`.
30. `finishEdit` (`SelectionController.swift:499-510`) redraws every tile of the page on the main thread after each action. Redraw only tiles that intersect the old and new boxes and stamp the rest.
31. A tile job already queued at lift time has the same revision and can paint the selection back under the sprite. Cancel that page's jobs in `lift`.
32. Paste with a tool other than select (three-finger pinch, Cmd+V, image insert) sets a selection while the recogniser is off, so the bar shows over the pen tool. Switch to the select tool on paste, as the web does, or do not set the selection.
33. `ClipboardService` (`ClipboardService.swift:13-45`): a copy made in the app always wins over a newer copy from another app, and after changing notebooks the paste falls back to the app's own low-quality black PNG of the strokes. Store `UIPasteboard.general.changeCount` at `store`; on paste, if it changed, use the system image; if the in-app board is empty and the pasteboard has `elementType`, parse that XML instead of the PNG.
34. `commitStructure` pushes straight into `coordinator.history` (`CanvasStructure.swift:247-249`), so `publishedUndo` in `CommitCoordinator` goes stale and the Undo button can stay enabled after the last structural undo. Add `coordinator.pushStructure(_:pages:)` that calls `publishHistory()` and `onEdit`.
35. `pointerUp` with kind "resize" or "rotate" and no drag re-picks under the handle (`SelectionController.swift:232-235`), which can drop the selection on a tap. Keep the selection.

### Sidebar and library speed

36. The canvas `sync` cancels every raster job it did not ask for (`CanvasViewController.swift:305`), including sidebar thumbnails. With the sidebar open, a stroke or a scroll leaves cells blank until they scroll off and on. Have `PageSidebar` expose the page indexes of its visible cells and add their preview ids to `keep`. Also drop the request in `didEndDisplaying`, so a fling through 300 pages does not queue 300 renders and push the canvas's own previews out of the 120-entry store.
37. Sidebar drag (`PageSidebar.swift:154-180`) has no auto-scroll and no drop marker, so a page can only move within the four or so cells on screen. Use `beginInteractiveMovementForItem` or the collection view drag delegate. The multi-page drop uses "before the target" while the single-page drop uses "after when moving down" (`CanvasStructure.swift:188-199`); make them the same.
38. `CoverLoader` (`CoverLoader.swift:13-14`) reads and decodes the PNG inside `body` on the main thread, again on every search keystroke. Load through an `NSCache` keyed by id and file date, off the main thread, downsampled with ImageIO to the card size.
39. `LibraryStore.reload` re-reads every `meta.json` on the main thread after each star, move or trash. Patch the one row in memory and reload in the background.

### Library parity

40. Missing against the plan's M5c rows and the web: sort control (the `sort` property has no UI), rename and duplicate on a notebook, folder rename/delete/colour, drag a notebook onto a folder, bulk actions in select mode (Select only toggles rows), the 30-day trash purge, and a trashed notebook still opens on tap.
41. Text labels stand in for icons in the layer panel, sidebar header, action bar and the library bar ("Show sidebar", "List view"). Fine for now; list it with the toolbar look pass.

## Checked, no action

| Area | Result |
| --- | --- |
| Upload bytes | `captureIfDirty` uploads `landed.bytes` only when its generation equals the generation read before the capture or the current one. An edit during capture leaves `dirty` set. Matches `useCloud.ts:278-285`. |
| Base version in the queue | `enqueueSave` keeps the first item's `baseVersion`; `settleQueue` rebases later items on the acknowledged version. Same as `queue.ts` and `sync.ts:166-181`. |
| Conflict copy | Owner mismatch, version mismatch and a lost `updateIfVersion` all insert "Title (copy)" and leave the original row alone. |
| RLS exposure after an account switch | A controller keeps its `ownerId`; with another user's token the storage path and the row insert are refused, so nothing lands in the wrong account. The edits stay local (item 2 uploads them later). |
| `LocalDirectory.pinned()`, local-scope sign-out, `nextWhileProbing`, the `bridge` queue and its preconditions | Correct. |
| `notebookDeepLink` | Scheme, host, UUID and `isSafeId` are all checked; the auth callback is not matched. |
| `movePages`, `deletePages`, `duplicatePages`, `setPageOrder` | One undo step each, `structureGeneration` bumps on apply, undo and redo, at least one page stays. `performUndo` / `performRedo` flush the page-index caches when it changed. |
| Undo during a selection drag | `lockPage` sets `penDown`, and both `performUndo` and `performRedo` return while it is set. |
| Two-finger tap versus pinch and scroll | The command recogniser stays `.possible` and recognises with everything; `isTap` rejects moved or long touches. |
| Cross-page drag | One history step with both edits; both pages are redrawn. |
