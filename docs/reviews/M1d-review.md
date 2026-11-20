# M1d review (Fable, read-only, a0b632a..063e248..b4ab26e) — apply at the start of M1e

Read-only review. Nothing was built or run. Every finding below comes from reading the code; items marked "measure" need the first device session to confirm the size of the cost.

The simulator suite cannot see most of this: the replay path feeds `InkInputPipeline` directly and calls `displayIfNeeded()` after each sample, so it never goes through real touches, a real pen-up, or a scrolled page.

## Must-fix

1. **Strokes land in the wrong place once the page is scrolled** — `App/Canvas/CanvasInk.swift:285` and `:291`.
   `touch.preciseLocation(in: scrollView)` is in the scroll view's bounds space, which already includes `contentOffset` (bounds origin = content offset). `InkGeometry.pagePoint` (`InkInputPipeline.swift:40-41`) and `pageView(for:)` (`CanvasInk.swift:294-295`) then add `contentOffset` again. At offset 0 this is invisible, which is why `testFingerDrawUndoRedo` (page pinned to the top) passes. Scrolled down 1 000 pt, the stroke lands 1 000 pt lower, on the wrong page, or `pageView(for:)` returns nil and nothing is drawn.
   Fix: read the position in viewport space, `touch.preciseLocation(in: wetView)` in both places (`wetView.frame == scrollView.frame`). Leave the `+ contentOffset` maths as it is.
   Test: extend the finger-draw UI test to scroll two viewports first, draw, and assert the new stroke's first point (debug bridge last-stroke XML) is inside the visible page rect.

2. **Pen-up leaves a pending redraw that rebuilds the whole overlay with undefined pixels** — `CanvasInk.swift:240-243`, `InkInputPipeline.swift:109,134`, `WetInkView.swift:46,99-104`.
   `inkEnded` calls `pipeline.move(...)`, which calls `setNeedsDisplay`. Then `end()` sets `planner = nil` and the commit sets `layer.contents = clearPixel`. The needs-display flag is still set, so at the end of that same transaction Core Animation displays the layer again: it allocates a new viewport-sized backing store, calls `draw(_:)`, `render` returns at `guard let planner` without painting, and `clearsContextBeforeDrawing = false` means nothing cleared it. A fresh buffer is normally zero so this probably looks right, but it is undefined, and it puts a full-viewport allocation inside the no-blink transaction on every pen-up. In the hold path (overlay kept until tiles land) the same pending redraw leaves the tail rectangle showing whatever the back buffer held two frames ago.
   Also `begin()` calls `cancel()` → `clearInk()` (`InkInputPipeline.swift:75,129`), so every pen-down throws the backing store away again and the first frame of every stroke is a full-viewport allocate + clear. Handwriting is many short strokes, so this is the first-dot latency.
   Fix, all three together:
   - `InkInputPipeline.render`: `guard let planner else { context.clear(mustCover); return }`.
   - Stop swapping `layer.contents`. Track the union of every rectangle invalidated since pen-down (`inkBounds`). `clearInk()` sets `planner = nil` (via the pipeline), then `setNeedsDisplay(inkBounds)` and resets the filter and opacity. The redraw clears only that box, in the commit transaction. The backing store lives for the life of the view.
   - `inkEnded`: add the last coalesced samples to the draft without invalidating (a new `end(coalesced:sample:)`), except in the hold path, where one last frame without the predicted tail must be drawn. Keep the planner alive until the overlay is cleared so that frame can be drawn.
   - `begin()` must not call `clearInk()` when nothing is on the overlay.

3. **A stale tile can be stamped as current: ghost strokes after undo, lost strokes after a miss** — `App/Canvas/PageView.swift:63-98`, `TileLayerController.swift:73-78`.
   `appendStroke` takes any tile that has an image at the right scale and never checks `imageRevision`. `stampRevision` stamps every tile outside `except`, whatever revision it was at. Cases:
   - Undo a stroke crossing more than four tiles (a line across the page at zoom 2 crosses 8). `refreshTiles` (`CanvasInk.swift:308-320`) leaves those tiles for the queue. Draw anything before they land: un-crossed stale tiles get stamped current, crossed ones get the new stroke drawn on top of the undone one and stamped. The undone stroke stays on screen until the next zoom.
   - Stroke 1 misses a tile (mixed result at `PageView.swift:86-90` skips the tiles it could have updated too). Stroke 2 lands before the re-render: it is appended onto a bitmap without stroke 1.
   Fix: capture `let before = page.revision` in `CommitCoordinator.commit` before `insertStroke` (an empty page bumps twice through `ensureTopLayer`, so do not assume `revision - 1`) and pass it down. In `appendStroke` add `record.imageRevision == before` to the guard at `:76`; otherwise the tile is `missed`. Change `stampRevision(_:except:)` to `stampRevision(_:from:except:)` and stamp only records with `imageRevision == from`. Same in `refreshTiles` and `performRedo`.
   Test (`swift test` cannot reach this; UI test): replay long stroke, undo, replay a short stroke in the same run loop turn, force nothing, wait for settle: per-tile hashes equal a forced full re-render.

4. **Undo and redo are live while the pen is down** — `CanvasInk.swift:27-28,150,166`.
   Tool, width and colour are gated on `penDown`; undo and redo are not. A finger tap on Undo mid-stroke bumps the revision, `sync` returns early (pen down), and the pen-up append then hits case 3. Fix: `guard !penDown else { return }` at the top of `performUndo` and `performRedo`.

5. **The page can move under a frozen anchor** — `CanvasInk.swift:201-213,300-305`.
   Disabling the pan and pinch recognisers does not stop a deceleration that is already running, a rubber-band bounce, or a zoom bounce. Flick the page, put the pen down: the page keeps moving while the overlay maps with the pen-down offset. The ink is drawn in one place and committed in another.
   Fix: in `inkBegan`, before building the anchor: `scrollView.setContentOffset(scrollView.contentOffset, animated: false)`; if the offset is outside the scroll range, clamp it first; if `scrollView.isZoomBouncing`, `setZoomScale(clamped, animated: false)`. In `inkMoved`, if `scrollView.contentOffset != anchor.contentOffset || scrollView.zoomScale != anchor.zoom`, put both back inside `performWithoutEvents`.

6. **Held wet ink has no exit when the view moves, and a second stroke breaks it** — `CanvasViewController.swift:332-340`, `CanvasInk.swift:275-277`, `InkInputPipeline.swift:75`.
   The overlay is viewport-anchored. After pen-up the pan is enabled again. If the user scrolls while a hold is pending, the held ink floats over the moving page; if the held tiles scroll out of the spec set, their jobs are cancelled and the hold never ends. A new stroke during a hold calls `begin()` → `clearInk()` (held ink blinks out), then `install` calls `clearInk()` in the middle of the new stroke, and the second commit overwrites `wetHold`.
   Fix: (a) in the `scrollView.onEvent` closure, on `.scroll` or `.zooming` with `wetHold != nil`: clear the overlay and set `wetHold = nil`. (b) In `inkBegan` with a hold pending: move the overlay's current contents to a sibling `heldLayer` (`heldLayer.contents = wetView.layer.contents`, same frame, filter and opacity; a pointer hand-off), then start the new stroke on a clean overlay; `install` clears `heldLayer`. (c) A 1 s timeout that drops the hold.
   Note for M4i: with content on a layer above the active one, `canAppendStroke` is false for every stroke, so every pen-up takes this path and paints up to four full tiles on the main thread.

7. **The pinch tracker is not sound on a real device** — `App/Canvas/DocumentScrollView.swift:236-252`.
   It was added because XCUITest's pinch did not move `zoomScale`. On a device, `UIScrollView` does apply the pinch, but not as `start × gesture.scale` exactly: it starts after its own slop and it rubber-bands past the limits (`bouncesZoom = true`). Whenever the two differ by more than 0.02 (always at the limits, likely after the slop), the tracker calls `setZoomScale(_, animated: false)` and writes `contentSize` in the middle of the system's pinch. That re-zooms about the view centre instead of the fingers and fights the bounce: jitter and a jumping focal point. It also means the UI test passes even if production zoom is broken.
   Fix now: attach the tracker only under `-xwUITest` (`attachPinchTracker` guard). On the iPad, pinch with the tracker off; if it does not zoom, find the real cause (most likely a `contentSize` write during the zoom) and delete the tracker. Add a debug counter for "tracker applied a zoom" and assert it is 0 in a device session.

## Should-fix

- **Measure the whole display, not only `draw(_:)`** — `WetInkView.swift:106-114`. The 0.14 ms figure is the CG work. It leaves out what Core Animation does around it: for a partial `setNeedsDisplay(rect)` it flips to the other buffer and copies the untouched pixels forward. The overlay is the whole viewport (2388 × 1668 on the 11-inch; 16 MB at 8 bits, 32 MB if the store is the wide-colour 16-bit format UIKit picks on P3 screens). That copy is paid on every wet frame. Fix: give the view a `CALayer` subclass (`layerClass`) whose `display()` wraps `super.display()` in the signpost and the meter; log `context.bitsPerComponent` once; set `layer.contentsFormat = .RGBA8Uint` in `init`. In the first device session look in Time Profiler under `CA::Layer::display_if_needed` for `CABackingStoreUpdate_`, `CGBlt_copyBytes`, `vm_fault`. If the display p95 is over about 1.5 ms, split the overlay into a grid of about 512 pt cell layers that each draw their own dirty rect, so the copy touches one or two cells. Do that before thinking about Metal.
- **A full-page preview render is queued on every pen-up** — `CanvasViewController.swift:226-229,245-279` through `sync(.settled)` at `CanvasInk.swift:281`. The preview is keyed by revision, so each stroke misses the cache and enqueues a whole-page render at `.userInitiated`. A running job cannot be cancelled, so fast writing keeps a core busy. The snapshot it holds also makes the next `layer.elements.append` copy the element array. Fix: after a commit keep the old preview; refresh it 1 s after the last pen-up, or when the page leaves the viewport.
- **Pen-up does a full `sync`** — same call. It rebuilds specs, key strings and tile layers for every mounted page inside the pen-up turn. After a committed append only the stamp matters: skip `sync` when `result.committed` and nothing is held, and set `lastFrameKey`'s revisions so the next scroll does not think the page changed.
- **Wet ink is not clipped to the page** — `InkInputPipeline.swift:133-149`. Points are clamped but half the stroke width can hang over the page edge; tiles clip it, so the ink shrinks at pen-up. Clip the wet draw to the page rectangle in overlay pixels (add it to the `StrokeAnchor`).
- **Stroke should be cancelled when the canvas size changes** — `CanvasViewController.swift:96-97`. Rotation or a Split View resize mid-stroke leaves the planner with the old canvas size and the old anchor. If `penDown` and the bounds changed, toggle `strokeGesture.isEnabled` off and on (delivers `touchesCancelled`).
- **Finger-draws mode cannot scroll or pinch at all** — `CanvasInk.swift:75-79`, `StrokeGestureRecognizer.swift:37-51`. The recogniser begins on the first finger, so pan and pinch (which require it to fail) never run; a second finger is ignored. The web cancels the stroke when a second finger lands and hands over to pan/zoom. Do that in M1e with the palm rules: a second `.direct` touch within 150 ms and before 8 pt of ink sets the state to `.failed` and cancels the stroke. Also: the `require(toFail:)` links are never removed when the setting goes off; replace them with `gestureRecognizer(_:shouldRequireFailureOf:)` that reads `fingerDraws`.
- **`touches.first` when a pencil and a finger land in the same event** — `StrokeGestureRecognizer.swift:38`. Prefer the pencil touch.
- **Redo uses the current editing layer** — `CanvasInk.swift:173`. Return `(page, layerIndex, stroke)` from `peekRedoStrokes` and use the edit's own layer. It falls back correctly today, at the cost of a tile re-render.
- **Centring is frozen during a pinch** — `DocumentScrollView.swift:225-231`. Below fit width the page sticks to the left and jumps to the centre when the fingers lift. Writing `contentSize` during a zoom is the harmful part; try `updateCentering()` alone inside `scrollViewDidZoom` while zooming, on the device.
- **Pen landing inside the 140 ms after a pinch** — the anchor uses the new zoom but page origins are only snapped at settle, and tiles are the stale generation. Call `scrollView.snapPageOrigins()` in `inkBegan` before reading `pageView.frame`.
- **Tile bitmap format** — `BitmapContext` is RGBA (`premultipliedLast`). Check on the device with "Color Copied Images" that tile and appended images are not converted at commit. If they are, switch to BGRA (`premultipliedFirst | byteOrder32Little`).
- `WetInkPlanner.frame` walks every baked point each frame (`WetInkPlanner.swift:116`). About 15 µs at 5 000 points, so leave it; the 20-second scribble in the iPad check is the test. `shading.json` was never played: play it once and record the meter.

## Answers to the review questions

- **Coalesced and predicted touches**: handled correctly. All coalesced samples go into the draft, predicted samples are replaced on every delivery and never stored, and they are dropped at pen-up. Estimated properties are not handled (nothing reads force yet; M1e).
- **Main-thread work per touch**: small and constant apart from the items above. No debug publish and no `sync` on the move path.
- **Dirty rectangles**: one per delivery, tail-sized. Correct. The cost is outside `draw` (first should-fix).
- **Layer setup**: non-opaque, clear, screen scale, no implicit actions. `drawsAsynchronously` is off; keep it off, it adds a hand-off for a tiny path.
- **Gesture conflicts**: pencil never reaches pan or pinch (`allowedTouchTypes`), no touch delay, chrome is rejected. Problems are must-fix 5 and the finger-draws item.
- **120 Hz**: nothing needed. `CADisableMinimumFrameDurationOnPhone` is iPhone-only; an iPad delivers touches and commits at 120 Hz. There is no display link on the pen path. Low Power Mode caps the screen at 60 Hz, so the HUD must show it.
- **Pen-up**: the order is right and it is one transaction. The blink risks are must-fix 2, 3 and 6. Eight appended tiles is about 8 MB of copy plus upload on the main thread, estimated 2–4 ms on a device: fine, but put the commit time in the HUD.
- **Metal**: not needed for M1e. CG draws the tail in well under a millisecond. What Metal would buy is skipping the Core Animation commit hop (about one frame) and the backing-store copy. Fix must-fix 2, measure the display, try the cell grid, then run the camera test. Only if the gate in `docs/LATENCY.md` still fails does M6a's Metal surface come in. `WetInkSurface` is narrow enough to swap.

## M1e notes

Do must-fix 1–7 first. Number 1 blocks any device session.

**Pressure (`PencilSampling.swift`)**
- `pressure = touch.force / touch.maximumPossibleForce` for `.pencil`, `nil` for fingers. That is what Safari reports, so the web's curve and numbers carry over unchanged. Fountain: `fountainPressure`. Ball: `BeginOptions(pressure: false)`.
- The first Pencil sample often has force 0 or an estimate. `beginStroke` with 0 gives a zero-width first point, which `extendStroke` raises only while the stroke has one point. Check a fast tap and a fast stroke start on the device.
- Estimated force: implement `touchesEstimatedPropertiesUpdated` in `StrokeGestureRecognizer`. For each coalesced sample with `.force` in `estimatedPropertiesExpectingUpdates`, store `estimationUpdateIndex → (first point index, point count)`; `extendStroke` can add several interpolated points or none. On update, rewrite those points only if the first index is at or past the planner's `baked`, then invalidate their box. Add `WetInkPlanner.markStale(from:)` for that. Drop the map at pen-up. Predicted touches never go in the map.
- `finishStroke` needs the release sample's pressure; pass it.

**Stabiliser**
- Order per delivery: coalesced samples → stabiliser → `extendStroke`. The wet tail is: stabilised points, then the real pen position, then predicted samples. Predicted samples run through a copy of the stabiliser state, never the live one.
- Flush the stabiliser at pen-up before `finishStroke` so the stroke ends under the nib.
- The setting must be read at pen-down, not per sample.

**Palm rejection (`PalmGuard.swift` + `PalmGuardController.swift`)**
- Pure rules as table tests, per PLAN 2.6. Controller: gesture delegate `shouldReceive touch` on the scroll pan and pinch (quiet 300 ms after pen contact, `majorRadius × 2 ≥ 90`).
- Rollback: save `contentOffset` and `zoomScale` when a finger gesture begins. On pen-down, if `shouldRollBack`, restore both without animation before the anchor is built (this sits beside must-fix 5).
- Default "Finger draws" from `UIPencilInteraction.prefersPencilOnlyDrawing` until the user changes it; `xw.penSeen` is set on the first `.pencil` touch.
- Finger-draws mode: second finger cancels the stroke (should-fix above).
- A touch that was already down when the pen lands is a palm: it must not start a pan when the pen lifts.

**Hover (`HoverController.swift`)**
- `UIHoverGestureRecognizer` on the canvas. Hover is not contact: it must not start the 300 ms quiet time and must not disable pan or pinch. UI test: finger scroll right after a hover.
- Do not draw the hover ring through `WetInkView`; use its own small layer so a hover never dirties the overlay.

**Latency HUD (`LatencyHUD.swift`)**
- Per delivery record: touch age at handler entry (`CACurrentMediaTime() − newest coalesced timestamp`), coalesced count, delivery interval, display time (the `display()` wrapper), and touch-to-commit using `CATransaction.addCommitHandler(_:forPhase: .postCommit)`.
- Per pen-up record: commit time and tiles appended.
- Fixed ring buffers, no allocation on the pen path. Refresh the label at most twice a second and never during a stroke. Also show Low Power Mode and `UIScreen.maximumFramesPerSecond`.
- Expected on a ProMotion iPad: interval 8.3 ms, 2 coalesced samples per delivery. An interval of 16.7 ms means 60 Hz.

**iPad session order**
1. Draw at the top of page 1, then after scrolling to page 3 (must-fix 1).
2. Pinch with the tracker off (must-fix 7).
3. Flick, then pen down while it glides (must-fix 5).
4. Underline across the page, undo, write at once (must-fix 3).
5. Time Profiler on a 20-second scribble and on small handwriting (display cost, pen-down cost).
6. Highlighter over dark ink: same look wet and committed.
7. Camera test, three apps, numbers into `docs/LATENCY.md`.
