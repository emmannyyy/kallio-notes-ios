# 012 — Mac selection: rectangle, lasso, move, resize, rotate, clipboard, restyle

Phase 9, Lead M. Needs card 004 (PR #147: `CanvasInputHandler`, `InkController.push`, `CanvasViewController.repaint`) merged. M1 scope: `SEL-01`…`SEL-08`, `CLP-01`…`CLP-04`, `IMG-05` (`FEATURE_CATALOGUE.md`). Shape edit handles (`SHP-12`…`SHP-17`) are deferred to M2.

> **The "Amendments" section at the end of this card overrides any rule above that it contradicts.**

## Shared rules (read first)
- Clean-room rule: read only this repo's current working tree, the files named here, the hub specs (`kallio-qa/PHASE9.md`, `kallio-qa/UI_SPEC.md`, `kallio-qa/FEATURE_CATALOGUE.md`, `kallio-qa/briefs/phase9-mac-design.md`) and public Apple documentation. Never open Xournal++ or Rnote source, the `kallio-notes-macos`, `-linux`, `-windows` forks, any folder named `kallio-qa/wt/macos*`, `wt/linux*`, `wt/windows*`, `wt/ios*`, or `~/Desktop/All Repos/xournal-ios`. Never read git history before commit `f164ddf`.
- Work only in your clone. Branch from `origin/master`. Every build, test and app run goes through `"/Volumes/Regular Files/Repos/kallio-qa/bin/kallio-heavy" <label> <command...>` in the foreground, with `-test-timeouts-enabled YES -default-test-execution-time-allowance 60` on `xcodebuild test` and `perl -e 'alarm 900; exec @ARGV' …` around runs. DerivedData under `kallio-qa/tmp/`.
- `project.yml` + `xcodegen generate` whenever files are added/removed (never hand-edit `Xournal.xcodeproj`). No licence files, no secrets, commit only your paths, no `git stash`.
- Don't touch `Packages/` at all, `Mac/Sidebar/`, `Mac/Settings/`, `Mac/Document/NotebookDocument*.swift`, `Mac/Document/EditorViewController.swift`, `Mac/Toolbar/EditorBar.swift`. If the SSD (`/Volumes/Regular Files`) stops responding, stop and report; don't retry in a loop.

## Reference files to read first (current working tree)
- `App/Canvas/SelectionController.swift` (selection flow, lifted sprite, handle/knob geometry, actions)
- `App/Canvas/SelectionChromeView.swift` (`SelectionHandle`, `selectionHandles(_:zoom:edges:)`, `snapSelectionAngle(_:)`, drawing)
- `App/Session/ClipboardService.swift` (private XML pasteboard type, PNG export, external text/image reads)
- `App/Tools/ImageInsertController.swift` (`createImage`, image sizing and normalisation capped at 2400 px)
- `Packages/XoppKit/Sources/XoppCore/Edit/Selection.swift`, `Transform.swift`, `TapeLayer.swift`, `Objects.swift`, `Geometry/HitTest.swift`, `Geometry/ElementBox.swift`
- `Packages/XoppKit/Sources/XoppRender/Page/PageSnapshot.swift`, `Page/PageRenderer.swift`, `Page/BitmapContext.swift`, `Text/TextMeasure.swift`
- `Packages/XoppKit/Sources/KallioEditor/KallioPalette.swift`, `TileLayerController.swift` (`NoAnimation`)
- `Mac/Canvas/CanvasViewController.swift`, `CanvasDocumentView.swift`, `CanvasScrollView.swift`, `InkController.swift`, `Mac/Document/EditorState.swift`, `EditorWindowController.swift`, `Mac/Toolbar/SelectPopover.swift`, `Mac/Toolbar/ColorPickerView.swift`

## Files
| File | What |
|---|---|
| `Mac/Canvas/SelectionController.swift` | `final class SelectionController: CanvasInputHandler` + selection actions |
| `Mac/Canvas/SelectionChromeView.swift` | viewport-sized overlay `NSView` + `SelectionHandle`, `selectionHandles`, `snapSelectionAngle` |
| `Mac/Canvas/MacClipboard.swift` | `NSPasteboard` service (`com.studyszn.xournal.elements` + PNG + external text/images) |
| `Mac/Canvas/CanvasViewController.swift` | attach `SelectionController`, install `SelectionChromeView`, `renderTilesNow(page:indexes:snapshot:)`, `tileIndexes(page:intersecting:)`, `repaint(page:boxes:fromRevision:)` |
| `Mac/Canvas/CanvasDocumentView.swift` | `cut:`, `copy:`, `paste:`, `delete:`, `selectAll:`, `duplicate:`, arrow nudge, Esc/Delete keys, right-click `menu(for:)` |
| `Mac/Document/EditorWindowController.swift` | forward `cut:`, `copy:`, `paste:`, `delete:`, `selectAll:` in `supplementalTarget` when `!(window?.firstResponder is NSText)` |
| `Mac/Document/EditorState.swift` | add `selectKeepWidth` and restyle callbacks (`onRestyleSelectionColor`, `onRestyleSelectionWidth`) |
| `Mac/Toolbar/SelectPopover.swift` | Lasso/Rectangle picker + `Keep width` toggle + 3 stroke width dots + `ColorPickerView` |
| `MacTests/SelectionControllerTests.swift` | unit tests for selection, sprite lift, move, resize, rotate, undo/redo, restyle, nudge |
| `MacTests/MacClipboardTests.swift` | unit tests for XML/PNG round-trip and external image/text paste |

## Types and signatures
```swift
// Mac/Canvas/MacClipboard.swift
final class MacClipboard {
    static let shared = MacClipboard()
    static let elementType = NSPasteboard.PasteboardType("com.studyszn.xournal.elements")
    init(pasteboard: NSPasteboard = .general)
    private(set) var elements: [Element] = []
    var pasteboardChanged: Bool { get }
    var hasExternalPasteContent: Bool { get }
    func store(_ elements: [Element])
    func clear()
    func pasteboardElements() -> [Element]?
    func externalImageData() -> (data: Data, width: Int, height: Int)?
    func externalText() -> String?
}

// Mac/Canvas/SelectionChromeView.swift
struct SelectionHandle { var id: String; var x: Double; var y: Double }
func selectionHandles(_ box: Box, zoom: Double, edges: Bool = true) -> [SelectionHandle]
func snapSelectionAngle(_ angle: Double) -> Double

final class SelectionChromeView: NSView {
    struct State {
        var pageFrame: CGRect = .zero
        var zoom: CGFloat = 1
        var rubber: (kind: String, points: [Pt])?
        var box: Box?
        var dx: Double = 0
        var dy: Double = 0
        var rotation: (cx: Double, cy: Double, angle: Double)?
        var scale: (sx: Double, sy: Double, ax: Double, ay: Double)?
    }
    weak var documentView: NSView?
    var state = State() { didSet { needsDisplay = true } }
}

// Mac/Canvas/SelectionController.swift
final class SelectionController: CanvasInputHandler {
    private(set) var selection: Selection?
    private(set) var passes = 0
    private(set) var rendersDuringDrag = 0
    private(set) var hasLiveSprite: Bool { get }
    init(canvas: CanvasViewController, state: EditorState, chrome: SelectionChromeView, clipboard: MacClipboard = .shared)
    func mouseDown(_ event: NSEvent) -> Bool
    func mouseDragged(_ event: NSEvent)
    func mouseUp(_ event: NSEvent)
    func cancel()
    func clear()
    func viewportChanged()
    func documentChanged()
    func selectAll()
    func copy()
    func cut()
    func paste()
    func duplicate()
    func delete()
    func nudge(dx: Double, dy: Double)
    func recolor(_ color: Rgba)
    func restyleWidth(_ width: Double)
    /// Test entry (bypasses NSEvent, uses page points directly).
    func feedDrag(page: Int, from: CGPoint, to: CGPoint, lasso: Bool)
    func feedMove(page: Int, from: CGPoint, to: CGPoint, targetPage: Int? = nil)
    func feedResize(page: Int, handleId: String, to: CGPoint)
    func feedRotate(page: Int, radians: Double)
}
```

## Behaviour (numbered rules)
1. **Input ordering & activation (`CanvasViewController.attachInput`):**
   - `documentView.inputHandlers` runs `[eraser, selection, ink].compactMap { $0 }` (or `[selection, ink]` if `eraser` from card 011 is not yet merged).
   - `SelectionController.mouseDown` returns `false` unless `state.tool == .select` and `canvas.pagePoint(fromWindow: event.locationInWindow)` hits a page.
   - Install `SelectionChromeView` as the top viewport overlay in `scrollView.installOverlays(...)`, preserving `wet.heldView`, `wet`, and any `ring` (from card 011) below it.
   - Observe `state.tool` via re-arming `withObservationTracking` (or inside `CanvasViewController` / `onToolKey`): whenever `state.tool != .select`, cancel any active drag and call `clear()`.
2. **Selecting (`SEL-01`, `SEL-02`, `SEL-03`):**
   - Slop in page points: `8 / max(Double(canvas.scrollView.magnification), 0.15)`.
   - On `mouseDown` on `page` at `(x, y)` inside `selection`:
     1. Check rotate knob (`(box.midX, box.maxY + 34 / zoom)` within `12 / zoom` pt) → `rotate` drag.
     2. Check 8 resize handles (`selectionHandles(box, zoom: zoom)`; hit radius `12 / zoom` outside box, `min(12 / zoom, minW_or_H / 4)` inside) → `resize` drag.
     3. Check `boxContains(box, x, y)` or any selected element's expanded box → `move` drag.
   - Otherwise start a rubber band (`lasso` if `state.selectLasso` else `rect`).
   - On `mouseUp` of a rubber band: call XoppCore's `dragSelection(pageModel, pageIndex: page, area: area, start: Pt(x: x0, y: y0), slop: slop, measure: measureTextBox)`. (If travel < 3 screen pt and `tapSelection` finds a tape strip or element, select it cleanly; `dragSelection` already falls back to `tapTarget` when area is empty.)
   - On `mouseUp` of a tap (no drag movement past 3 screen pt) on an existing selection: re-run `tapSelection`; if another element on a different index/layer is hit, switch selection to it.
   - `selectAll()`: selects all non-`unknown` elements on the editing layer of `canvas.viewport.currentPage`.
3. **Live sprite during move, resize, rotate (`SEL-04`, `SEL-05`, `SEL-06`):**
   - Wait for 3 screen points of pointer travel before lifting the sprite (so clicks don't re-render tiles).
   - On lift: cancel queued page renders (`canvas.rasterizer.cancelPage(sel.pageIndex)`), compute `region = expandBox(box, 12)`, render ONLY the selected elements into a `CALayer` (`sprite`, `contentsGravity = .resize`, `actions = NoAnimation.actions`, `zPosition = 100`) using `PageRenderer.render(..., paintBackground: false)` into a `BitmapContext` sized up to 8 MP total (same scale cap formula as iPad `lift`), add `sprite` to `canvas.documentView.layer` in document coordinates (`pageFrame.minX + region.minX`, `pageFrame.minY + region.minY`).
   - Immediately re-render the covered tiles on `sel.pageIndex` via `canvas.renderTilesNow(page: sel.pageIndex, indexes: tileIndexes, snapshot: PageSnapshot(page: page, omitting: sel.layerIndex, indexes: Set(sel.indexes)))`.
   - During `mouseDragged`: update ONLY `sprite.frame` / `sprite.transform` (zero `CATransaction` implicit animation, zero tile renders — `rendersDuringDrag` must remain `0`).
   - Move: if the pointer moves onto another page (`canvas.pagePoint(fromWindow:)` returns a valid `targetPage != live.target`), track `live.target = targetPage` and update `chrome.state.pageFrame = canvas.pageFrame(targetPage)` + document-relative `dx/dy` so cross-page moves work smoothly across gaps.
   - Resize: preserve aspect ratio on corner handles (`nw`, `ne`, `se`, `sw`), axis-only on edge handles (`n`, `s`, `e`, `w`), minimum floor `4` pt; draw scaled box in `chrome`.
   - Rotate: compute angle delta around selection box centre; call `snapSelectionAngle` (15° snap within 4°, bypassed if `.option` modifier is held? Keep `snapSelectionAngle` by default and bypass only if `.option` is held).
4. **Commit & cancel:**
   - Guard all mutating operations (`move`, `resize`, `rotate`, `delete`, `cut`, `paste`, `duplicate`, `nudge`, `recolor`, `restyleWidth`) when the document is read-only (`canvas.notebook?.isReadOnly == true` once card 010 merges, or helper `var isReadOnly: Bool` defaulting false if not present). Selection and `copy()` still work on read-only documents.
   - On `mouseUp` after lift: drop `sprite`, apply the XoppCore edit (`rotateSelection`, `scaleSelection(..., options: ScaleOptions(keepWidth: state.selectKeepWidth))`, `moveSelectionToPage`, or `moveSelection`), push onto `canvas.ink?.push(edits)` (1 undo step), repaint old + new bounding-box tiles on affected page(s) via `canvas.repaint(page:boxes:fromRevision:)` (add this helper on `CanvasViewController` using `tileIndexes` + `stampRevision` + `renderTilesNow` + `pageDidChange`!), increment `passes += 1`, and refresh chrome.
   - On `cancel()` (Esc, scroll, zoom, window resign, tool switch): if `sprite` is lifted, drop `sprite` and restore the omitted tiles (`renderTilesNow(page:indexes:snapshot: PageSnapshot(page: page))`), leaving the model untouched (`canUndo` unchanged).
5. **Chrome drawing (`SelectionChromeView`):**
   - Installed as a viewport-sized overlay (`isFlipped = true`, `hitTest` returns `nil`) in `scrollView.installOverlays`.
   - Converts document coordinates `(state.pageFrame.minX + px, state.pageFrame.minY + py)` to overlay coordinates via `self.convert(docPt, from: documentView)`.
   - Uses `KallioPalette.accent.cgColor(dark: isDark)` for stroke/fill and `1.5 pt` dashed box (`[6, 4]`), `4 pt` radius (`8×8` pt) white-filled accent-stroked corner/edge handles (side handles shown when side ≥ 44 screen pt), and a `5.5 pt` radius accent rotate knob `34 pt` below bottom-centre.
6. **Clipboard, Cut/Copy/Paste/Duplicate/Delete, External paste (`CLP-01`..`04`, `IMG-05`):**
   - `MacClipboard.store(_:)`: serialise `<clipboard>...</clipboard>` via `elementToNode` + `serializeXml` under `MacClipboard.elementType` AND render a PNG (`PageRenderer.render(..., paintBackground: false)` + `NSBitmapImageRep.representation(using: .png, properties: [:])`) under `NSPasteboard.PasteboardType.png`.
   - `copy()`: copies `copySelection(model, sel)` into `clipboard.store(...)`.
   - `cut()`: `copy()`, then `delete()`.
   - `delete()`: calls `deleteSelection`, pushes `edits` via `ink.push(edits)`, repaints affected box, clears `selection`.
   - `duplicate()`: calls `duplicateSelection`, pushes `[result.edit]`, repaints before/after boxes, selects `result.selection`.
   - `paste()`:
     1. If `!clipboard.pasteboardChanged && !clipboard.elements.isEmpty`, or `clipboard.pasteboardElements() != nil`: paste elements onto `canvas.viewport.currentPage` via `pasteClipboard` (incrementing `boardUses`), switch tool to `.select`, select newly pasted elements.
     2. Else if `clipboard.externalImageData()` returns `(data, w, h)`: create `.image(ImageBox(kind: .image, matrix: nil, legacy: LegacyFrame(...), payload: PayloadRef(XmlText(data.base64EncodedString()))))` sized up to `80%` of page (or `65%` of viewport on whiteboard) centered in the visible rect on `currentPage`, insert via `insertElements`, push via `ink.push([edit])`, switch tool to `.select`, select the inserted image (`IMG-05`). (Must enforce `isDecodableImageSize` and `cappedImagePixels(..., maxEdge: 2400)`.)
     3. Else if `clipboard.externalText()` returns non-empty string: create text via `placedText(x:y:text:font: "Sans", size: 12, color: black)` near visible centre on `currentPage`, insert via `insertElements`, push via `ink.push([edit])`, switch tool to `.select`, select it.
   - `MacClipboard.pasteboardChanged`: `pasteboard.changeCount != storedChangeCount`.
7. **Keyboard shortcuts, context menu & Edit menu (`CanvasDocumentView`, `EditorWindowController`):**
   - `CanvasDocumentView` implements `@objc func cut(_:)`, `copy(_:)`, `paste(_:)`, `delete(_:)`, `selectAll(_:)`, `duplicate(_:)`, forwarding to `selection`.
   - `validateMenuItem` enables `cut:` / `copy:` / `delete:` / `duplicate:` when `selection?.selection != nil`; `paste:` when `!clipboard.elements.isEmpty || clipboard.hasExternalPasteContent`; `selectAll:` when `state.tool == .select && !currentPageElements.isEmpty`.
   - `CanvasDocumentView.keyDown`:
     - Delete (`keyCode == 51`) or Forward Delete (`keyCode == 117`): if `selection?.selection != nil`, delete it.
     - Escape (`keyCode == 53`): if `activeHandler != nil`, cancel drag; else if `selection?.selection != nil`, `selection?.clear()`.
     - Arrow keys (`keyCode` 123 Left, 124 Right, 125 Down, 126 Up): if `selection?.selection != nil`, nudge `±1 pt` (or `±10 pt` when `.shift` is held) in one undo step per key event.
   - `CanvasDocumentView.menu(for event: NSEvent) -> NSMenu?`: right-click menu with `Cut`, `Copy`, `Paste`, `Duplicate`, separator, `Delete` (or just `Paste` if nothing selected and clipboard has content).
   - `EditorWindowController.supplementalTarget`: forward `cut:`, `copy:`, `paste:`, `delete:`, `selectAll:` to `documentView` only when `!(window?.firstResponder is NSText)`.
8. **Restyle & `SelectPopover` (`SEL-05`, `SEL-08`):**
   - `EditorState`: add `var selectKeepWidth = false`, `@ObservationIgnored var onRestyleSelectionColor: ((Rgba) -> Void)?`, `@ObservationIgnored var onRestyleSelectionWidth: ((Double) -> Void)?`.
   - `CanvasViewController.attachInput` wires `state.onRestyleSelectionColor` → `selection.recolor(_:)` and `state.onRestyleSelectionWidth` → `selection.restyleWidth(_:)`.
   - `SelectPopover`: keep Lasso / Rectangle radio group, add `Toggle("Keep width", isOn: $state.selectKeepWidth)`, a row of the 3 width dot buttons from `defaultPenPresets.sizes` (calling `state.onRestyleSelectionWidth?(size)`), and `ColorPickerView(color: state.penColor)` (calling `state.onRestyleSelectionColor?($0)`). Keep popover width compact (`240` pt).

## Tests (`MacTests/SelectionControllerTests.swift` and `MacTests/MacClipboardTests.swift`)
- Use an unshown `NSWindow` like `InkCommitTests`, and `NSPasteboard.withUniqueName()` (calling `releaseGlobally()` in `tearDown`) so tests never touch the system pasteboard.
- `testRectangleAndLassoSelectAndTapFallback`: draw 3 strokes at `(50,50)–(80,80)`, `(150,150)–(180,180)`, `(300,300)–(330,330)`. Rectangle around first two → `selection?.indexes` has count 2. Lasso around third only → count 1.
- `testMoveLiftsSpriteWithZeroTileRendersAndOneUndoStep`: select stroke 0, `feedMove` by `(40, 25)` → `rendersDuringDrag == 0`, `passes == 2` (lift + commit), stroke points shifted by `(40, 25)`, `ink.canUndo == true`; `undo()` restores original coordinates.
- `testResizeWithAndWithoutKeepWidth`: select stroke width 2.0, `feedResize` handle `"se"` to double size with `selectKeepWidth = false` → stroke width scales; undo, set `selectKeepWidth = true`, resize → stroke width stays 2.0.
- `testRotate15DegreeSnapAndUndo`: rotate near 90° (`1.56` rad, within 4° of `π/2`) → snaps to `π/2`; undo restores original points.
- `testCopyCutPasteDuplicateDeleteAndArrowNudge`: `copy`, `paste` → adds cloned strokes nudged `+12, +12`; `duplicate` → adds offset copy; `nudge(dx: 10, dy: 0)` → shifts by 10; `cut` → copies and removes; `delete` removes and undo restores.
- `testRecolorAndRestyleWidth`: `recolor(red)` and `restyleWidth(3.5)` change selected strokes in 1 undo step each.
- `testCancelDuringLiftRestoresTilesAndModel`: lift sprite via `mouseDown` + `mouseDragged`, call `cancel()` → model coordinates unchanged, `canUndo == false`, `hasLiveSprite == false`.
- `MacClipboardTests`: `store([stroke])` writes `MacClipboard.elementType` + PNG; `pasteboardElements()` parses back equal stroke; writing an external PNG onto the unique pasteboard makes `externalImageData()` return non-nil capped ≤ 2400 px; writing external text makes `externalText()` return that string.

## Build and test commands (through the queue; `H`, `DD` from the task message)
1. `KALLIO_DD="$DD" "$H" mac-build scripts/build-mac.sh`
2. `"$H" mac-test perl -e 'alarm 900; exec @ARGV' xcodebuild -project Xournal.xcodeproj -scheme KallioMac -destination 'platform=macOS' -derivedDataPath "$DD" -jobs 4 test -test-timeouts-enabled YES -default-test-execution-time-allowance 60 -only-testing:KallioMacTests/SelectionControllerTests -only-testing:KallioMacTests/MacClipboardTests -only-testing:KallioMacTests/InkCommitTests`
3. iPad build: `"$H" ipad-build xcodebuild -project Xournal.xcodeproj -scheme Xournal -destination 'generic/platform=iOS Simulator' -derivedDataPath "$DD" -jobs 4 -quiet build CODE_SIGNING_ALLOWED=NO`
4. Popover screenshots (`-kallioOpenPopover select`, 1024×700 light and dark) into `/Volumes/Regular Files/Repos/kallio-qa/reports/phase9-shots/mac/012-select-{light,dark}.png` and inspect them for clipping.

## Done means
All build/test commands pass, screenshots are inspected and unclipped, one PR `Mac: selection and clipboard (card 012)` ending with `🤖 Generated with [Claude Code](https://claude.com/claude-code)`. Don't merge.

## Do not touch
`Packages/` at all, `Mac/Sidebar/`, `Mac/Settings/`, `Mac/Document/NotebookDocument*.swift`, `Mac/Document/EditorViewController.swift`, `Mac/Toolbar/EditorBar.swift`, licence files.

## Amendments (card check, binding)
J1. **Repaint API & ordering.** On `CanvasViewController`, keep `renderTilesNow(page:indexes:)` backwards-compatible by adding `snapshot: PageSnapshot? = nil` (`let snap = snapshot ?? PageSnapshot(page: model.pages[index])`), and add:
    - `func tileIndexes(page index: Int, intersecting box: Box) -> [TileIndex]` (pad `box` by 8 pt on each side, filter `record.scale > 0`).
    - `func repaint(page index: Int, boxes: [Box], fromRevision: Int)` (when `boxes` is empty, render all `records.keys`; otherwise compute the union of `tileIndexes(page:intersecting:)`, call `layers.tiles.stampRevision(model.pages[index].revision, from: fromRevision, except: hit)`, and call `renderTilesNow(page: index, indexes: Array(hit))` — do NOT call `pageDidChange` inside `repaint`).
    For every mutating selection edit (`commitLive`, `delete`, `duplicate`, `paste`, `nudge`, `recolor`, `restyleWidth`), capture `beforeRevision` (for both pages on cross-page moves) BEFORE mutating the model, call `canvas.repaint(page:boxes:fromRevision:)` FIRST, and THEN call `canvas.ink?.push(edits)`. Pad `restyleWidth`'s repaint box by `width * 2`.
J2. **Lift freeze, `passes` count & no-op restore.** Set `canvas.penDown = true` when lifting the sprite and `false` after commit or cancel (so `refresh()` / `growBoard()` cannot render tiles mid-drag). Increment `passes += 1` both on lift AND on commit (so lift + commit gives `passes == 2`). Record the lifted `tileIndexes` in `live`; on `cancel()` OR on a no-op `mouseUp` (move ≤ 0.4 pt on same page, zero angle, or unit scale where `page.revision` did not advance), drop the sprite and synchronously restore those omitted tiles with `renderTilesNow(page: sel.pageIndex, indexes: liftedIndexes, snapshot: PageSnapshot(page: page))`.
J3. **Sprite coordinates & animations on `documentView.layer`.** Wrap every `sprite` frame/bounds/anchorPoint/position/transform mutation in `CATransaction.begin(); CATransaction.setDisableActions(true); defer { CATransaction.commit() }` (`NoAnimation.actions` does not cover `transform` or `anchorPoint`). Compute `placeAnchor` in document coordinates (`pageFrame(sel.pageIndex).origin + (ax, ay)` and `docRegion`). During a move drag, if `canvas.pagePoint(fromWindow:)` returns `nil` (pointer in inter-page gap or off-page), fall back to `canvas.point(fromWindow: event.locationInWindow, onPage: live.target)` so the sprite keeps moving smoothly; position it at `pageFrame(live.target).origin + region.origin + (live.dx, live.dy)`.
J4. **`SelectionChromeView` viewport coordinates & scroll redraw.** `SelectionChromeView` draws in viewport (screen) points — do NOT divide line width (`1.5`), dash (`[6, 4]`), handle radii (`4` / `3`), knob offset (`34`), or knob radius (`5.5`) by `zoom`. Set `wantsLayer = true`, `clipsToBounds = true`, `layerContentsRedrawPolicy = .onSetNeedsDisplay`, `layer?.actions = NoAnimation.actions`, override `viewDidChangeEffectiveAppearance()` to set `needsDisplay = true`, and resolve `KallioPalette.accent.cgColor(dark: isDark)` in `draw(_:)`. In `SelectionController.viewportChanged()`, if a drag/rubber is active call `cancel()`, else update `chrome.state.zoom` and `chrome.state.pageFrame` AND explicitly set `chrome.needsDisplay = true` (plain scrolling does not change `pageFrame` or `zoom`). Call `selection?.viewportChanged()` from `CanvasViewController` on `boundsDidChange`, `onWheelZoom`, `magnifyWillStart`, `magnifyDidEnd`, `viewDidLayout`; call `selection?.clear()` on `reloadLayout()` and `selection?.documentChanged()` on `unload()`/`load()`.
J5. **Off-page handles & desk click.** In `SelectionController.mouseDown`, if `state.tool == .select` and a selection is active on `sel.pageIndex`, check the rotate knob and resize handles using `canvas.point(fromWindow: event.locationInWindow, onPage: sel.pageIndex)` BEFORE rejecting `pagePoint(fromWindow:) == nil` (so knobs/handles overhanging the page edge remain grabbable). If a click lands on the desk without hitting a handle/knob, call `clear()` and return `false`.
J6. **`MacClipboard` fixes.**
    - Store `private var storedChangeCount: Int?` (nil until `store(_:)` runs), so `pasteboardChanged` is `storedChangeCount != pasteboard.changeCount` (avoids false `false` on `NSPasteboard.withUniqueName()` which starts at `0`).
    - In `store(_:)`, call `pasteboard.clearContents()` before `setData`, cap the PNG bitmap scale (`min(2.0, (4_000_000 / max(area, 1)).squareRoot())`), and set `storedChangeCount = pasteboard.changeCount` last.
    - `pasteboardElements()` must NOT gate on `elements.isEmpty` (otherwise `store` + `pasteboardElements()` in `MacClipboardTests` returns `nil`); parse `pasteboard.data(forType: Self.elementType)` directly.
    - `externalImageData()` reads `.png`, `NSPasteboard.PasteboardType("public.jpeg")`, and `.tiff`, checks header pixel dimensions via `CGImageSourceCopyPropertiesAtIndex` against `isDecodableImageSize`, decodes upright and capped ≤ 2400 px via `CGImageSourceCreateThumbnailAtIndex` (`kCGImageSourceCreateThumbnailWithTransform: true`, `cappedImagePixels`), and returns PNG data + pixel dimensions.
    - Track `lastBoardChangeCount` in `SelectionController` so `boardUses` resets when a new copy lands from another window.
    - For external image/text paste, `canvas.visibleRect` (`scrollView.contentView.bounds`) is already in zoom-1 document points — do NOT divide by `magnification`.
J7. **Keyboard modifiers, Undo/Redo sync, Context menu.**
    - In `CanvasDocumentView.keyDown`, arrow keys on macOS always include `.numericPad` and `.function`: guard arrows and Delete (`51`)/Forward Delete (`117`) with `event.modifierFlags.intersection([.command, .control, .option]).isEmpty` (never `modifierFlags.isEmpty`), and use `.shift` for `±10 pt`.
    - In `CanvasDocumentView.undo(_:)` and `redo(_:)`, return early if `selection?.hasLiveSprite == true` (`UND-03`), otherwise call `selection?.syncAfterHistoryChange()` (clear if any index is invalid/out-of-bounds, else refresh chrome) after `ink?.undo()`/`redo()`.
    - In `CanvasDocumentView.menu(for:)`, return `nil` if nothing is selected and nothing is pasteable; set `item.target = self` so validation and actions work even when focus is in a sidebar.
    - Validate `paste:` with `(!clipboard.pasteboardChanged && !clipboard.elements.isEmpty) || clipboard.hasExternalPasteContent`.
J8. **Cross-card hooks (`010`, `011`, `013`).**
    - Do NOT reference `notebook?.isReadOnly` unless Card 010 is already merged; add `var isReadOnly: Bool { false }` on `CanvasViewController` (wired to `notebook?.isReadOnly == true` once 010 merges) and check `canvas.isReadOnly`.
    - Keep one `scrollView.installOverlays([wet.heldView, wet, /* ring if present, */ chrome])` call in `attachInput`, expose `private(set) var selection: SelectionController?` and `private(set) var selectionChrome: SelectionChromeView?` on `CanvasViewController`, and add `CanvasDocumentView.cancelActiveInput()` (matching Card 011 H6) called wherever `CanvasViewController` currently calls `ink?.cancel()`.
    - Add synchronous `func onToolChange(_ handler: @escaping (EditorTool) -> Void)` on `EditorState` (fired from `tool.didSet` when `tool != oldValue`) instead of `withObservationTracking`, so tool changes cancel/clear selection synchronously without async test races.
J9. **`SelectPopover` & Tests & Shots.**
    - Add `import XoppCore` to `SelectPopover.swift`; track `@State private var restyleColor: Rgba` (seeded from `state.penColor`) for `ColorPickerView` so the swatch ring/hex field reflect picked colours without mutating `state.penColor`; apply `.fixedSize(horizontal: false, vertical: true)` to prevent vertical clipping.
    - `feedDrag(page:from:to:lasso: true)` must emit a 4-corner closed loop around `(from, to)` (≥ 3 non-collinear points) so `pointInPolygon` / `indexesInLasso` succeeds.
    - Exact screenshot invocation uses `-kallioShot <docPath> <out.png>` (two positional arguments, e.g. `App/Resources/Sample/doc.xopp "/Volumes/Regular Files/Repos/kallio-qa/reports/phase9-shots/mac/012-select-light.png" -kallioSize 1024x700 -kallioAppearance light -kallioOpenPopover select`).
