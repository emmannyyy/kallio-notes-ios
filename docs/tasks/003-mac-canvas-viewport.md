# 003 — Mac canvas: tiled pages, lazy mounting, zoom and scroll, benchmark (open + scroll)

Phase 9, Lead M. **Hard card (rendering performance): Sonnet 5.5.** Needs card 002 merged (`KallioMac` target,
`NotebookDocument`, `EditorViewController.canvasContainer`) and PR #123 (`KallioEditor`: `PageRasterizer`,
`TileLayerController`, `PagePreviewStore`, `PerfCounters`, `NoAnimation`). Speed is the owner's top requirement:
"no lag anywhere, including on big files (hundreds of pages, big PDFs, dense ink)".

## Shared rules (read first)
- Clean-room rule: read only this repo's current working tree, the files named here, `kallio-qa/PHASE9.md`,
  `kallio-qa/UI_SPEC.md`, `kallio-qa/briefs/phase9-mac-design.md` and public Apple documentation. Never open
  Xournal++ or Rnote source, the `kallio-notes-macos`, `-linux`, `-windows` forks, any folder named
  `kallio-qa/wt/macos*`, `wt/linux*`, `wt/windows*`, `wt/ios*`, or `~/Desktop/All Repos/xournal-ios`. Never read
  git history before commit `f164ddf`.
- Work only in your clone (path in the task message). Branch from `origin/master`.
- Every build, test and app run goes through the queue, in the foreground:
  `"/Volumes/Regular Files/Repos/kallio-qa/bin/kallio-heavy" <label> <command...>`. DerivedData only under
  `/Volumes/Regular Files/Repos/kallio-qa/tmp/` (path in the task message). Quit the app inside the same command.
- `project.yml` + `xcodegen generate`, never the `.xcodeproj`. Don't touch licence files or secrets. Commit only
  your paths, no `git stash`. End commits with the trailer in the task message.
- Lead F is building the `.kallio` format in `XoppCore/Format/` and `XoppCore/Model/`: don't touch those.

## Port from (iPad, current tree)
`App/Canvas/CanvasViewController.swift` (the frame refresh around `FrameKey`, `syncTiles`, `syncPreview`,
`tileSpecs(for:)`, `expandedLocalRect`, `tilePixels`, `evictOverBudget`, the PDF backdrop path),
`App/Canvas/DocumentScrollView.swift` (layout via `ZoomMath.layout`, `fitWidth`, `currentMinimumZoom`,
`openBoardAtStart`/`fitBoard`, `visibleContentRect`, `pageNearestCenter`), `App/Canvas/PageView.swift`
(page layers: white page, preview, tile host). Keep their behaviour; replace UIKit with AppKit.

## Files
| File | What |
|---|---|
| `Packages/XoppKit/Sources/KallioEditor/TilePlanner.swift` | the iPad's `tileSpecs`/`expandedLocalRect`/`tilePixels` as a pure function (shared) |
| `Packages/XoppKit/Tests/KallioEditorTests/TilePlannerTests.swift` | tests |
| `App/Canvas/CanvasViewController.swift` | iPad `tileSpecs(for:)` and `tilePixels` call `TilePlanner` (same output; no other iPad change) |
| `Mac/Canvas/PageMount.swift` | pure: which pages are visible / mounted, by binary search |
| `Mac/Canvas/ViewportState.swift` | `@Observable` page / zoom state for the toolbar (card 005) |
| `Mac/Canvas/CanvasScrollView.swift` | `NSScrollView` subclass + `CenteringClipView` |
| `Mac/Canvas/CanvasDocumentView.swift` | flipped, layer-backed document view; hosts mounted page layers |
| `Mac/Canvas/MacPageLayers.swift` | one mounted page: white page + shadow, preview layer, tile host + `TileLayerController` |
| `Mac/Canvas/CanvasViewController.swift` | owns the above + `PageRasterizer`; refresh loop; zoom and page actions |
| `Mac/Canvas/PdfBackdropSource.swift` | finds and opens the notebook's PDF |
| `Mac/Document/EditorViewController.swift` | put `CanvasViewController` in `canvasContainer` (remove the "N pages" label) |
| `Mac/Support/Bench.swift` | `-kallioBench <out.json>` (open + scroll now; later cards add pen, erase, export) |
| `MacTests/PageMountTests.swift`, `MacTests/CanvasLayoutPerfTests.swift` | tests |

## Types and signatures
```swift
// KallioEditor/TilePlanner.swift  (public, pure; no UIKit/AppKit)
public enum TilePlanner {
    /// Tiles for one page. `visible` = the viewport in page-local points (may be .null when the page is off screen).
    /// Same rules as the iPad: the wanted set is `visible` grown by one tile side, clipped to the page; a tile is
    /// `inMargin` when it is not in the strict visible set; edge tiles round pixel sizes up (`tilePixels`).
    public static func specs(pageWidth: Double, pageHeight: Double, visible: CGRect, scale: Double) -> [TileLayerController.Spec]
    public static func tilePixels(_ points: CGFloat, scale: Double) -> Int
}

// Mac/Canvas/PageMount.swift
struct PageMount {
    let placements: [PagePlacement]          // from ZoomMath.layout, zoom-1 points, sorted by y
    /// Indexes of pages whose frame intersects `rect` (zoom-1 points). O(log n + k).
    func pages(intersecting rect: CGRect) -> Range<Int>
    /// Pages to keep layers for: `pages(intersecting:)` of `visible` grown by one viewport height up and down.
    func mounted(visible: CGRect) -> Range<Int>
    func pageNearestCenter(_ visible: CGRect) -> Int
}

// Mac/Canvas/ViewportState.swift
@Observable final class ViewportState {
    var currentPage = 0          // 0-based, page nearest the viewport centre
    var pageCount = 0
    var zoomPercent = 100        // Int((magnification * 100).rounded())
    var isWhiteboard = false
}

// Mac/Canvas/CanvasViewController.swift
final class CanvasViewController: NSViewController {
    let viewport = ViewportState()
    let rasterizer = PageRasterizer()
    let counters = PerfCounters()
    func load(_ notebook: NotebookDocument)              // layout + fit; no per-page layer or render work
    func reloadLayout()                                  // after a page insert/delete/move/resize (keeps zoom + centre)
    func pageDidChange(_ index: Int)                     // after an edit: re-render that page's visible tiles
    func reveal(page index: Int)
    func pageFrame(_ index: Int) -> CGRect               // zoom-1 points, document-view coordinates
    func pagePoint(fromWindow point: NSPoint) -> (page: Int, point: CGPoint)?   // for input cards
    // KallioActions implemented here (the responder chain reaches it from the canvas):
    @objc func zoomIn(_ sender: Any?); @objc func zoomOut(_ sender: Any?)
    @objc func zoomActualSize(_ sender: Any?); @objc func zoomFitWidth(_ sender: Any?)
    @objc func nextPage(_ sender: Any?); @objc func previousPage(_ sender: Any?)
    @objc func firstPage(_ sender: Any?); @objc func lastPage(_ sender: Any?); @objc func goToPage(_ sender: Any?)
}
```

## Behaviour (numbered rules)
1. **Layout.** `ZoomMath.layout(pageSizes:)` at zoom 1 (points). The document view's frame is the content size;
   page `i` sits at `placements[i]`. Pages are white (`#ffffff`) in light and dark; desk `canvas-desk`
   (`#d5d8e0` / `#141821`); a soft shadow under each page (opacity 0.18, radius 3, offset 0,1; set `shadowPath`).
2. **Opening must not scale with page count.** `load` computes the layout (arithmetic only) and mounts layers only
   for `PageMount.mounted(visible:)`. No per-page `CALayer`, image, render or PDF page fetch for pages outside that
   range. Test: layout + mount of a 500-page notebook < 5 ms (`CanvasLayoutPerfTests`, Release-independent assert
   at 20 ms in Debug).
3. **Zoom.** `NSScrollView.allowsMagnification = true`. `minMagnification` = the iPad's minimum
   (`ZoomMath.minimumZoom(pageWidth:viewportWidth:)` with the widest page), `maxMagnification = ZoomMath.maxZoom`.
   A paged notebook opens at **fit width** (port `fitWidth`: the widest page fills the viewport width minus the
   page gaps, capped as the iPad caps it); a whiteboard opens like the iPad's `openBoardAtStart`.
   Pinch (trackpad) and ⌘ + scroll wheel zoom around the pointer. `zoomIn`/`zoomOut` multiply by 1.25 / 0.8
   around the viewport centre, clamped. `zoomActualSize` = 1.0, `zoomFitWidth` = fit width. `viewport.zoomPercent`
   follows every change.
4. **Centering.** `CenteringClipView` (`NSClipView` subclass, `constrainBoundsRect`) centres the document
   horizontally when it is narrower than the clip view, and keeps it top-aligned vertically.
5. **Pixel scale.** Tile pixel scale = `magnification × window.backingScaleFactor`. Tile layers sit on whole device
   pixels (as on the iPad) with implicit animations off (`NoAnimation.actions`).
6. **Tiles.** For each mounted page, `TilePlanner.specs(... visible: <viewport in page-local points>, scale:)` →
   `TileLayerController.apply(_:)`; a spec without a current image is queued on `PageRasterizer` with priority
   by distance from the viewport centre (nearest first), exactly as the iPad's `syncTiles` does (same `TileKey`
   fields: page, column, row, scaleKey, page revision, backdrop epoch, structure generation). Results land on the
   main thread through `setImage`. Unmounting a page cancels its jobs (`cancelPage`) and releases its layers.
   Over `PageRasterizer.tileBudgetBytes`, evict like the iPad's `evictOverBudget` (farthest pages first,
   `recordsToEvict(outside:anchor:)`).
7. **Previews.** A low-resolution preview of each mounted page (iPad `syncPreview`, `PagePreviewStore`,
   `rasterizer.renderPreview`) is shown under the tiles, so a fast scroll never shows a blank page: it shows the
   preview until tiles land.
8. **Live pinch.** Between `NSScrollView.willStartLiveMagnifyNotification` and `didEndLiveMagnifyNotification`
   don't re-plan tiles (the layers scale with the view). On the end, re-plan at the new scale; the previous
   generation stays drawn under the new tiles until they land (`TileLayerController` keeps one stale generation).
9. **Refresh loop.** Scrolling posts `NSView.boundsDidChangeNotification` from the clip view; coalesce all
   refresh work to at most once per display frame using `NSView.displayLink(target:selector:)` (macOS 14), paused
   when idle. Skip work when nothing changed (port the iPad's `FrameKey` idea). No main-thread block > 8 ms while
   scrolling a 500-page notebook (measure in the benchmark).
10. **PDF.** `PdfBackdropSource.url(for: notebook)`: if the notebook has a `fileURL`, use
    `PdfLookup.fileURL(beside: fileURL, filename:, domain:)` for the first PDF background's filename/domain;
    otherwise `notebook.pdfSourceURL`. Open it with `PdfDocumentHandle(url:)` on a background queue and set
    `rasterizer.pdfDocument`; PDF pages render through the same tile path as the iPad (backdrop epoch in the key).
    A missing PDF draws blank pages (no crash); a later card adds the Missing PDF dialog.
11. **Page actions.** `nextPage`/`previousPage`/`firstPage`/`lastPage` scroll so that page's top is at the top of
    the viewport (`reveal`). `goToPage` shows an `NSAlert` titled `Go to Page` with a number field (1…N) and
    buttons `Go`, `Cancel`. `viewport.currentPage` = `pageNearestCenter`, `viewport.pageCount` = page count.
    Menu validation: page items disabled on a whiteboard and at the ends.
12. **Edits.** `pageDidChange(i)` bumps nothing itself (the model's page revision already changed); it re-plans
    page `i` so its visible tiles re-render with the new revision; other pages are untouched.
    `reloadLayout()` recomputes layout, keeps magnification and the centre point.
13. **Space + drag pans** (cursor `openHand` / `closedHand`), and the middle mouse button drags to pan, with any tool.
    Scroll wheel / two-finger scroll scrolls (AppKit default). Leave left-drag free for the input cards.
14. **First responder.** The document view accepts first responder so the menu actions above reach
    `CanvasViewController` (put the controller in the responder chain via `nextResponder` or by implementing the
    actions on the view and forwarding).
15. **Benchmark** (`Mac/Support/Bench.swift`, DEBUG and Release): launch argument `-kallioBench <out.json>`
    skips the untitled window, builds `milestoneLinedDocument(pageCount: 500)` (XoppCore; it has strokes on its
    pages) into a `NotebookDocument` and shows it in a 1440×900 window, then measures and writes JSON:
    `open_ms` (from `load` call to the first visible page's tiles all landed), `scroll` (scroll from the first to
    the last page at 4000 pt/s in display-link steps, then back: `frames`, `p50_ms`, `p95_ms`, `max_ms` of the
    per-frame main-thread work, and `blank_page_frames` = frames where a visible mounted page showed neither a
    preview nor a tile), `layout_ms_500`, `rss_mb_peak`, plus machine info (`model`, `os`, `backing_scale`).
    Then it quits. Later cards add `pen`, `erase`, `export`. Write numbers to stdout too as one line
    `KALLIO_BENCH {json}`.

## Tests
- `TilePlannerTests` (package): for a 595.28×841.89 page at scale 2 with the viewport covering the top half,
  `specs` (a) covers every point of the visible rect, (b) has no tile entirely outside visible ∪ one-tile margin,
  (c) marks exactly the tiles not intersecting the visible rect as `inMargin`, (d) every `pixelWidth` ≤
  `TileGrid.pixelSize` and equals `TilePlanner.tilePixels(region.width, scale: 2)`; `visible = .null` → `[]`;
  `tilePixels(10.25, scale: 2)` = 21, `tilePixels(0.0001, scale: 1)` = 1.
- `PageMountTests`: 500 A4 pages; for 1000 random rects (seeded) `pages(intersecting:)` equals the brute-force
  filter; `mounted` contains `pages(intersecting:)` and at most one viewport height more each way; empty rect →
  empty range; rect below the last page → empty range.
- `CanvasLayoutPerfTests`: rule 2 timing.
- Port no iPad UI tests here.

## Build and test commands (through the queue; `H`, `DD` from the task message)
1. `"$H" ke-test swift test --package-path Packages/XoppKit --filter KallioEditorTests -j 4`
2. `KALLIO_DD="$DD" "$H" mac-build scripts/build-mac.sh`
3. `"$H" mac-test xcodebuild -project Xournal.xcodeproj -scheme KallioMac -destination 'platform=macOS'
   -derivedDataPath "$DD" -jobs 4 test -only-testing:KallioMacTests/PageMountTests -only-testing:KallioMacTests/CanvasLayoutPerfTests`
4. Benchmark, Release: `KALLIO_DD="$DD" "$H" mac-build-rel scripts/build-mac.sh Release`, then
   `"$H" mac-bench "<app>/Contents/MacOS/Kallio Notes" -kallioBench "/Volumes/Regular Files/Repos/kallio-qa/tmp/mac-bench-003.json"`
   (must exit by itself within 120 s).
5. iPad build: `"$H" ipad-build xcodebuild -project Xournal.xcodeproj -scheme Xournal -destination
   'generic/platform=iOS Simulator' -derivedDataPath "$DD" -jobs 4 -quiet build CODE_SIGNING_ALLOWED=NO`
6. Look at it: `"$H" mac-smoke "<app>/Contents/MacOS/Kallio Notes" -kallioSmoke "$PWD/App/Resources/three-pages.pdf"`
   still prints ok; if card 002's smoke supports a screenshot, check one image of a PDF page and one of `doc.xopp`.

## Done means
All commands pass; the benchmark targets: `open_ms` < 300, scroll `p95_ms` < 8 and `blank_page_frames` = 0 (if a
target is missed, the PR says by how much and why); one PR `Mac: tiled canvas, zoom and scroll (card 003)` with the
benchmark JSON in the body, ending with `🤖 Generated with [Claude Code](https://claude.com/claude-code)`. Don't merge.

## Do not touch
`XoppCore/Format/`, `XoppCore/Model/`, any iPad file except the two functions named above, `Mac/App/MainMenu.swift`,
`Mac/Sidebar/`, `Mac/Toolbar/`, licence files. No drawing input yet (card 004).
