# 015 — Mac M2: Layers panel, PDF Contents outline, and Page bookmarks

Phase 9, Lead M (M2 milestone, part 1). Adds the iPad's **Layers panel** (`PAG-11`–`PAG-16`), **Page bookmarks** & one-tap top-right **page ribbon** (`PDF-10`, `specs/outline-bookmarks.md`), and **PDF Contents (outline)** (`PDF-09`) inside the left sidebar.

> **Any "Amendments" added after review override earlier rules in this card.**

## Shared rules (read first)
- Clean-room rule: read only this repo's current working tree, the files named here, the hub specs (`kallio-qa/PHASE9.md`, `kallio-qa/UI_SPEC.md`, `kallio-qa/FEATURE_CATALOGUE.md`, `kallio-qa/specs/outline-bookmarks.md`) and public Apple documentation. Never open Xournal++ or Rnote source, the `kallio-notes-macos`, `-linux`, `-windows` forks, any folder named `kallio-qa/wt/macos*`, `wt/linux*`, `wt/windows*`, `wt/ios*`, or `~/Desktop/All Repos/xournal-ios`. Never read git history before commit `f164ddf`.
- Work only in your clone. Branch from `origin/master`. Every build, test and app run goes through `"/Volumes/Regular Files/Repos/kallio-qa/bin/kallio-heavy" <label> <command...>` in the **foreground**, with `-test-timeouts-enabled YES -default-test-execution-time-allowance 60` on `xcodebuild test` and `perl -e 'alarm 900; exec @ARGV' …` around runs. DerivedData under `kallio-qa/tmp/`.
- Run `xcodegen generate` whenever files are added or removed (never hand-edit `Xournal.xcodeproj`; do NOT add package dependencies back to `KallioMacTests` in `project.yml`). No licence files, no secrets, commit only your paths, no `git stash`, do NOT spawn subagents.
- Don't touch `Packages/` at all, `Mac/Sidebar/` (Notes panel), `Mac/Settings/`, `Mac/Toolbar/` ink/text/select popovers.
- If `/Volumes/Regular Files` stops responding, stop immediately and report.

## Reference files to read first (current working tree)
- `kallio-qa/specs/outline-bookmarks.md`
- `App/Tools/LayerPanel.swift`
- `App/Tools/SidebarPanels.swift` (`BookmarkStore`, `PdfOutline`, `OutlineRow`, outline & bookmark UI behaviour)
- `App/Canvas/PageRibbons.swift` (`PageRibbonController`, `BookmarkToast`, `#c43737` filled vs 45% quiet muted outline)
- `Packages/XoppKit/Sources/XoppCore/Edit/Structure.swift` (`addLayer`, `deleteLayer`, `moveLayer`, `renameLayer`, `setLayerVisible`, `activeLayer`)
- `Packages/XoppKit/Sources/XoppCore/Geometry/PageRibbon.swift` (`PageRibbon`, `OutlineSection`)
- `Packages/XoppKit/Sources/XoppKallio/KallioNotebook.swift` (`bookmarks: [String: String]`, `KallioSaveInput.bookmarks`)
- `Mac/Document/{NotebookDocument.swift,EditorViewController.swift,EditorWindowController.swift}`
- `Mac/Pages/{PagesSidebarViewController.swift,PageThumbnailItem.swift,PageActions.swift}`
- `Mac/Canvas/CanvasViewController.swift`

## Files
| File | What |
|---|---|
| `Mac/Pages/LayersPanelView.swift` & `LayersPanelController.swift` | Layers panel (`NSPopover` / sheet from `showLayers(_:)`: Add, Select active, Show/Hide, Rename inline, Move Up/Down, Delete with confirmation when non-empty) |
| `Mac/Pages/MacBookmarkStore.swift` | Bookmark storage (`.kallio` manifest bookmarks via callback/model + `xw-bookmarks:` UserDefaults for `.xopp`/PDF imports) |
| `Mac/Pages/PageRibbonView.swift` | Screen-space top-right bookmark ribbon button on each mounted page (`PageRibbon.target`, `< 160` pt hidden, non-whiteboard, pen events ignored, 1.5 s `MacBookmarkToast`) |
| `Mac/Pages/ContentsOutlineView.swift` | PDF Contents tree (using `PDFOutline` / `OutlineSection.row`) + `"No contents"` / `"This PDF has no table of contents"` empty states with `"Go to Bookmarks"` button |
| `Mac/Pages/BookmarksListView.swift` | Bookmarks list (`Bookmark page N` / `Remove bookmark from page N`, 48 pt thumbnail, `"Page N"`, inline label field `"Add a name"`, jump on row click, `×` remove, empty state) |
| `Mac/Pages/PagesSidebarViewController.swift` & `PageThumbnailItem.swift` | Top segmented switcher `Pages \| Contents \| Bookmarks`; filled `#c43737` ribbon badge on bookmarked thumbnails + context menu `"Bookmark"` / `"Remove bookmark"` |
| `Mac/Document/NotebookDocument.swift` | Track current `.kallio` bookmarks (`manifestBookmarks`) so `appendInput` & `writeSafely` persist user bookmark edits cleanly |
| `Mac/Canvas/CanvasViewController.swift` | Position & update `PageRibbonView` overlays on mounted pages (`scroll`, `zoom`, `reloadLayout`, `structureDidChange`); keep tiles repainted when layer visibility/order changes |
| `Mac/Document/{EditorViewController.swift,EditorWindowController.swift}` | Implement `showLayers(_:)`, `toggleBookmark(_:)` (`⌘D`), `showContents(_:)`, add selectors to `EditorWindowController.editorActions`, update `validateMenuItem` |
| `MacTests/LayersAndBookmarksTests.swift` | Unit tests for Layers commands + undo, `MacBookmarkStore`, `PageRibbon` layout/hiding, `PdfOutline` & `OutlineSection` |

## Behaviour (numbered rules)
1. **Layers (`showLayers(_:)`, `PAG-11`–`PAG-16`):**
   - `Journal → Layers…` and File popover `Layers…` invoke `showLayers(_:)`, opening an `NSPopover` anchored to the Editor Bar / File menu button (or sheet if toolbar is hidden) on the current page (`canvasViewController.viewport.currentPage`).
   - Top-layer-first order (`stride(from: count - 1, through: 0, by: -1)`). Active editing layer highlighted with `Palette.accent.withAlphaComponent(0.18)`.
   - Controls per row: layer name (click row to set active via XoppCore `setActiveLayer` / `page.activeLayer`, inline `Rename` field), `Show`/`Hide` (`setLayerVisible`), `Up`/`Down` (`moveLayer`), `Delete` (`deleteLayer`, disabled when `layers.count <= 1`; asks confirmation alert `"Delete layer …?"` when the layer has elements), and `Add layer` (`addLayer`).
   - Mutating layer operations go through `ink.pushStructure(step, pages: [pageIndex])` so they are undoable/redoable and repaint the page's tiles immediately.
   - Disable mutating layer actions (and dim/disable controls) when `notebook.isReadOnly` or `page.damage != nil` (after `page.load()`). Switching pages reloads the open Layers panel to the new current page.
2. **Bookmarks store (`MacBookmarkStore`) & `.kallio` persistence:**
   - Port `BookmarkStore` from `App/Tools/SidebarPanels.swift`: stores `ObjectIdentifier(page) -> (page, label)` so bookmarks automatically follow page moves, reorders, duplicates, and undo/redo.
   - For `.kallio` notebooks: load initial labels from `notebook.bookmarks` and persist changes via `NotebookDocument` (`updateBookmarks(_:)`, marking document edited via `noteEdit()` so next save writes them into `KallioSaveInput.bookmarks` unless read-only).
   - For `.xopp`/PDF/untitled notebooks: persist in `UserDefaults` under `"xw-bookmarks:" + key` (`BookmarkStore.key(notebookId:filename:count:)`).
3. **On-page Bookmark Ribbon (`PDF-10`):**
   - Draw one `PageRibbonView` per visible mounted non-whiteboard page in screen space (inside `scrollView` viewport overlay or positioned on screen above canvas, never exported/printed/thumbnailed).
   - Position and hit-test using XoppCore `PageRibbon.target(page:)` (12 pt inset, 22 pt glyph, 44 pt hit target, hidden when screen width `< 160` pt or on whiteboards).
   - Appearance: bookmarked = filled `#c43737` ribbon (`100%` opacity); unbookmarked = outlined ribbon in `#4F566A` (`45%` opacity) with faint white drop shadow so it stays visible over dark PDF pages.
   - Click with mouse/trackpad toggles bookmark on that page and shows a 1.5 s non-blocking bottom toast `"Page <N> bookmarked"` / `"Bookmark removed"`; tablet pen down (`InkEventMapping.pointer(...) == .pen` or `.eraser`) ignores the ribbon and draws straight through!
   - `Navigation → Bookmark This Page` / `Remove Bookmark` (`⌘D`, `toggleBookmark(_:)`) toggles the current page and updates the ribbon + sidebar + menu title via `validateMenuItem`.
4. **Sidebar tabs: `Pages | Contents | Bookmarks` (`PDF-09`, `PDF-10`):**
   - `PagesSidebarViewController`: add a compact segmented control at the top (`Pages`, `Contents`, `Bookmarks`), widening sidebar only if needed or keeping clean 184–200 pt width so controls don't clip (update `PagesSidebarViewController.width` cleanly if 168 pt clips the 3-segment control — check `015-bookmarks-light.png`!). Note: `Navigation → Contents` (`showContents(_:)`) ensures the sidebar is visible and switches to the `Contents` tab.
   - `Pages` tab: keeps all existing thumbnail/drag/menu behaviour from card 007, plus:
     - Shows a small filled `#c43737` ribbon icon badge in the top-right corner of bookmarked page thumbnails (`PageThumbnailItem.setBookmarked(_:)`).
     - Adds `"Bookmark"` / `"Remove bookmark"` item to the thumbnail right-click menu.
   - `Contents` tab:
     - Top caption: `"The PDF's own table of contents. Click a heading to go there."`
     - Reads `canvasViewController.rasterizer.pdfDocument?.outlineRoot` (via `PDFDocument` outline tree). Uses `PdfOutline.rows` and `OutlineSection.row(pages:current:)` to indent, expand/collapse children, highlight the current section row, show `"p. <n>"`, and jump to `PdfOutline.modelPage` when clicked.
     - Empty states matching `specs/outline-bookmarks.md` (`"No contents"` when notebook has no PDF, `"This PDF has no table of contents"` when PDF lacks an outline) + `"Go to Bookmarks"` button switching tabs.
   - `Bookmarks` tab:
     - Top toggle button `"Bookmark page <N>"` / `"Remove bookmark from page <N>"`.
     - Scrollable list of bookmarked pages in page order: 48 pt thumbnail, `"Page <N>"`, inline `NSTextField` placeholder `"Add a name"` editing bookmark label, click row to jump, trailing `×` button to remove.
     - Empty state: ribbon icon + `"No bookmarks yet"` + `"Click the ribbon at the top-right corner of any page to bookmark it. Bookmarked pages show up here."`

## Tests (`MacTests/LayersAndBookmarksTests.swift`)
- Layer operations (`add`, `rename`, `hide/show`, `moveUp/Down`, `delete`, undo/redo) update `page.layers` and increment `revision`.
- Deleting the only layer on a page is blocked; read-only / damaged page refuses layer edits.
- `MacBookmarkStore`: toggle adds/removes; moving a page keeps the bookmark attached to that `Page` object; label edit persists to UserDefaults (`xw-bookmarks:`) and reads back in a fresh store; `.kallio` callback mode updates dictionary by `page.id`.
- `PageRibbon`: `target(page:)` returns `nil` for `< 160` pt width and valid 44×44 pt top-right target for normal width; `.pen` contact does not hit ribbon.
- `PdfOutline` & `OutlineSection`: `TestPdf` / programmatic `PDFDocument` with 2-level `PDFOutline` extracts indented rows and `OutlineSection.row` picks the active section for a page.

## Screenshots and Verification
All through `"$H"` in `/Volumes/Regular Files/Repos/kallio-qa/wt/mac-<slot>`:
1. `KALLIO_DD="$DD" "$H" mac-build scripts/build-mac.sh`
2. `"$H" mac-test perl -e 'alarm 900; exec @ARGV' xcodebuild -project Xournal.xcodeproj -scheme KallioMac -destination 'platform=macOS' -derivedDataPath "$DD" -jobs 4 test -test-timeouts-enabled YES -default-test-execution-time-allowance 60 -only-testing:KallioMacTests/LayersAndBookmarksTests -only-testing:KallioMacTests/PageActionsTests`
3. Full `KallioMacTests` pass (`-only-testing:KallioMacTests`).
4. Add shot helper flag (e.g. `-kallioShowLayers` / `-kallioSidebarTab bookmarks|contents` in `LaunchArgs.swift`) so screenshots capture:
   - `reports/phase9-shots/mac/015-layers-{light,dark}.png` (1024×700, Layers panel open)
   - `reports/phase9-shots/mac/015-bookmarks-{light,dark}.png` (1024×700, sidebar Bookmarks/Contents tab + on-page ribbon visible)
   Inspect all 4 PNGs visually and fix any clipping.
5. `"$H" ipad-build perl -e 'alarm 900; exec @ARGV' xcodebuild -project Xournal.xcodeproj -scheme Xournal -destination 'generic/platform=iOS Simulator' -derivedDataPath "$DD" -jobs 4 -quiet build CODE_SIGN_ALLOWED=NO`

## Done means
All tests & builds pass, screenshots unclipped, one PR `Mac: Layers panel, PDF Contents outline, and Page bookmarks (card 015)` ending with `🤖 Generated with [Claude Code](https://claude.com/claude-code)`. Don't merge.

## Amendments (card check, binding)

### M1. Exact `XoppCore` layer APIs — `setActiveLayer` doesn't exist; `setLayerVisible` is not a `StructureStep`
- There is no `setActiveLayer` function in `XoppCore`: set `page.activeLayer = index` directly (`Page.swift:44`). Compute the active fallback via `unchosenLayerIndex(page)` (not `layers.count - 1`, so a `"Tape"` layer is skipped). When selecting a hidden layer as active on an editable page, unhide it with `setLayerVisible(page, index, true)` and repaint (matching `App/Tools/CanvasStructure.swift:262-273`).
- Exact signatures in `Packages/XoppKit/Sources/XoppCore/Edit/Structure.swift:141-254`:
  - `try addLayer(document, pageIndex: pageIndex, placement: .above) -> StructureStep`
  - `try deleteLayer(document, pageIndex: pageIndex, layerIndex) -> StructureStep?` — **guard `page.layers.count > 1` yourself** (`deleteLayer` replaces a single layer with a blank one instead of returning `nil`).
  - `try moveLayer(document, pageIndex: pageIndex, from: from, to: to) -> StructureStep?` (Up = `index + 1`, Down = `index - 1`).
  - `try renameLayer(document, pageIndex: pageIndex, layerIndex, name) -> StructureStep?`
  - `setLayerVisible(_ page: Page, _ index: Int, _ visible: Bool) -> Void` — **not** a `StructureStep`! Do not pass it to `ink.pushStructure`; call `setLayerVisible`, `notebook.noteEdit()` (so `.kallio` persists `KLayer.hidden`), `canvasViewController.pageDidChange(pageIndex)`, and `canvasViewController.schedulePreviewRefresh(page: pageIndex)`.
- Before any layer mutation, commit `canvasViewController.textTool?.commit()` and clear `canvasViewController.selection?.clear()` (since `CanvasViewController.swift:338-345` takes the `layoutMatchesModel == true` branch on layer steps and skips `reloadLayout()`). Also reload an open Layers panel on `onPagesChanged` (covers Undo/Redo) as well as `onCurrentPageChange`.

### M2. Layers popover anchoring, alert behavior, and menu validation
- `EditorViewController` has no stored reference to the File button (`fileAnchor` is `@State private` inside `Mac/Toolbar/EditorBar.swift:29`). Anchor the Layers `NSPopover` to `barContainer` (at `NSRect(x: 78, y: 0, width: 32, height: barContainer.bounds.height)` when `!state.barHidden && barContainer.window != nil`, else `presentAsSheet`) so `EditorBar.swift` needs no changes.
- Use `popover.behavior = .semitransient` (or close/reopen around the confirmation alert) so presenting `"Delete layer …?"` doesn't race with popover auto-dismiss. Only prompt when `!layer.elements.isEmpty` (delete empty layers immediately); keep layer mutation methods directly callable without `NSAlert` for unit tests.
- `MainMenu.swift`, `KallioActions.swift`, and `BarMenus.swift` **already declare** `showLayers(_:)`, `toggleBookmark(_:)`, and `showContents(_:)` — do not duplicate them and **do not touch `Mac/Toolbar/BarMenus.swift`**. Only add all three selectors to `EditorWindowController.editorActions` (`Mac/Document/EditorWindowController.swift:80-96`) and implement + validate them in `EditorViewController`:
  - `showLayers(_:)`: enabled when `notebook != nil` (works on whiteboards and read-only notebooks; disable mutating controls inside the panel when `notebook.isReadOnly || page.damage != nil`).
  - `toggleBookmark(_:)`: title `"Remove Bookmark"` / `"Bookmark This Page"`, enabled when `notebook != nil && !notebook.isReadOnly && !notebook.model.isWhiteboard`.
  - `showContents(_:)`: enabled when `notebook != nil && !notebook.model.isWhiteboard`; reveals the sidebar and selects the `Contents` tab.

### M3. `Contents` tab compile-time error: `rasterizer.pdfDocument` is `PdfDocumentHandle?`, not `PDFDocument?`
- `PageRasterizer.swift:61` holds `PdfDocumentHandle?`, which has `url: URL` and no `outlineRoot`.
- Follow `App/Tools/CanvasStructure.swift:140` and `App/Tools/SidebarPanels.swift:326-336`: `import PDFKit`, read `let pdfURL = canvas?.rasterizer.pdfDocument?.url ?? notebook?.backgroundPDFURL`, cache `PDFKit.PDFDocument(url: pdfURL)` keyed by `pdfURL`, and port `OutlineRow` + `PdfOutline` (`rows(_:open:)`, `modelPage(_:pdfPage:)`) into `Mac/Pages/ContentsOutlineView.swift`. Reuse `OutlineSection.row(pages:current:)` directly from `XoppCore` (`PageRibbon.swift:55-66`).
- Reload `ContentsOutlineView` when `onPagesChanged` fires (which fires when async PDF extraction finishes at `CanvasViewController.swift:386`) and when `onCurrentPageChange` fires.

### M4. On-page Bookmark Ribbon: AppKit hit-testing, pen pass-through, and z-order
- **Do NOT make `PageRibbonView` handle `mouseDown` directly or return `self` from `hitTest(_:)`.** In AppKit, `hitTest(_:)` receives no `NSEvent`, so a hit-testing ribbon view cannot distinguish a tablet pen from a mouse and will block pen strokes from reaching `CanvasDocumentView`.
- **Pin exact AppKit architecture:**
  1. Create a flipped (`isFlipped = true`), viewport-sized, visual-only `PageRibbonOverlayView` with `hitTest(_:) -> NSView? { nil }`, drawing `KallioIcon.bookmark` / `.bookmarkFilled` in a 22×22 pt rect centred inside each 44×44 pt target (filled `#c43737` at 100% vs stroked `KallioPalette.muted.light` `#4F566A` at 45% with white shadow).
  2. Pass `ribbonOverlay` as the **first** (bottom-most) entry in the single `scrollView.installOverlays([ribbonOverlay, wet.heldView, wet, ring, chrome])` call (`CanvasViewController.swift:214`; `installOverlays` replaces `overlays`). This keeps wet ink, eraser ring, and selection chrome above the ribbon.
  3. Add a `PageRibbonInputHandler: CanvasInputHandler` as the **first** entry of `documentView.inputHandlers` (`CanvasViewController.swift:231`): `[ribbonHandler, eraser, selection, text, controller]`. On `mouseDown`, map `InkEventMapping.pointer(subtype: event.subtype, proximityDevice: ink.proximityDevice)` to `PageRibbon.Contact` (`.pen`/`.eraser` → `.pencil`; `.mouse` → `.pointer`), convert `event.locationInWindow` to `ribbonOverlay` coordinates, and call `PageRibbon.hit(contact, at: ..., targets: overlay.targets)`. If `nil` (including all `.pencil` events), return `false` so pen/eraser draws straight through; if hit, record start point and toggle on `mouseUp` iff `PageRibbon.isTap(from: start, to: end)`.

### M5. Bookmark Ribbon coordinate transform and scroll/zoom update cadence
- Compute each mounted page's screen rect via `let screenRect = ribbonOverlay.convert(pageFrame(index), from: documentView)` (both views are flipped; handles magnification, scroll offset, and `CenteringClipView` horizontal centering in one call, matching `SelectionChromeView.swift:126`), then pass `Box(minX: ..., minY: ..., maxX: ..., maxY: ...)` to `PageRibbon.target(page:)`.
- Call `updateRibbons()` in `boundsDidChange`, `onWheelZoom`, `magnifyWillStart`, `magnifyDidEnd`, `viewDidLayout`, `reloadLayout`, `structureDidChange`, `load`, `unload`, and after any bookmark toggle — **NOT** only inside `refresh()` after `if key == lastFrameKey { return }` (`CanvasViewController.swift:860`), or ribbons will freeze during scroll steps.
- Draw `MacBookmarkToast` inside `CanvasViewController` / `canvasContainer` with `hitTest` nil, resolving `Palette.ink` / `Palette.bar` inside `updateLayer()` via `effectiveAppearance.performAsCurrentDrawingAppearance` (matching `EditorViewController.swift:551`).

### M6. `.kallio` bookmark persistence lifecycles & `changePagePaper` identity edge case
- `.kallio` files persist bookmarks in `manifest.json`; `.xopp`/PDF/untitled notebooks use `UserDefaults` (`xw-bookmarks:`).
- In `Mac/Document/NotebookDocument.swift`:
  - Store `private(set) var manifestBookmarks: [String: String] = [:]`, initialized to `notebook.bookmarks` in `read(from:ofType:)` (and cleared on untitled/import inits).
  - Add `func updateBookmarks(_ next: [String: String])` — guard `!isReadOnly` and `next != manifestBookmarks` before setting `manifestBookmarks = next` and calling `noteEdit()`.
  - Update **both** `appendInput(for:)` (`line 411`) and `writeSafely(...)` (`line 460`) to pass `bookmarks: manifestBookmarks` (replacing `notebook.bookmarks` / `current?.bookmarks ?? [:]`).
  - **Untitled/import → first `.kallio` save transition:** When `writeSafely` creates `kallioNotebook = made` (`!isCopy`), notify `EditorViewController` (or always mirror `MacBookmarkStore` changes into `NotebookDocument.manifestBookmarks` even before first save, and switch `MacBookmarkStore` to `.kallio` persist mode once saved) so bookmarks made on an imported PDF aren't lost on the first Save.
  - Call `bookmarks.save(pages: notebook.model.pages, key: bookmarkKey)` whenever `onPagesChanged` fires (moves/deletes/undo/redo).
  - Key `MacBookmarkStore` by `ObjectIdentifier(page)` with a fallback re-link by `page.id` because `changePagePaper` replaces `document.pages[index]` with a newly allocated `Page` carrying the same `page.id`.

### M7. `PageThumbnailItem` is non-flipped (y-up) — top-right badge coordinate trap
- `Mac/Pages/PageThumbnailItem.swift:107-112` uses AppKit's default **non-flipped (y-up)** coordinate system (`numberLabel` at `y: 0`, `box` at `y: Self.numberHeight`). Inside `box`, the **top-right corner** is `y = box.bounds.maxY - badgeHeight - 4`, **not** `y = 4` (which would place the ribbon at the bottom-right).
- Reset the badge in `prepareForReuse()` and add `bookmarked: Bool` to `configure(page:current:bookmarked:thumbnail:)` + `setBookmarked(_:)`.

### M8. Sidebar width (`220 pt`), thumbnail delivery on Bookmarks tab, and read-only guards
- Widen `PagesSidebarViewController.width` (`Mac/Pages/PagesSidebarViewController.swift:8`) from `168` to **`220`** so the 3-segment `Pages | Contents | Bookmarks` control, Bookmarks 48 pt thumbnail + `"Add a name"` field + `×`, and Contents heading + `"p. N"` + chevron never clip.
- In `PagesSidebarViewController.previewStored(page:image:)`, forward landed previews to `bookmarksListView` even when the `Pages` tab isn't active (and report bookmarked page indices to `canvas?.setVisibleThumbnails(...)` while the `Bookmarks` tab is active so `CanvasViewController.refresh()` doesn't cancel their render jobs).
- Disable Bookmarks tab toggle button, inline label field, `×` remove button, and thumbnail `"Bookmark"` / `"Remove bookmark"` context-menu item when `notebook.isReadOnly`. Allow bookmarking a damaged page (bookmarks live in the manifest, not `.kpage`).

### M9. `LayersAndBookmarksTests.swift`: `TestPdf` does not exist
- Build a 2-page `PDFKit.PDFDocument` programmatically (`let doc = PDFDocument(); doc.insert(PDFPage(), at: 0); doc.insert(PDFPage(), at: 1)`) and attach a 2-level `PDFOutline` with `PDFDestination(page: ..., at: .zero)` children.

### M10. Screenshot flags need seeded bookmarks for `015-bookmarks-*.png`
- `App/Resources/three-pages.pdf` has zero bookmarks and no PDF outline.
- Add `-kallioShowLayers`, `-kallioSidebarTab pages|contents|bookmarks`, and `-kallioBookmarkPages 1,2` (1-based CSV, toggled in-memory for the shot without dirtying UserDefaults) to `Mac/Support/LaunchArgs.swift` right after `shotShowPages`, and pass `-kallioBookmarkPages 1,2` when shooting `015-bookmarks-{light,dark}.png` so both the filled `#c43737` on-page ribbon and populated Bookmarks rows are shown.

### M11. Parallel coordination with Card 014
- **Do NOT edit `Mac/Toolbar/BarMenus.swift`** (`Layers…` already exists at line 18).
- Place ribbon/toast additions in a dedicated `// MARK: Bookmarks & Ribbons` block in `CanvasViewController.swift`, and Layers/Bookmarks/Contents actions in a dedicated `// MARK: Layers & Bookmarks` block in `EditorViewController.swift`.
