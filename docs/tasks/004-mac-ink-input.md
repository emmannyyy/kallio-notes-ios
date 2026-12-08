# 004 — Mac ink: pen and highlighter input, wet ink, commit, undo/redo, tablet pressure

Phase 9, Lead M. **Hard card (low-latency input + rendering): Sonnet 5.5.** Needs cards 002, 003 and PR #129
(`EditorState`) merged. Card 005 (editor bar) may land before or after this card; this card must not depend on it.
Speed is the owner's top requirement: pen latency as low as the platform allows, no allocation churn in the pen path,
no lag on a dense page.

> **The "Amendments" section at the end of this card overrides any rule above that it contradicts.**

## Shared rules (read first)
- Clean-room rule: read only this repo's current working tree, the files named here, `kallio-qa/PHASE9.md`,
  `kallio-qa/briefs/phase9-mac-design.md`, `kallio-qa/cleanroom/specs/stroke-input.md` and public Apple
  documentation. Never open Xournal++ or Rnote source, the `kallio-notes-macos`, `-linux`, `-windows` forks, any
  folder named `kallio-qa/wt/macos*`, `wt/linux*`, `wt/windows*`, `wt/ios*`, or `~/Desktop/All Repos/xournal-ios`.
  Never read git history before commit `f164ddf`.
- Work only in your clone (path in the task message). Branch from `origin/master`.
- Every build, test and app run goes through the queue, in the foreground:
  `"/Volumes/Regular Files/Repos/kallio-qa/bin/kallio-heavy" <label> <command...>`. Add
  `-test-timeouts-enabled YES -default-test-execution-time-allowance 60` to every `xcodebuild test`.
  DerivedData only under `/Volumes/Regular Files/Repos/kallio-qa/tmp/`. Quit the app inside the same command.
- `project.yml` + `xcodegen generate`, never the `.xcodeproj`. No licence files, no secrets. Commit only your paths,
  no `git stash`. End commits with the trailer in the task message.
- Don't touch `XoppCore/Format/`, `XoppCore/Model/`, `Packages/XoppKit/Sources/KallioKit*` (Lead F),
  `Mac/Toolbar/`, `Mac/Sidebar/` (other cards).

## Port from (iPad, current tree)
`App/Canvas/CanvasInk.swift` (`inkBegan`/`inkMoved`/`inkEnded`/`inkCancelled`, `commit`, `refreshTiles`,
`holdOverlayUntilTiles`, `finishInk`, `applySquiggle`, `squiggleCheck`, `setPenDown`, `performUndo`/`performRedo`,
`repaintAffected`, `makeAnchor`), `App/Canvas/WetInkView.swift` (the `WetInkSurface` implementation: one backing
store in device pixels, dirty-rect invalidation, hand-off layer), `App/Canvas/PencilSampling.swift`. The shared
logic is already in `KallioEditor`: `InkInputPipeline`, `InkSample`, `StrokeAnchor`, `InkGeometry`, `InkFinish`,
`SquiggleCheck`, `WetInkSurface`, `CommitCoordinator`, `TileLayerController.appendStroke`, `PageRasterizer`,
`PerfCounters`. Card 003's PR notes (in `Mac/Canvas/CanvasViewController.swift`) tell you how to get page points,
`pageFrame(_:)`, `pageDidChange(_:)`, `mountedPages`, `tilePixelScale`.

## Files
| File | What |
|---|---|
| `Mac/Canvas/MacWetInkView.swift` | flipped, layer-backed, viewport-sized view implementing `WetInkSurface` |
| `Mac/Canvas/InkController.swift` | NSEvent → `InkSample` → `InkInputPipeline` → commit; undo/redo |
| `Mac/Canvas/InkEventMapping.swift` | pure helpers (tested): event kind, pressure, timestamps, eraser end |
| `Mac/Canvas/CanvasDocumentView.swift` | route mouse/tablet events to `InkController`; single-key tool shortcuts |
| `Mac/Canvas/CanvasViewController.swift` | pen-down freeze of refresh; `growBoard` for whiteboards; hooks |
| `Mac/Document/EditorViewController.swift` | give the canvas the window's `EditorState` (only the wiring line) |
| `Mac/Document/EditorState.swift` | only `canUndo`/`canRedo` if missing (rule 6) |
| `Mac/Support/Bench.swift` | add `pen` and `export` sections |
| `MacTests/InkEventMappingTests.swift`, `MacTests/InkCommitTests.swift` | tests |

## Types and signatures
```swift
// InkEventMapping.swift (pure, no AppKit view state)
enum InkPointer: String { case mouse, pen, eraser }       // tablet pen tip, tablet eraser end, mouse/trackpad
enum InkEventMapping {
    /// `.pen` for tablet point events from a pen tip, `.eraser` when `pointingDeviceType == .eraser`
    /// (from the last tablet proximity event), else `.mouse`.
    static func pointer(subtype: NSEvent.EventSubtype, proximityDevice: NSEvent.PointingDeviceType?) -> InkPointer
    /// Tablet pressure 0…1 → the pipeline's pressure (nil for the mouse; the pen then draws at its width).
    static func pressure(_ raw: Float, pointer: InkPointer) -> Double?
    /// NSEvent.timestamp (seconds since boot) → InkSample.time (milliseconds).
    static func milliseconds(_ timestamp: TimeInterval) -> Double
}

// InkController.swift
final class InkController {
    init(canvas: CanvasViewController, state: EditorState, wet: MacWetInkView)
    func mouseDown(_ event: NSEvent) -> Bool       // true when ink handled it (pen or highlighter tool, or eraser end)
    func mouseDragged(_ event: NSEvent)
    func mouseUp(_ event: NSEvent)
    func cancel()                                  // Escape, window resign key, tool change mid-stroke
    func undo(); func redo()
    var canUndo: Bool { get }; var canRedo: Bool { get }
}
```

## Behaviour (numbered rules)
1. **Which tools ink here:** `.pen` and `.highlighter`. Other tools ignore left-drag in this card (eraser, select,
   text, shapes, laser come later). The tablet's eraser end (`pointingDeviceType == .eraser`, tracked from
   `tabletProximity` events) is ignored in this card except that it must not draw ink.
2. **Sampling.** On `mouseDown` on a page (`canvas.pagePoint(fromWindow:)`; a press on the desk outside every page
   does nothing), set `NSEvent.isMouseCoalescingEnabled = false` until `mouseUp`, so a 240 Hz tablet delivers every
   point. Each `mouseDragged` becomes one `InkSample` (`x`, `y` in page points from `canvas.point(fromWindow:onPage:)`,
   `time` from rule `milliseconds`, `pressure` from rule `pressure`). Pass samples with `pipeline.move(coalesced:
   [sample], predicted: [])` (AppKit has no predicted points). Pointer string to the pipeline: `"pen"` for a tablet
   pen, `"mouse"` otherwise; pressure then follows the iPad rule (only the fountain pen uses pressure; the ballpoint,
   the default, keeps an even width).
3. **Wet ink.** `MacWetInkView` covers the scroll view's visible area (a sibling above the clip view, frame =
   `scrollView.contentView.frame`, autoresizing), flipped, `wantsLayer = true`, no hit testing
   (`hitTest` returns nil). It owns one `CGContext` backing store in device pixels (`bounds × backingScaleFactor`),
   reallocated only when the size or scale changes, and draws only the dirty rectangle the pipeline reports
   (`invalidatePixels`) into its layer via `layer.contents` or `setNeedsDisplay(rect)` + `draw(_:)`; choose the faster
   one and say which in the PR. The `StrokeAnchor` is built like the iPad's `makeAnchor`: `pageFrame:
   canvas.pageFrame(i)`, `zoom: magnification`, `contentOffset: visibleRect.origin × magnification`, `screenScale:
   backingScaleFactor`. Highlighter compositing (`setHighlighterCompositing`) uses multiply like the iPad. The wet
   stroke appears in the same event cycle as the drag (no `DispatchQueue.main.async` between event and draw).
4. **Pen-down freeze.** While a stroke is down, the canvas's refresh loop does not re-plan or evict tiles
   (iPad `setPenDown`); a scroll or zoom during a stroke cancels the stroke first (`cancel()`).
5. **Commit.** On `mouseUp`: `pipeline.end(...)` → `InkFinish`. `.stroke`: commit through `CommitCoordinator`
   (`commit(pageIndex:stroke:layer:append:renderNow:clearWet:holdWet:)`) exactly as the iPad's `commit` does: append
   the stroke into the visible tiles with `TileLayerController.appendStroke`; tiles it missed are re-rendered
   (`rasterizer.renderTileImage` + `setImage`) before the wet ink is cleared, so the stroke never blinks. Then
   `notebook.noteEdit()`. Delay the page preview refresh like the iPad (don't re-render the whole page per stroke).
   `.squiggle`: the iPad's squiggle-to-erase (`applySquiggle`, enabled unless UserDefaults `PrefKeys.squiggle` is
   `"0"`).
6. **Undo/redo.** `CommitCoordinator(document: notebook.model, history: notebook.history)`; rebuild it when the
   notebook reverts (card 003 reloads the canvas then). `undo:`/`redo:` selectors are implemented on
   `CanvasDocumentView` (first responder) and call `InkController.undo()/redo()`, which repaint only the affected
   pages (`repaintAffected` / `canvas.pageDidChange`), call `notebook.noteEdit()` (or `.changeUndone` /
   `.changeRedone` with `updateChangeCount`), and set `state.canUndo` / `state.canRedo` after every commit,
   undo and redo. If `EditorState` has no `canUndo`/`canRedo` yet, add exactly `var canUndo = false` and
   `var canRedo = false` to it (card 005 adds the same two lines; when rebasing keep one copy). `validateMenuItem` enables Undo/Redo from
   `canUndo`/`canRedo`.
7. **Whiteboards.** On a whiteboard, a stroke near the edge grows the board like the iPad (`Whiteboard` helpers in
   XoppCore); add `CanvasViewController.growBoard()` that extends the layout without remounting every page.
8. **Single-key tool shortcuts** (iPad parity), in `CanvasDocumentView.keyDown` with no modifiers and only when the
   document view is first responder: `p` pen, `h` highlighter, `e` eraser, `s` / `v` / `r` select, `t` text, `a`
   shapes, `l` laser (set `state.tool`). Escape cancels a stroke in progress.
9. **Settings that change ink:** `state.penType`, `state.stabilizer`, colour, width, line style (dashes via
   `dashesFor`) are read at pen down; changing them never affects a stroke in progress.
10. **No allocation per event** in the pen path beyond what `InkInputPipeline` does: reuse sample arrays, no
    string formatting, no `print`, no logging per event.
11. **Benchmark** (`Bench.swift`): add `pen`: on a dense page (generate 2,000 strokes of 60 points on page 1 of the
    bench notebook before timing), synthesise a 240 Hz stroke of 2 seconds (480 `NSEvent.mouseEvent(... .leftMouse
    Dragged ...)` created up front, with pressure via `tabletPoint` subtype if possible, otherwise mouse events)
    and feed them through `CanvasDocumentView.mouseDown/Dragged/Up` directly. Report `pen.event_p50_ms`,
    `pen.event_p95_ms`, `pen.event_max_ms` (main-thread time per event incl. the wet draw), `pen.commit_ms`
    (mouseUp until the stroke is in the tiles and the wet layer is clear). Add `export_ms` using
    `NotebookExport.benchmarkExport` if card 008 has merged (else skip with `"export": "card 008 not merged"`).
    Targets: `event_p95_ms` < 2, `event_max_ms` < 8, `commit_ms` < 16.

## Tests
- `InkEventMappingTests`: `pointer(subtype: .tabletPoint, proximityDevice: .pen)` → `.pen`; with `.eraser` →
  `.eraser`; `.mouseEvent` subtype → `.mouse`; `pressure(0.5, .pen)` → 0.5; `pressure(0.5, .mouse)` → nil;
  `pressure(-1, .pen)` → 0 (clamped), `pressure(2, .pen)` → 1; `milliseconds(1.5)` → 1500.
- `InkCommitTests` (no window needed: drive `InkInputPipeline` + `CommitCoordinator` against a model the way
  `InkController` does, through an `InkController` initialiser you can test, or test the commit helper you factor
  out): a 20-sample stroke on page 0 of `blankLinedDocument()` adds exactly one stroke element to the editing layer
  with the state's colour and width; undo removes it and `canRedo` becomes true; redo restores it; the page
  `revision` increases on commit and on undo; a highlighter stroke has `tool == .highlighter`.
- A smoke check: `-kallioSmoke` still prints ok for `doc.xopp`.

## Build and test commands (through the queue; `H`, `DD` from the task message)
1. `KALLIO_DD="$DD" "$H" mac-build scripts/build-mac.sh`
2. `"$H" mac-test xcodebuild -project Xournal.xcodeproj -scheme KallioMac -destination 'platform=macOS'
   -derivedDataPath "$DD" -jobs 4 test -test-timeouts-enabled YES -default-test-execution-time-allowance 60
   -only-testing:KallioMacTests/InkEventMappingTests -only-testing:KallioMacTests/InkCommitTests`
3. Release bench: `KALLIO_DD="$DD" "$H" mac-build-rel scripts/build-mac.sh Release`, then
   `"$H" mac-bench "<app>/Contents/MacOS/Kallio Notes" -kallioBench "/Volumes/Regular Files/Repos/kallio-qa/tmp/mac-bench-004.json"`
4. iPad build: `"$H" ipad-build xcodebuild -project Xournal.xcodeproj -scheme Xournal -destination
   'generic/platform=iOS Simulator' -derivedDataPath "$DD" -jobs 4 -quiet build CODE_SIGNING_ALLOWED=NO`
5. Look at the result: a scripted run (e.g. a DEBUG `-kallioInkDemo <out.png>` that draws three synthetic strokes,
   one pen, one fountain-pen with varying pressure, one highlighter over text, then captures the window like
   card 005's shot harness or `layer.render(in:)`), and LOOK at the PNG: strokes must match the iPad's look (round
   caps, no gaps, highlighter multiply).

## Done means
All commands pass; the benchmark meets the pen targets or the PR explains the gap with numbers; one PR
`Mac: pen and highlighter ink, wet ink, undo (card 004)` with the bench JSON and the demo PNG path, ending with
`🤖 Generated with [Claude Code](https://claude.com/claude-code)`. Don't merge.

## Do not touch
See shared rules. No eraser, select, text or shapes behaviour (later cards).

## Amendments (card check, binding)
E1. **EditorState ownership.** `EditorViewController` gets `let editorState = EditorState()` and passes it to the
    canvas/ink controller (card 005 adds the same property; when rebasing keep one). Tools are `EditorTool`
    (`.shape` singular). Shortcut keys fire only when
    `event.modifierFlags.intersection([.command, .control, .option, .shift]).isEmpty`.
E2. **Exact shared API.** `StrokeAnchor(pageIndex:pageFrame:zoom:contentOffset:screenScale:pageWidth:pageHeight:)`
    (all 7). `pipeline.begin(pageIndex:pageWidth:pageHeight:tool:color:width:dashes:sample:view:clip:penType:
    stabilizer:pointer:)` with `tool: DrawingTool` (XoppCore: `.pen`/`.highlighter`), `dashes: dashesFor(style,
    width:)`, `view: InkGeometry.inkView(anchor:)`, `clip: InkGeometry.pageClip(anchor:)`. `end(sample:squiggle:)`
    with `SquiggleCheck(enabled:elements: editingLayer(page).layer.elements, measure: measureTextBox)`. Make
    `CanvasViewController.backingScale` internal and use it (not `window.backingScaleFactor`) everywhere, so
    `-kallioBenchScale` stays consistent. Clamp sample points to `0...pageWidth`, `0...pageHeight`
    (`canvas.point(fromWindow:onPage:)` is deliberately unclamped).
E3. **Canvas hooks to add** (`CanvasViewController`): `var penDown: Bool` (while true: no re-plan, no eviction, and
    tile landings in `install` don't trigger refresh/evict; on `false` do one refresh); `func renderTilesNow(page:
    indexes:) -> [TileIndex]` (synchronous `renderTileImage` + `setImage(..., backdrop: rasterizer.backdrops.epoch,
    revision: snapshot revision, transaction: false)`; returns indexes it could not render); an
    `onTileInstalled: ((Int, TileIndex) -> Void)?` callback from `install` so held wet ink can be released when its
    tiles land (with a 1 s timeout fallback); `func schedulePreviewRefresh(page:)` that refreshes the page preview
    ~0.5 s after the last commit instead of on every stroke. Wet ink is NOT drawn into `MacPageLayers.overlay`
    (leave it unused).
E4. **TileAppend fix (shared, benefits the iPad too):** in `Packages/XoppKit/Sources/KallioEditor/TileAppend.swift`,
    when some crossed tiles missed, return `missed` = every crossed tile index (the missed ones AND the ones in
    `updates`), so the caller re-renders or holds all of them; today the updated-but-not-installed tiles are dropped
    and part of the stroke blinks out after the wet ink clears. Add a `TileAppendTests` case: a stroke crossing a
    ready tile and a not-ready tile returns both indexes in `missed`. Run `KallioEditorTests` and the iPad build.
E5. **Commit paths (rule 5, all three):** `needsTiles` → keep the wet ink, refresh, release on tile landing;
    `missed.count <= 4` → `renderTilesNow`, clear if nothing pending else hold; `> 4` → hold
    (`releaseOverlay(drawFinal: true)`, release on landing or 1 s timeout, `handOffHeldInk` at next pen down).
E6. **Wet view.** `MacWetInkView` lives inside `CanvasScrollView`, above the clip view and below the scrollers;
    its frame is synced to `scrollView.contentView.frame` in `CanvasScrollView.tile()` and the controller's
    `viewDidLayout`; `clipsToBounds = true`; `hitTest` returns nil. Draw with `setNeedsDisplay(dirtyRectInPoints)` +
    `draw(_:)` (`wantsLayer = true`, `layerContentsRedrawPolicy = .onSetNeedsDisplay`), drawing in y-down device
    pixels by scaling the context by `1 / backingScale` like the iPad's `WetInkView`; do NOT keep a full-viewport
    `CGContext` and push `makeImage()` into `layer.contents` per event (copy-on-write of ~20 MB per event).
    Highlighter multiply on macOS: `layerUsesCoreImageFilters = true` and
    `layer.compositingFilter = CIFilter(name: "CIMultiplyBlendMode")` (the iOS string doesn't work). `handOff(render:)`
    draws into a sibling `heldLayer` below the wet layer, cleared by `clearHeld()` on scroll, zoom and release.
E7. **Coalescing and proximity.** Restore `NSEvent.isMouseCoalescingEnabled = true` in one cleanup path used by
    `mouseUp`, `cancel()`, document close and `deinit`. Track proximity with
    `NSEvent.addLocalMonitorForEvents(matching: .tabletProximity)` (removed in `deinit`); clear it when
    `!isEnteringProximity`. `pointer(subtype: .tabletPoint, proximityDevice: nil)` → `.pen`;
    `pointer(subtype: .mouseEvent, proximityDevice: .eraser)` → `.mouse`. While drawing, also handle
    `tabletPoint(with:)` events (pressure changes without motion) as samples. Space-pan and middle-button pan are
    checked before ink in `mouseDown`. The eraser end returns `true` from `mouseDown` (swallowed) without arming a
    stroke or touching coalescing.
E8. **Scroll/zoom during a stroke** (bounds change, magnify start, wheel zoom, resize, menu zoom/page jumps):
    `cancel()` the stroke and clear any held ink.
E9. **Undo and dirty state.** `NotebookDocument.hasUndoManager = false` (override) so AppKit's empty undo manager
    never takes ⌘Z. `CanvasDocumentView: NSMenuItemValidation` with `@objc func undo(_ sender: Any?)` /
    `redo(_ sender: Any?)`; `EditorWindowController.supplementalTarget(forAction:sender:)` also forwards `undo:`/
    `redo:` to the canvas when the first responder is not a text view. Don't call `noteEdit()` from
    `coordinator.onEdit`; call `updateChangeCount(.changeDone)` on commit/squiggle, `.changeUndone` after an undo that
    happened, `.changeRedone` after a redo that happened.
E10. **Whiteboard growth** mirrors the iPad's `growBoardIfNeeded`: `Whiteboard.roomFor(pageWidth:pageHeight:view:)` on
    the current visible rect in page points, `page.growOpenSize`, update the document view frame and page 0's layer
    frame inside a disabled-actions `CATransaction` without remounting or moving the clip origin; called from
    `refresh()` when not pen-down, not live-magnifying, not wheel-zooming.
E11. **Benchmark (replaces rule 11's method).** Synthetic `NSEvent.mouseEvent` can't carry a tablet subtype, so
    give `InkController` an internal entry point `feed(locationInWindow:timestamp:pointer:pressure:phase:)` used by
    both the event handlers and the bench/demo. Sequence: after card 003's measurements, add 2,000 strokes of 60
    points to page 0 (0-based), `pageDidChange(0)`, reveal page 0 and wait until its visible tiles are ready; then
    feed 480 samples at 240 Hz timestamps (`start + i/240`) along a smooth open curve crossing 2–4 tiles, calling
    `wetView.displayIfNeeded()` inside each timed step; time `commit_ms` from the up event until the wet view has no
    ink and the page's tiles are ready. Assert page 0's stroke count grew by exactly 1. Report `pen.wet_draws`,
    `pen.incremental_commits`. `-kallioInkDemo` uses the same entry point, inserts a text box before the
    highlighter stroke, is skipped by `applicationShouldOpenUntitledFile`, and clears change counts before quitting.
E12. **Test fixes.** `stroke.tool == "highlighter"` (String); a highlighter stroke's alpha is `0x7f`, compare RGB.
    Headless tests use a non-zero surface (`MacWetInkView(frame: 800×600)` or a stub `WetInkSurface`) and samples
    more than 0.3 pt apart. `pressure(_:pointer:)` labels; extra cases: NaN/∞ → nil, `.eraser` → nil, and the two
    `pointer` cases in E7.
