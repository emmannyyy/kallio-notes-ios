# M3a review + M2b fix check (Fable, read-only, bc55b3a) — apply at the start of the next milestone

Read from the diff `dc7bb0b..bc55b3a` and the web sources (`render/pdf.ts`, `render/detail.ts`, `render/assets.ts`, `cloud/openDocument.ts`, `edit/structure.ts`). The package and the app were not built or run (another agent was using the repo). Two findings were checked with small standalone Core Graphics scripts outside the repo; those are marked "measured". Everything else is from reading the code. Line numbers are at `bc55b3a`.

Verdict: the lookup order, the caps, the region geometry and the M2b fixes are right. But on a real iPad every PDF page will draw small and centred (must-fix 1), and the first "New from PDF" after launch will lay out at the wrong zoom (must-fix 2). The unit tests cannot see either. The memory number in PROGRESS.md does not measure what the acceptance line asks for (must-fix 6). Do not start the iPad check until 1–5 are in.

## Must-fix

1. **PDF pages are never scaled up** — `Packages/XoppKit/Sources/XoppRender/Pdf/PdfBackdropRenderer.swift:162`.
   `CGPDFPage.getDrawingTransform(_:rect:rotate:preserveAspectRatio:)` only shrinks a page to fit `rect`. When `rect` is larger than the crop box it leaves the page at 1 pt = 1 px and centres it. Measured on a 100 × 60 pt page: at scale 2 the transform is `(1, 0, 0, 1, 50, 30)`, the corners of the bitmap are white and only the middle holds the page; same at scale 3 and for a rotated page. Tiles on an iPad run at about 2.7 px/pt, so every PDF tile shows a page at about 37 % size in the middle of white. The 320 px preview (scale 0.54) is correct, which makes it look fine until the tiles land.
   Why the tests pass: every render test uses `zoom: 1` except the region test, and that one compares two renders that are wrong in the same way.
   Fix (measured correct at scales 0.5, 1, 2.7, 3, rotations 0/90/180/270, and with a crop box): ask for the transform at the page's own size, where no scaling is needed, and do the scaling yourself. Replace lines 162–163 with:
   ```swift
   let size = handle.pageSizes[pageIndex]
   guard size.width > 0, size.height > 0 else { return nil }
   context.translateBy(x: dest.minX, y: dest.minY)
   context.scaleBy(x: dest.width / CGFloat(size.width), y: dest.height / CGFloat(size.height))
   context.concatenate(page.getDrawingTransform(
       .cropBox,
       rect: CGRect(x: 0, y: 0, width: size.width, height: size.height),
       rotate: 0,
       preserveAspectRatio: true
   ))
   context.drawPDFPage(page)
   ```
   Tests to add in `PdfRenderTests.swift`: a page with a red square in the top-left corner and a green one in the bottom-right, rendered with `renderPage` at zoom 2.7; assert pixel (2, 2) is red and pixel (w − 3, h − 3) is green. Repeat with `/Rotate 90` (red lands top-right) and with a crop box at zoom 3. Change `testRegionMatchesTheCropOfAFullRender` to also check one absolute pixel of the region.

2. **Loading a second document sizes the content view while it is zoomed** — `App/Canvas/DocumentScrollView.swift:47-61`, reached from `CanvasViewController.swift:364-379` (`install`).
   After the first layout `zoomScale` is the fit zoom (about 1.4 on an iPad), so `contentView` carries a scale transform. `load` then sets `contentView.frame`, which UIKit turns into `bounds = frame / zoom`. The page views are placed in zoom-1 coordinates and stick out of those bounds, `fitWidth` (`:66`) reads the shrunken `contentView.bounds.width` and picks a zoom about 1.4× too large, and the scroll offset of the old document is kept. Every "New from PDF" and every `-xwOpenLast` restore goes through this, because both install after the first layout. The UI test only reads the page indicator, so it passes.
   Fix: put the scroll view back to zoom 1 and the top before sizing. At the start of `load`:
   ```swift
   applyingFit = true
   minimumZoomScale = min(minimumZoomScale, 1)
   maximumZoomScale = max(maximumZoomScale, 1)
   setZoomScale(1, animated: false)
   contentInset.left = 0
   contentInset.right = 0
   contentOffset = .zero
   applyingFit = false
   ```
   Add to the UI test: after "New from PDF", `zoom` in the debug payload equals the fit zoom (viewport width / page width within 1 %), and `page` is 1.

3. **"Pick its PDF" leaves the white tiles on screen** — `App/Canvas/CanvasViewController.swift:492-502`.
   The tiles drawn while the PDF was missing are keyed by page, cell, scale and revision. None of those change when the PDF is attached, so `syncTiles` (`:153`) sees a current image and skips them. The previews are re-rendered but sit under the opaque white tiles. The PDF only appears after a zoom change or after the page has been scrolled two pages away.
   Fix: in the `DispatchQueue.main.async` block of `attachPDF`, before `self.sync(.settled)`:
   ```swift
   for pageView in self.scrollView.pageViews {
       pageView.releaseTiles()
       pageView.setPreview(nil)
   }
   ```

4. **`pdfDocument` is written on the main thread and read on the raster queue; a late job can store the old PDF's page into the new document's cache** — `App/Canvas/PageRasterizer.swift:35, 172, 197`; `CanvasViewController.swift:367-369, 494-497`.
   `var pdfDocument: PdfDocumentHandle?` has no lock. A strong reference read during a write is undefined behaviour in Swift and can crash on release. Separately, `install` calls `backdrops.removeAll()` and `cancelAll()`, but a job already inside `pdfPaint` keeps going and calls `backdrops.store` afterwards. The tile is discarded by its token, the backdrop is not, so page N of the new document can show page N of the old PDF at that scale. It gets worse because `NotebookStore.importPDF` reuses the path `background.pdf`: when the old handle reopens (every 40 renders) it opens the new file.
   Fix:
   - Read the handle on the main thread and pass it down. In `renderTile` and `renderPreview`, before `enqueue`: `let handle = pdfDocument; let epoch = backdrops.epoch`. Give `pdfPaint` `handle:` and `epoch:` parameters and delete line 172's read.
   - `BackdropStore`: add `private(set) var epoch = 0` (read under the lock), bump it in `removeAll()`, and make `store(page:scaleKey:image:epoch:)` return without storing when `epoch != self.epoch`.

5. **The 96 MB budget is never applied, and old zoom levels pile up** — `App/Session/BackdropStore.swift:30-38, 49-60`; `CanvasViewController.swift:93, 108`.
   `sync` releases every unmounted page's backdrops and pins every mounted page (visible ± 1). So the store only ever holds pinned entries and `BackdropBudget.evictions` has nothing it may drop. Pinning is by page, not by scale: each time a pinch settles at a new zoom, another whole-page bitmap (16–32 MB on an iPad) is stored for the same page and stays until that page is two pages away. Five pinches on one page is up to 160 MB. With four mounted pages at the cap that is 128 MB with no pinch at all. The plan says "pinning while visible" and the web pins only what a frame is painting from (`pdf.ts:73-84`).
   Fix:
   - One full bitmap per page. In `store`, remove this page's other entries before inserting. In `image(page:scaleKey:)`, fall back to any entry of the page whose `scaleKey` is larger than the one asked for (the `.page` placement stretches it anyway). This also lets the 320 px preview reuse the full backdrop instead of rendering and storing its own after every stroke.
   - Pin only pages that intersect the viewport: `CanvasViewController.swift:108` → `setPinnedPages(Set(mounted.filter { scrollView.pageIntersectsViewport($0) }))`, and delete the `release(page:)` call at `:93` so the least-recently-used budget decides about off-screen pages.
   - Unit test on `BackdropStore` (move it into `XoppRender` or test it through a small protocol): store five scales for one pinned page, expect one entry; store 6 pages of 32 MB with 2 pinned, expect total ≤ 96 MB and both pinned pages present.

6. **The scanned-PDF memory test does not measure the acceptance case** — `Packages/XoppKit/Tests/XoppRenderTests/PdfRenderTests.swift:221-249`.
   The pages are rendered (the centre pixel check proves the image was decoded), so 1.9 MB is not from lazy decoding. It is low for four other reasons:
   - `zoom: 1` gives a 596 × 842 bitmap (2 MB). An iPad asks for 4–8 M px (16–32 MB), and Core Graphics can decode a JPEG at reduced size for a small target.
   - All 20 pages draw the same image object. The growth that the 40-render reopen exists for is one cached decode per distinct page image, and it cannot happen here.
   - The footprint is read after each render has returned and its context is freed, so a transient peak is never seen.
   - With must-fix 1 fixed the same test at a real scale will also exercise the upscale path.
   Fix: build 20 different JPEGs (for example a gradient plus a page-numbered block, quality 0.6) before taking `start`; render each page at `capBitmapScale(2.75, …)`; read `phys_footprint` from a sampler thread every 2 ms for the whole loop and use its maximum; keep the 150 MB limit. Add a second assertion that the footprint after the loop (handle still alive) is within 40 MB of `start`, and print `handle.reopenCount`. If that second number fails, the reopen is not freeing Core Graphics' cache and the handle needs a different flush (see later note 1).

## Should-fix

7. **A PDF that fails to open hides the whole saved notebook** — `CanvasViewController.swift:386-401`. `try PdfDocumentHandle(url:)` throws into the `catch`, which only hides the overlay. The `.xopp` was read fine. Fix: `let handle = loaded.pdfURL.flatMap { try? PdfDocumentHandle(url: $0) }`, then the existing missing-name path shows the banner.

8. **"New from PDF" destroys the current PDF before the new one is known to be good** — `App/Session/NotebookStore.swift:15-23`, `CanvasViewController.swift:446-454`. `importPDF` deletes `background.pdf`, then copies. If the copy fails, or the new file is encrypted or damaged, the old notebook's `doc.xopp` is left pointing at a missing or wrong PDF. Fix: copy to `incoming.pdf`, open it with `CGPDFDocument` and require `numberOfPages > 0`, then `FileManager.replaceItemAt(pdfURL, withItemAt: incoming)`. Show an alert on failure instead of only hiding the overlay (`:452, :470, :481, :504`).

9. **The file copy runs on the main thread, from a URL that may still be in iCloud** — `CanvasViewController.swift:424, 446-450, 475-479`. A 100 MB scanned PDF blocks the UI for the copy, and a file that is not downloaded can fail or stall. Fix: `UIDocumentPickerViewController(forOpeningContentTypes: [.pdf], asCopy: true)`. The system hands over a local copy, no security scope is needed, and `importPDF` can move to the background block with the rest. Keep `startAccessingSecurityScopedResource` only if `asCopy` is not used, and then hold the scope until the copy is done.

10. **Deep zoom draws the whole PDF page once per tile and counts each as a render** — `PageRasterizer.swift:176-187`, `PdfDocumentHandle.swift:74-77`. A 12.9" iPad shows about 24 tiles plus a margin ring of about 24. Each calls `drawPDFPage` on the full page with a clip, and the handle reopens about once per screenful, which throws away the decoded scan each time. On a scanned script at 400 % this is likely seconds to sharpen. The web renders one region for the visible part plus a margin (`detail.ts:129-190`) and holds the parsed page (`pdf.ts:257`).
    Fix: when `usesRegionRender` is true, render one region per page per settle (visible rect plus one tile of margin, snapped to the tile grid, under the 8 M px cap), keep it in `BackdropStore` under a key that carries the region, and paint tiles from it with a new placement `.region(CGRect)`. If that is too much for now, at least count renders of the same page as one in `withPage` (reopen only when `rendersSinceOpen >= 40` and the page index differs from the last one).

11. **Flinging a scanned PDF will likely show white pages** — `CanvasViewController.swift:97-101`, `PageRasterizer.swift:194`. Tile jobs for the visible page start a full-scale backdrop render (up to 8 M px, cannot be cancelled once inside `drawPDFPage`). On the one serial queue that sits in front of the preview of the next page. Fix: in `sync`, when the event is `.scroll` and `scrollView.isDecelerating || scrollView.isDragging`, request previews only for PDF pages and leave tiles to the next `.settled`, or stop when the page speed drops (check `abs(velocity)` below about one viewport per second). Confirm on the iPad before and after.

12. **The saved notebook is only reopened with `-xwOpenLast`** — `CanvasViewController.swift:49`. A normal launch on the iPad shows the lined test document, so "relaunch, still there" cannot be checked by hand. Fix: restore whenever `NotebookStore.xoppURL` exists, unless `-xwUITest` is set without `-xwOpenLast`.

13. **`tokens` still never shrinks** (M1c review item 3, still open) — `PageRasterizer.swift:57-58, 87-89, 96-98`. With a 300-page PDF every tile id ever asked for stays in the dictionary and `cancel(idsNotIn:)` walks all of them on every scroll event. Apply the M1c fix now: take tokens from `sequence` and remove non-kept ids in `cancel`/`cancelAll`.

14. **`verifiesCache` defaults to on in every debug build** — `Packages/XoppKit/Sources/XoppCore/Format/XoppWriter.swift:25, 63-70`. The app's Debug configuration then serialises every page twice on each save, which hides the page cache's benefit during iPad checks. Fix: default `false`; set it to `true` in the test target (a shared `setUp` helper), keep it off in `WritePerfTests`.

15. **Nothing checks that a picked PDF fits the notebook** — `CanvasViewController.swift:487-502`. Any PDF is accepted. Fix: after opening, if the largest `pageno` among the document's PDF backgrounds is greater than `handle.pageCount`, keep the banner and say "That PDF has N pages, this notebook needs M".

16. **The backdrop bitmap carries an alpha channel it does not need** — `PdfBackdropRenderer.swift:155`. The page is filled white first. Use `CGImageAlphaInfo.noneSkipLast` so later draws of the backdrop into tiles skip blending.

## Checked and fine

- **Thread use of `CGPDFDocument`**: every page lookup, crop-box read and draw runs inside `queue.sync` on the handle's own queue (`PdfDocumentHandle.swift:35-51, 67-81`), inside an autorelease pool. The handle is never used from the main thread after init. The only race is the app-side variable in must-fix 4.
- **Crop boxes up front**: measured 0.4 ms to read 300 crop boxes after a 2 ms open (synthetic file, Mac). Even 20× slower on an iPad with a real exam PDF is not noticeable. The deviation from the web is fine. The slow parts of opening are the main-thread copy (should-fix 9) and nothing else.
- **Pixel caps**: `maxSide` 4096, `maxPixels` 8,000,000, `capBitmapScale` and `canvasIsDrawable` match `render/canvasLimits.ts`, including the shrink loop for the rounded-up bitmap. `sizeTolerance` 0.5 matches `detail.ts`.
- **Region geometry**: the y flip in `renderRegion` (`:127-132`) is right, tile pixel sizes match the tile bitmap (`CanvasViewController.swift:214-215`), and `.tile` placement draws pixel for pixel (`PageRenderer.swift:88-96`). Once must-fix 1 is in, region and full renders agree and both are correct. A size mismatch falls back to the stretched page as the plan says.
- **Lookup order** (`PdfLookup.swift`): same as `lookupAsset` (attach sidecar by stored name, then by basename, then exact, then basename), `findDocumentPdf` (first PDF page that names a file decides) and `openXoppBytes` (provided bytes win, name falls back to the stored name, then `background.pdf`). `fileURL(beside:)` is a sensible on-disk form. The app does not call any of it yet apart from `missingName`; that is expected until M2c opens arbitrary files.
- **`documentFromPdf`**: comparing after replacing `creator` is fine; plan 4.3 says the creator differs.
- **Cancellation**: jobs for pages that leave the mounted set are dropped and in-flight ones are ignored by token. A late backdrop for an unmounted page is the only leftover, and must-fix 5's budget handles it.
- **UI code read for crashes**: no force unwraps on user paths, index guards before `pageViews[page]`, progress callbacks reach the main queue in order before `install`, overlay is brought to front. `PdfDocumentHandle.init` uses `queue` before the other properties are set, which is legal because `queue` is already initialised.

## M2b fixes: verdict

All landed and are correct.

- Page cache: the entry holds the `Page`, a hit needs the same object and revision, and dead pages are pruned after each save (`XoppWriter.swift:3-9, 51-52, 60-78`). `testReplacedPageIsNotServedFromTheCache` covers the reuse case.
- `ensureTopLayer` bumps the revision. `width`, `height`, `background` are `private(set)` and change through `setSize`/`setBackground`; `revision` is `internal(set)` with `touch()`.
- `carryPdfFilename` matches `structure.ts:211-232` attribute for attribute and bumps the edited page. Nothing calls it yet; the structure operations in M4i must pass `previous`.
- `xml()` reserves the last size. The clean-run escape (`XmlSerializer.swift`) keeps the old rules (text: `& < >`; attributes add `" \n \r`).
- `ModelSignature` reads payloads through `copiedCharacters()` and does not store them back.
- Still open, as PROGRESS.md says: the document `generation` counter, the main-thread/gzip split, the extra web goldens, the fileversion-4 text and image dump. One new item: should-fix 14.
- Not part of this diff: M2d review must-fix 1 (the app passes no `ImageCache` or assets, `PageRasterizer.swift:117, 144`) is still open at `bc55b3a`.

## Later notes

1. If the reworked memory test shows the reopen does not free memory, try releasing the document and opening a new one from a fresh `CGDataProvider(url:)`, and check in Instruments (Allocations, "CG raster data" and "ImageIO") on the iPad with a real scanned script. This is the one claim in the plan that only a device can settle.
2. Encrypted PDFs: `CGPDFDocument` opens them locked. Check `isUnlocked || unlockWithPassword("")` in `PdfDocumentHandle.init` and return a separate error so the app can say "This PDF is password protected".
3. `BackdropStore` keys by model page index. Once pages can be moved or deleted (M4i), key by PDF page index so a reorder does not show the wrong backdrop.
4. `sync` walks every page view on every scroll event (`CanvasViewController.swift:90`). Fine at 100 pages; at 300+ compute the mounted range from `placements` with a binary search and touch only pages that enter or leave it.
5. `PdfDocumentHandle.reopenCount` is read without the queue. Test-only today; read it through `queue.sync` if the app ever shows it.
6. iPad check list for M3a after the fixes: 100+ page exam PDF opens with the first page sharp within about a second; fling to the end and back (white pages, memory gauge); pinch five times on one page and watch memory stay flat (must-fix 5); 400 % on small print on a vector page and on a scan, time to sharp (should-fix 10); New from PDF twice in a row, second file shows its own pages (must-fix 4); delete `background.pdf` from the container, relaunch, banner shows, pick the PDF, pages appear without touching the zoom (must-fix 3).
