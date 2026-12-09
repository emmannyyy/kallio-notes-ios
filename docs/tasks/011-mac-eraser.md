# 011 — Mac eraser: whole stroke, split stroke, highlighter only, tablet eraser end

Phase 9, Lead M. Needs card 004 (PR #147: `CanvasInputHandler`, `InkController.push`, `CanvasViewController.repaint`)
merged. Port of the iPad's `App/Canvas/EraserController.swift` (read it in full: it is 189 lines) to an AppKit input
handler. Speed target: `kallio-qa/specs/performance-targets.md` T5 (p95 ≤ 2 ms per eraser move on a dense page).

> **The "Amendments" section at the end of this card overrides any rule above that it contradicts.**

## Shared rules (read first)
- Clean-room rule: read only this repo's current working tree, the files named here, the hub specs and public Apple
  documentation. Never open Xournal++ or Rnote source, the `kallio-notes-macos`, `-linux`, `-windows` forks, any
  folder named `kallio-qa/wt/macos*`, `wt/linux*`, `wt/windows*`, `wt/ios*`, or `~/Desktop/All Repos/xournal-ios`.
  Never read git history before commit `f164ddf`.
- Work only in your clone. Branch from `origin/master`. Every build, test and app run goes through
  `"/Volumes/Regular Files/Repos/kallio-qa/bin/kallio-heavy" <label> <command...>` in the foreground, with
  `-test-timeouts-enabled YES -default-test-execution-time-allowance 60` on `xcodebuild test` and
  `perl -e 'alarm 900; exec @ARGV' …` around runs. DerivedData under `kallio-qa/tmp/`.
- `project.yml` + `xcodegen generate`. No licence files, no secrets, commit only your paths, no `git stash`.
- Don't touch `Packages/` at all, `Mac/Toolbar/`, `Mac/Sidebar/`, `Mac/Settings/`, `Mac/Document/` (another card works
  there). If the SSD (`/Volumes/Regular Files`) stops responding, stop and report; don't retry in a loop.

## Files
| File | What |
|---|---|
| `Mac/Canvas/EraserController.swift` | `final class EraserController: CanvasInputHandler` |
| `Mac/Canvas/EraserRingView.swift` | the ring under the pointer (a `CAShapeLayer` in a non-hit-testing overlay view) |
| `Mac/Canvas/CanvasViewController.swift` | `attachInput`: create the eraser, add it to `documentView.inputHandlers` (eraser FIRST, ink second), install the ring overlay with `scrollView.installOverlays` like the wet ink |
| `Mac/Canvas/InkController.swift` | `mouseDown`: when the pointer is the tablet eraser end, return false (the eraser takes it) |
| `Mac/Support/Bench.swift` | `erase` section (rule 8) |
| `MacTests/EraserControllerTests.swift` | tests |

## Types and signatures
```swift
final class EraserController: CanvasInputHandler {
    init(canvas: CanvasViewController, state: EditorState, ink: InkController, ring: EraserRingView)
    /// Page points: the half-size passed to `eraseSample`, and the ring's radius (the iPad's 8.5).
    var width: Double = 8.5
    func mouseDown(_ event: NSEvent) -> Bool   // true when state.tool == .eraser, or the tablet eraser end is down
    func mouseDragged(_ event: NSEvent)
    func mouseUp(_ event: NSEvent)
    func cancel()
    func mouseMoved(at windowPoint: NSPoint?)  // ring follows the pointer while the eraser tool is active; nil hides it
    /// Test and bench entry: the same path as the mouse, in page points.
    func feed(page: Int, points: [CGPoint], phase: NSEvent.Phase)
}
```

## Behaviour (numbered rules)
1. **When it erases:** `state.tool == .eraser` with the left button, or the tablet's eraser end with any tool
   (`InkEventMapping.pointer(subtype:proximityDevice:) == .eraser`; read the proximity the same way
   `InkController` does, or ask `InkController` for its current proximity device: add a read-only property there).
2. **Each sample** (mouse down and every drag event) calls XoppCore's
   `eraseSample(document, pageIndex:, x, y, width, state.eraserMode, onlyTool: state.eraserHighlighterOnly ?
   DrawingTool.highlighter.rawValue : nil, startedOnTape: &startedOnTape)` with the point in page points
   (`canvas.pagePoint(fromWindow:)` at down; `canvas.point(fromWindow:onPage:)` after, on the same page as the
   down). Collect the returned edits for the whole drag and the strokes they removed or inserted (`dirty`), exactly
   as the iPad's `sample(_:document:)`.
3. **Repaint** at most once per display frame (like the iPad's `scheduleFlush`, `DispatchQueue.main.async`
   coalescing): `canvas.repaint(page:strokes: dirty, fromRevision:)`, then remember the page's new revision as the
   next `fromRevision` (iPad `flushNow`). On mouse up flush immediately.
4. **One undo step per drag:** on mouse up, if the drag produced edits, `ink.push(gestureEdits)` (InkController
   records it, updates the change count and the Undo button). A drag that erased nothing pushes nothing.
5. **Cancel** (Escape, scroll/zoom, window resign): the edits already applied stay applied and are pushed as one undo
   step (erasing is already visible; never leave model changes out of history).
6. **Ring:** while the eraser tool is active and the pointer is over a page, a ring of radius
   `width × magnification` (at least 1 pt) follows the pointer (track with an `NSTrackingArea` on the document view,
   `.mouseMoved`, `.activeInKeyWindow`, `.inVisibleRect`); stroke 1 pt `ink` colour at 60 % opacity, plus a 3 pt
   white halo under it (iPad `halo`/`ring`). Hide it when the tool changes or the pointer leaves the canvas. The
   cursor over the canvas is `NSCursor.crosshair` while the eraser tool is active.
7. **Modes:** `state.eraserMode` `.stroke` (Whole stroke) deletes whole strokes; `.standard` (Split stroke) cuts
   them (XoppCore does the geometry); `state.eraserHighlighterOnly` erases only highlighter strokes (card 005's
   eraser popover already edits these).
8. **Benchmark** (`Bench.swift`, new `erase` object): on page 0 with 5,000 strokes of 100 points (like
   `bench-dense`), feed 600 eraser moves (a slow zig-zag across the page, 2 pt apart) through `feed`, for each mode.
   Report `erase.stroke_p95_ms`, `erase.standard_p95_ms`, `erase.max_ms` (time per move: `eraseSample` + bookkeeping,
   not the async repaint), and `erase.corner_p95_ms` for 100 moves in an empty corner. Target T5: p95 ≤ 2 ms
   (ceiling 8 ms). If missed, report the numbers; do not change `Packages/` (a spatial index there is Lead F's).

## Tests (`MacTests/EraserControllerTests.swift`, no window: build the canvas the way `InkCommitTests` does)
- Whole stroke: a page with 3 strokes; erasing on stroke 2's middle point removes exactly stroke 2; `ink.canUndo`
  becomes true; undo brings it back (same point count).
- Split stroke: erasing the middle of a straight 20-point stroke leaves 2 strokes, together with fewer points than
  the original.
- Highlighter only: a pen stroke and a highlighter stroke crossing at one point; erasing there with
  `eraserHighlighterOnly = true` removes only the highlighter stroke.
- A drag over empty paper pushes no undo step (`canUndo` stays false).
- Tablet eraser end: with `state.tool == .pen`, a `feed` marked as the eraser end erases (expose the pointer kind in
  `feed`, e.g. `feed(page:points:phase:pointer:)`).

## Build and test commands (through the queue; `H`, `DD` from the task message)
1. `KALLIO_DD="$DD" "$H" mac-build scripts/build-mac.sh`
2. `"$H" mac-test perl -e 'alarm 900; exec @ARGV' xcodebuild -project Xournal.xcodeproj -scheme KallioMac
   -destination 'platform=macOS' -derivedDataPath "$DD" -jobs 4 test -test-timeouts-enabled YES
   -default-test-execution-time-allowance 60 -only-testing:KallioMacTests/EraserControllerTests
   -only-testing:KallioMacTests/InkCommitTests`
3. Release bench: `KALLIO_DD="$DD" "$H" mac-build-rel scripts/build-mac.sh Release`, then
   `"$H" mac-bench perl -e 'alarm 600; exec @ARGV' "<app>/Contents/MacOS/Kallio Notes" -kallioBench "/Volumes/Regular Files/Repos/kallio-qa/tmp/mac-bench-011.json"`
4. iPad build: `"$H" ipad-build xcodebuild -project Xournal.xcodeproj -scheme Xournal -destination
   'generic/platform=iOS Simulator' -derivedDataPath "$DD" -jobs 4 -quiet build CODE_SIGNING_ALLOWED=NO`

## Done means
All pass; the PR `Mac: eraser (card 011)` has the `erase` JSON against T5 and ends with
`🤖 Generated with [Claude Code](https://claude.com/claude-code)`. Don't merge.

## Amendments (card check, binding)
H1. **Files also changed:** `MacTests/InkCommitTests.swift`, `Mac/Canvas/CanvasDocumentView.swift`,
    `Mac/Canvas/CanvasScrollView.swift` only if needed. In `InkController`: make `proximityDevice`
    `private(set) var` (read it from the eraser; no second event monitor) and make `begin` return `false` for
    `pointer == .eraser` (remove the `swallowing` path); update `InkCommitTests` line ~157 to `XCTAssertFalse`.
H2. **feed signature:** `@discardableResult func feed(page: Int, points: [CGPoint], phase: InkPhase, pointer:
    InkPointer = .mouse) -> Bool` (`InkPhase` from `InkEventMapping.swift`; `.up` may pass empty points).
H3. **Expose** `private(set) var eraser: EraserController?` and the ring view on `CanvasViewController`. `mouseDown`
    returns `false` when there is no notebook or `canvas.pagePoint(fromWindow:)` is nil (a click on the desk never
    erases page 0).
H4. **Overlays:** replace the one `installOverlays` call with `scrollView.installOverlays([wet.heldView, wet, ring])`
    (it replaces the list; a second call would drop the wet view).
H5. **Pen-down during a drag:** set `canvas.penDown = true` at eraser down (capture `fromRevision` from the page
    BEFORE the first `eraseSample`) and `false` at up/cancel after the final flush and `ink.push`, so the frame
    refresh doesn't re-render the whole page between coalesced repaints.
H6. **Cancel differs from the iPad:** the Mac `cancel()` never reverts: it flushes, pushes the drag's edits as one
    step if any, sets `penDown = false`, hides the ring. Add `CanvasDocumentView.cancelActiveInput()` (cancels and
    clears `activeHandler`) and call it wherever `CanvasViewController` currently calls `ink?.cancel()` (wheel zoom,
    resize, scroll, pinch start, tool key, load/unload, reload, disappear).
H7. **Ring and cursor:** tracking area options `.mouseMoved, .mouseEnteredAndExited, .activeInKeyWindow,
    .inVisibleRect`; the ring also moves in `mouseDown`/`mouseDragged` (no `mouseMoved` during drags) and hides on
    up when the tool isn't the eraser; ring colour fixed dark `#1b1f2a` at 80 % over a 3 pt white halo (paper is white
    in dark mode too); both `CAShapeLayer`s use `NoAnimation.actions`; ring view `isFlipped = true`, `hitTest` nil.
    One helper returns the canvas's non-pan cursor (crosshair for the eraser tool, arrow otherwise) and is used by
    `resetCursorRects`, `setSpaceHeld(false)` and `endPan()`; when `state.tool` changes (observe it with a re-arming
    `withObservationTracking`), hide the ring and `invalidateCursorRects(for:)`.
H8. **Tests:** use an unshown window like `InkCommitTests` (not "no window"). Split-stroke test: 20 points 5 pt apart
    (`x = 40 + i × 5`, `y = 100`), erase at (87.5, 100): 2 pieces, total points < 20.
H9. **Bench:** run `erase` after export; populate a fresh extra page with 5,000 strokes × 100 points covering the
    zig-zag; time only the `.move` calls; `ink.undo()` between the `.stroke` and `.standard` runs and assert both
    runs changed strokes.
