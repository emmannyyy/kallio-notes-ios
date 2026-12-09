# 007 — Mac Pages sidebar, page actions, paper picker

Phase 9, Lead M. Needs card 004 (PR #147) merged: page changes are undoable through `InkController.pushStructure`.
iPad behaviour to port: `App/Tools/PageSidebar.swift` (thumbnail list, page menu, drag to reorder),
`App/Tools/PagePaperPicker.swift` ("Page paper" sheet), `App/Toolbar/FileMenu.swift` lines 110–130 (the Pages menu
items). Model functions already exist in XoppCore (`Packages/XoppKit/Sources/XoppCore/Edit/Structure.swift`).

> **The "Amendments" section at the end of this card overrides any rule above that it contradicts.**

## Shared rules (read first)
- Clean-room rule: read only this repo's current working tree, the files named here, `kallio-qa/UI_SPEC.md` and
  public Apple documentation. Never open Xournal++ or Rnote source, the `kallio-notes-macos`, `-linux`, `-windows`
  forks, any folder named `kallio-qa/wt/macos*`, `wt/linux*`, `wt/windows*`, `wt/ios*`, or
  `~/Desktop/All Repos/xournal-ios`. Never read git history before commit `f164ddf`.
- Work only in your clone. Branch from `origin/master`. Every build, test and app run goes through
  `"/Volumes/Regular Files/Repos/kallio-qa/bin/kallio-heavy" <label> <command...>` in the foreground, with
  `-test-timeouts-enabled YES -default-test-execution-time-allowance 60` on `xcodebuild test` and
  `perl -e 'alarm 900; exec @ARGV' …` around runs. DerivedData under `kallio-qa/tmp/`.
- `project.yml` + `xcodegen generate`. No licence files, no secrets, commit only your paths, no `git stash`.
- Don't touch `Packages/`, `Mac/Toolbar/`, `Mac/Sidebar/` (the Notes panel), `Mac/Settings/`,
  `Mac/Document/NotebookDocument.swift`, `Mac/Canvas/InkController.swift`. If the SSD (`/Volumes/Regular Files`)
  stops responding, stop and report; don't retry in a loop.

## Files
| File | What |
|---|---|
| `Mac/Pages/PageActions.swift` | the page commands as functions over the model + `pushStructure` (tested) |
| `Mac/Pages/PagesSidebarViewController.swift` | thumbnail list (`NSCollectionView`, vertical) |
| `Mac/Pages/PageThumbnailItem.swift` | one item: image + page number |
| `Mac/Pages/PaperPickerView.swift` | SwiftUI "Page paper" sheet |
| `Mac/Canvas/CanvasViewController.swift` | `func thumbnail(page:pixelWidth:completion:)` (rule 3) |
| `Mac/Document/EditorViewController.swift` | the sidebar to the left of the canvas; `togglePagesSidebar(_:)`; Journal actions |
| `Mac/Document/EditorWindowController.swift` | route the page selectors to the editor (`supplementalTarget`) |
| `MacTests/PageActionsTests.swift` | tests |

## Types and signatures
```swift
// PageActions.swift
enum PageCommand { case insertBefore, insertAfter, duplicate, delete, moveUp, moveDown }
struct PageActions {
    let model: XoppDocument
    let push: (StructureStep, [Int]) -> Void        // InkController.pushStructure
    /// Applies the command to page `index` and records one undo step. Returns the page to show afterwards, or nil
    /// when nothing changed (e.g. delete of the only page, move up of the first page).
    @discardableResult func run(_ command: PageCommand, at index: Int) throws -> Int?
    @discardableResult func move(_ indexes: [Int], to destination: Int) -> Int?
    @discardableResult func setPaper(at index: Int, style: String, color: String,
                                     size: (width: Double, height: Double)?) throws -> Bool
}
```

## Behaviour (numbered rules)
1. **Commands** (XoppCore, each followed by `push(step, pages)`):
   - insert before / after: `insertBlankPage(model, index or index + 1, like: index)`; show the new page.
   - duplicate: `duplicatePage(model, index)`; show `index + 1`.
   - delete: `deletePage(model, index)` (nil when it is the only page → return nil); show `min(index, count - 1)`.
     Ask first with an `NSAlert`: `Delete page <n>?`, informative `You can undo this.`, buttons `Delete` (destructive)
     and `Cancel`.
   - move up / down: `movePage(model, from: index, to: index ∓ 1)`; show the moved page.
   - drag-reorder of several pages: `movePages(model, indexes, to:)` (returns `PageMove`; push its step).
   - paper: `changePagePaper(model, index, style:, color:, size:)` (nil → nothing changed → return false).
   `pages` for `push` = the indexes whose drawing changed (the canvas's `structureDidChange` re-lays out by itself
   when the page list or sizes changed).
2. **Menus.** `EditorViewController` implements the Journal menu actions on the current page
   (`canvasViewController.viewport.currentPage`): `insertPageAfter:`, `duplicatePage:`, `deletePage:`,
   `choosePaperStyle:` (opens the paper sheet). All disabled on a whiteboard (`notebook.model.isWhiteboard`) and on a
   read-only notebook if `NotebookDocument` has `isReadOnly`. `EditorWindowController.supplementalTarget` routes these
   four selectors and `togglePagesSidebar:` to the editor so they work when focus is elsewhere.
3. **Thumbnails.** `CanvasViewController.thumbnail(page:pixelWidth:completion:)`: build a `PageSnapshot` on the
   main thread (this also loads a lazy page safely), render it with the canvas's `rasterizer.renderPreview(…)` at
   `pixelWidth` (height from the page aspect) at low priority, deliver the `CGImage` on the main thread. Cache by
   `(page, revision, structure)` in the canvas's `previews` store; return a cached image synchronously when current.
4. **Sidebar.** A 168 pt column to the left of the canvas inside `canvasContainer` (background `bar`, 1 pt `line`
   divider on its right). Vertical `NSCollectionView`, one item per page: thumbnail 120 pt wide (2× pixels on
   Retina), white page with a 1 pt `line` border, the page number under it in 11 pt `muted`; the current page has a
   2 pt `accent` outline. Items load thumbnails lazily as they scroll into view (`willDisplay`) and drop the image
   when they scroll away. Click an item → `canvasViewController.reveal(page:)`. The current page follows
   `viewport.currentPage`. Hidden on whiteboards (UI_SPEC §5). Visible state stored in UserDefaults
   `kallio.mac.pagesVisible` (default false). View → Show Pages / Hide Pages (⌥⌘2) and the bar's Pages button
   toggle it (`togglePagesSidebar:`); `validateMenuItem` sets the title.
5. **Item menu** (right-click on a thumbnail), titles exactly: `Insert page before`, `Insert page after`,
   `Duplicate page`, `Delete page…`, separator, `Move page up`, `Move page down`, separator, `Page paper…`.
6. **Drag to reorder** inside the list (`NSCollectionView` drag and drop with a private pasteboard type
   `com.studyszn.kallio.page-index`), multiple selection with ⌘/⇧-click; ⌫ on selected items asks once and deletes
   them (`deletePages`, one undo step).
7. **Paper sheet** (`PaperPickerView` in an `NSHostingController` presented as a sheet on the window): title
   `Page paper`; rows `Style` (XoppCore `templateStyles`: Plain, Lined, Ruled, Graph, Dotted, title-cased), `Colour`
   (`templateColors` labels), `Size` (`paperSizes` labels); buttons `Cancel` and `Apply` (default). Pre-selects the
   current page's style and colour. Disabled for PDF pages (`changePagePaper` returns nil: show the menu item
   disabled when the current page's background is a PDF or image).
8. **Undo/redo** of any of these goes through the existing InkController path (structural steps re-layout the canvas
   already); the sidebar reloads on `structureDidChange` (observe a notification `CanvasViewController.didChangeStructure`
   that you post from `structureDidChange(pages:)`, or a callback property).

## Tests (`MacTests/PageActionsTests.swift`, model-level with a recording `push`)
- A 3-page `blankLinedDocument`-based model (insert pages to reach 3): insert after page 0 → 4 pages, returns 1,
  one push; undo through `History` restores 3 pages.
- duplicate page 1 → page 2 has the same layer/element counts as page 1.
- delete the only page of a 1-page model → returns nil, no push.
- move up of page 0 → nil; move down of page 0 → returns 1 and the old page 0 object is now at index 1.
- `move([0, 2], to: 3)` on 4 pages gives the expected order (compute it with the XoppCore function and assert the
  page object order).
- `setPaper(at: 0, style: "graph", color: <first templateColors id>, size: nil)` → true; again with the same values →
  false.

## Screenshots (look at each; fix clipping)
With card 005's shot harness: `-kallioShot App/Resources/three-pages.pdf <out>` plus a new `-kallioShowPages` flag that
opens the sidebar: light and dark at 1024×700 into `kallio-qa/reports/phase9-shots/mac/007-pages-{light,dark}.png`.

## Build and test commands (through the queue; `H`, `DD` from the task message)
1. `KALLIO_DD="$DD" "$H" mac-build scripts/build-mac.sh`
2. `"$H" mac-test perl -e 'alarm 900; exec @ARGV' xcodebuild -project Xournal.xcodeproj -scheme KallioMac
   -destination 'platform=macOS' -derivedDataPath "$DD" -jobs 4 test -test-timeouts-enabled YES
   -default-test-execution-time-allowance 60 -only-testing:KallioMacTests/PageActionsTests`
3. The two screenshots.
4. iPad build: `"$H" ipad-build xcodebuild -project Xournal.xcodeproj -scheme Xournal -destination
   'generic/platform=iOS Simulator' -derivedDataPath "$DD" -jobs 4 -quiet build CODE_SIGNING_ALLOWED=NO`

## Done means
All pass; screenshots unclipped; one PR `Mac: Pages sidebar and page actions (card 007)`, ending with
`🤖 Generated with [Claude Code](https://claude.com/claude-code)`. Don't merge.

## Amendments (card check, binding)
I1. **Thumbnails share the canvas preview path (replaces rule 3).** Render at `PagePreviewStore.pixelWidth` (320 px)
    with `RasterPriority.sidebarThumbnail` through the same job ids the canvas uses; add to `CanvasViewController`
    `var onPreviewStored: ((Int, CGImage) -> Void)?` (called whenever a preview lands) and
    `func requestThumbnail(page: Int) -> CGImage?` (returns the cached image if current, else queues the job and
    returns nil); keep the sidebar's visible thumbnail ids in a set the canvas unions into `keep` before
    `cancel(idsNotIn:)`. The sidebar reloads visible items on `onPreviewStored`, after the PDF opens
    (`openPDF` completion), on `structureDidChange`, and on notebook reload/revert.
I2. **Colours:** add `static let accent = color(light: 0x2F62E6, dark: 0x3B6BF0)` to `Palette`; layer border colours
    are resolved in `updateLayer()`/`viewDidChangeEffectiveAppearance()` inside
    `effectiveAppearance.performAsCurrentDrawingAppearance`.
I3. **PageActions never shows UI.** Add `@discardableResult func delete(_ indexes: [Int]) -> Int?` (`deletePages`).
    The callers show the confirmation as a sheet (`beginSheetModal`): `Delete page <n>?` or `Delete <k> pages?`,
    `You can undo this.`, destructive `Delete`, `Cancel`. `movePages` returns `PageMove?`; `move(_:to:)` passes
    `destination` straight through as a gap index `0...count` (NSCollectionView `.before` drop index), pushes
    `move.step`, returns `move.at`. Test: `move([0, 2], to: 3)` on `[p0, p1, p2, p3]` returns 1 and the order is
    `[p1, p0, p2, p3]` (if XoppCore disagrees, assert XoppCore's documented result and say so in the PR).
I4. **No `isReadOnly`** in this card (it may not exist yet). `validateMenuItem`: `deletePage:` off when ≤ 1 page;
    `togglePagesSidebar:` off with no notebook or on a whiteboard (title Show/Hide Pages); `choosePaperStyle:` off
    with no notebook, on a whiteboard, or when the current page's background isn't `.solid`; insert/duplicate off with
    no notebook or on a whiteboard. Add the five selectors to `EditorWindowController.editorActions`.
I5. **Current page:** add `var onCurrentPageChange: ((Int) -> Void)?` to `CanvasViewController` (called where it
    sets `viewport.currentPage`). Stored preference `kallio.mac.pagesVisible` is separate from effective visibility
    (`pref && notebook != nil && !isWhiteboard`): hiding on a whiteboard never writes the preference.
I6. **NSCollectionView:** `PageThumbnailItem` overrides `loadView()` (`view = NSView()`); item size = 120 pt wide,
    height from the page's aspect (+ 18 pt for the number); async thumbnails check the item still shows that page.
    Subclass `NSCollectionView` for `keyDown` (Delete 51 / Forward Delete 117 → delete selected) and `menu(for:)`
    (hit-test `indexPathForItem(at:)`, act on the clicked index; disable Delete when ≤ 1 page, Move up at 0, Move down
    at the end, Page paper… for non-`.solid`). Drag: `registerForDraggedTypes`, `setDraggingSourceOperationMask(.move,
    forLocal: true)`, force `.before` in `validateDrop`, read all items in `acceptDrop`. The current-page outline is
    separate from the selection.
I7. **Paper sheet:** current colour id = `templateColors.first { $0.color == rgba }?.id ?? "white"`; size pre-selects
    the `paperSizes` entry within 0.5 pt of the page, or none for a custom size, and passes `size: nil` unless the
    user picked one; fixed frame width; `Cancel` `.cancelAction`, `Apply` `.defaultAction`.
I8. **After an action**, the caller calls `canvasViewController.reveal(page:)` with the returned index (the layout
    reload keeps the old centre). `pages` for `pushStructure`: `[index]` for paper, `[]` for list changes.
I9. **Shots:** add `Mac/Support/LaunchArgs.swift` to the files; `-kallioShowPages` calls a non-persisting
    `EditorViewController.showPagesSidebarForShot()`.
