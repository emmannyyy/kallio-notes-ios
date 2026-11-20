# M1e review (Fable, read-only, 3eda877..43bb401..157faa9..28fe8f8) — apply before the first iPad session

Read-only review. Nothing was built or run. Line numbers are at commit `28fe8f8` (M2c work in the tree may have moved them). Items marked "device" cannot be settled from the code; they say what to look at on the iPad.

Two of the must-fix items below come from my own M1d notes, which were wrong against the web: the "rewrite only if not baked" rule for estimated force (item 1b) and "predicted samples go through a copy of the stabiliser" (item 3). The implementation followed the notes faithfully.

## M1d must-fix: did each one land?

| # | Item | Verdict |
| --- | --- | --- |
| 1 | Offset double-count | Landed. `inkSample` and `pageView(for:)` read `preciseLocation(in: wetView)` (`CanvasInk.swift:434,447`); the `+ contentOffset` maths is unchanged. |
| 2 | Overlay churn | Landed. `render` clears when there is no planner (`InkInputPipeline.swift:258-261`), `clearInk` redraws only `inkBounds` (`WetInkView.swift:133-145`), `begin` clears only when `hasInk`, pen-up stores the last samples without invalidating, the planner lives until `releaseOverlay`. |
| 3 | `imageRevision` | Landed. `appendStroke` checks `imageRevision == fromRevision` (`PageView.swift`), `stampRevision(_:from:except:)`, `before` captured in `CommitCoordinator.commit`, used in undo, redo and `refreshTiles`. A stale tile landing in `install` now asks again. Two strokes on one page in one undo group fall back to a re-render (safe direction). |
| 4 | Undo/redo while pen down | Landed (`CanvasInk.swift:216,235`). |
| 5 | Deceleration stop | Landed, with a new hole: see must-fix 5 below (the stop never reports "settled"). |
| 6 | Held ink | Landed: dropped on scroll/zoom, handed to `heldLayer` on a new stroke, 1 s timeout. Gap: a third stroke overwrites `heldHold` and the held bitmap (should-fix). |
| 7 | Pinch tracker gate | Landed: only under `-xwUITest`, with `pinchTrackerApplies` in the debug payload. |
| – | `display()` metering | Landed: `WetInkLayer.display()` wraps `super.display()`, `contentsFormat = .RGBA8Uint`, `WETBITS` logged once. |

## Must-fix

### 1. Estimated force: most corrections are thrown away

Four separate faults. On an Apple Pencil nearly every sample's force is an estimate, so this decides the stored line widths.

a. **Updates are filtered by object identity** — `StrokeGestureRecognizer.swift:91-95`.
   `for touch in touches where tracked == ObjectIdentifier(touch)`. UIKit documents matching by `estimationUpdateIndex`, not by object; the touches handed to `touchesEstimatedPropertiesUpdated` are not guaranteed to be the live touch object. If they are not, every update is dropped silently. The filter buys nothing: the index is already unique.
   Fix: `for touch in touches { onEstimate?(touch) }`.

b. **A correction for a baked point is dropped, so the saved stroke keeps the estimate** — `InkInputPipeline.swift:176`.
   `guard slot.first >= planner.bakedIndex else { return }`. `baked` is `count - 4` (`WetInkPlanner.tailK = 3`). At 240 Hz a correction arrives one or two frames later, 4 to 12 points back, so it is nearly always behind `baked`. The point's `z` is then never corrected in `draft.points`, which is what gets committed.
   Fix: delete the guard. `markStale(from:)` already lowers `baked` and unions the box, so the next frame redraws from that point. (My M1d note asked for this guard. It was wrong: the draft must always take the correction.)

c. **Slots are never freed during a stroke** — `InkInputPipeline.swift:91,327-335`.
   64 slots, `used` is only cleared at pen-down/up. After 64 estimated samples (about 0.27 s of ink) `rememberEstimate` finds no free slot and every later sample keeps its estimate.
   Fix: pass `final: Bool` into `updateEstimatedForce` (`!touch.estimatedPropertiesExpectingUpdates.contains(.force)` at `CanvasInk.swift:62-66`) and set `estimateSlots[i].used = false` when final. When no slot is free, overwrite the oldest (keep a rolling `nextSlot` index) instead of returning.

d. **A sample that stored no point rewrites someone else's point** — `InkInputPipeline.swift:180-182`.
   `count == 0` means the sample was dropped (under 0.3 pt, or zero pressure). `slot.first` is then the index of the next point, which belongs to a later sample. The correction is written onto it.
   Fix: `if slot.count <= 0 { if total == 1, planner.draft.points[0].z < z { planner.draft.points[0].z = z; planner.markStale(from: 0); invalidate() }; return }` (the same one-point thickening rule as `extendStroke`).

Add three counters to the HUD line: estimates remembered, updates received, updates applied. On the iPad "received" must be close to "remembered"; if it is 0, item a is the cause.

### 2. Finger draws is on by default and then one finger cannot scroll, and a resting palm draws

a. **Default** — `ToolState.swift:19-25`, and `penSeen` is saved but never read as a rule.
   "Only Draw with Apple Pencil" is off by default in iPadOS, so `prefersPencilOnlyDrawing` is false and Finger draws starts **on**. The owner's first touch with a finger draws a line instead of scrolling. The web's rule 1 (`fingerDraws(penSeen, allow)`) is ported in `PalmGuard.swift:68` but nothing calls it.
   Fix: when `fingerDrawsChosen` is false, `finger = !seen && !prefersPencilOnlyDrawing`. In `inkBegan` at `CanvasInk.swift:282-286`, when `penSeen` flips to true and `fingerDrawsChosen` is false, turn it off after this stroke (`pendingFingerOff = true`, applied in `inkEnded`/`inkCancelled` with `setFingerDraws(false, save: false)`, since `setFingerDraws` refuses while the pen is down).

b. **Pencil is ignored while a finger stroke is tracked** — `StrokeGestureRecognizer.swift:43-53`.
   With Finger draws on, the palm lands first and becomes the tracked stroke. The Pencil's `touchesBegan` hits `tracked != nil` and returns. The palm draws, the Pencil does nothing. The web (`rollBackTouch`) throws the finger stroke away and lets the pen draw.
   Fix: in that branch, before the second-finger check: if a `.pencil` touch is in `touches` and the tracked touch is `.direct`, call `onCancel?()`, set `tracked` to the pencil touch, reset `beganAt`/`beganPoint`/`inkMoved`, call `onBegin?(pencil, event)` and return (state stays `.changed`). Track the tracked touch's type in a stored `trackedIsPencil`.

c. **Finger strokes skip the palm rules** — `CanvasInk.swift:259-265`.
   `inkAccepts` never calls `rejectTouch`. In Finger draws mode a palm that lands just after the pen lifts, or a 90 pt contact, draws. The web applies `rejectTouch` to every touch before anything else (`Viewer.tsx:2136`).
   Fix: `if !pencil && palm.shouldReject(touch) { return false }` after the `fingerDraws` check.

d. **Two fingers only pinch if they land in the same event** — `StrokeGestureRecognizer.swift:45-51,73`.
   The first finger moves the recogniser to `.began` at once. Pan and pinch require it to fail, so they fail for this touch sequence the moment it begins; cancelling 20 ms later does not bring them back. On glass two fingers rarely land in one event. Also `state = .failed` after `.began` is not a legal transition.
   Fix: for a `.direct` first touch, call `onBegin` but leave `state` at `.possible` until the finger has moved 8 pt or 150 ms have passed (check in `touchesMoved`; then `state = .began`). A second finger before that: `onCancel?()`, `state = .failed`. After that point a second finger is ignored. Pencil keeps going to `.began` immediately. Where the stroke is already `.began`/`.changed`, use `.cancelled`, never `.failed`.

### 3. With a stabiliser, the predicted tail doubles back

`InkInputPipeline.swift:311-325`. The tail is `[stab.raw] + predicted pushed through a stabiliser copy`. The smoothed predictions trail the real nib (far behind it on Strong: inertia plus a 5-sample mean), so the wet line runs to the nib and then back. The web sends predicted samples raw: `extra = [stab.raw, ...predicted]` (`Viewer.tsx:2581-2590`).
Fix: `return [stab.raw] + samples.map { Sample(x: $0.x, y: $0.y, pressure: widthFactor($0.pressure)) }`, and delete `Stabilizer.copy()` (`Stabilizer.swift:95-104`). This also removes one object and two array allocations per touch delivery.

### 4. `palmTouches` can make a healthy finger stop scrolling

`PalmGuardController.swift:12,37,43-49,102-123`.
- It does nothing useful: `shouldReject` is only asked when a touch begins, and a touch that was down before the pen was already received. What actually drops that palm is `setPenDown(true)` disabling the pan and pinch (a recogniser does not pick up a touch that began while it was disabled).
- It leaks: `PalmTouchWatch` sets `.failed` when the first touch ends, after which UIKit sends it nothing until every touch has lifted. A palm is usually two or three contacts, so the others are never removed. `ObjectIdentifier` is a memory address, and a later `UITouch` can be allocated at the same address. That finger is then refused by pan and pinch for good.
Fix: delete `palmTouches`, `PalmTouchWatch`, the `event` parameter of `notePen`, and the loop in it (which also builds an `allTouches` set on every pen delivery). Keep `lastPenAt`. Add a UI or device check: palm down, pen stroke, pen up, palm still down then slides: the page must not move.

### 5. Pen down on a gliding page: the page never settles, and on a PDF the stroke can vanish at pen-up

`DocumentScrollView.swift:268-276`, `CanvasInk.swift:287-290`, `PalmGuardController.swift:55-58`.
`stopMotion` and the rollback both run inside `performWithoutEvents`, and a programmatic `setContentOffset` does not call `scrollViewDidEndDecelerating`. So `isSettled` stays false and no `.settled` sync runs. The last sync was a `.scroll` one; if it was fast, PDF pages were skipped (`CanvasViewController.swift:213`), so the area under the pen has no tile records. At pen-up `appendStroke` finds `crossed.isEmpty`, reports "committed", the overlay is cleared, and nothing on screen shows the stroke until the 1 s preview refresh. The page also stays on previews until the next scroll. This is step 3 of the iPad session.
Fix:
- `stopMotion()` returns `Bool`: `let moving = isDragging || isDecelerating || isZoomBouncing || !isSettled`; after the body, `if moving { isSettled = true }`; return `moving`.
- `inkBegan`: `let rolled = palm.rollBackIfNeeded(penAt:)` (hoist it out of the pencil-only `_ =`), `let stopped = scrollView.stopMotion()`, then `if rolled || stopped { markFrameDirty(); sync(.settled, refreshPreviews: false) }` before `setPenDown(true)`. `sync` already snaps page origins.
- Belt and braces in `PageView.appendStroke`: when `crossed.isEmpty` and `tiles.records.isEmpty`, return `committed: false` with no missed tiles and let the caller sync (`!appended` already triggers it if `clearWet` is not what sets `appended`; set `appended` from `result.committed` instead).
Test: UI test that flicks a PDF, starts the replay during the glide, and asserts `settled == true` and a tile hash change after pen-up.

## Should-fix

- **Zero-force first samples lose their position** — `InkInputPipeline.swift:297,303`. A Pencil sample with force 0 is dropped by the stabiliser and by `extendStroke`, even when it carries an estimate index and a real force is on its way. If the Pencil reports 0 for the first few samples, the start of every stroke is cut short. Device: log the first five forces of a few strokes. If zeros appear with `.force` expecting an update, store those samples with the last non-zero factor (or `fountainMin`) and let the update set the width.
- **Estimates on the last samples** — `end()` stores the pen-up coalesced samples with `recordEstimate: false` and clears the map; the recogniser has reset by the time late updates come. The last 2 to 8 points keep estimated widths. Acceptable for now (the last point is `NO_PRESSURE` anyway); note it in `PROGRESS.md`.
- **Rollback saves the wrong offset** — `PalmGuardController.swift:79-84`. (1) The offset is saved at pan `.began`, after the scroll view may already have moved by the first translation, and `startedAt` is the recognition time, not the touch-down time the web uses. Save offset, zoom and `startedAt` at the first finger's touch-down instead (a `shouldReceive` call with no gesture active is a good hook). (2) A pinch that begins after the pan overwrites the save and resets `moved`/`zoomed`. Only save when `gesture?.active != true`. (3) The web clears the gesture on every pen-down, rolled back or not; do the same after `rollBackIfNeeded`.
- **Palm size is only checked at touch-down** — `majorRadius` grows as a palm settles, so the 90 pt rule will catch fewer palms than on the web, where the same is true but Safari's first width is larger. Device: log `majorRadius` of palm contacts; tune `palmSize` if most are under 45.
- **Third stroke during a hold** — `CanvasInk.swift:292-296`. `heldHold = wetHold` overwrites an earlier `heldHold` and `handOff` replaces the bitmap, so stroke 1 blinks out until its tiles land. Make `heldHold` a union of tile sets and draw the new hand-off over the existing held bitmap. Matters once M4i puts every stroke on the hold path.
- **Debug work in the pen-up path** — `CanvasInk.swift:383`: `lastStrokeXML = strokeXML(stroke)` serialises every stroke before the commit, on the device too. Wrap the four `lastStroke…` lines in `if debug.uiTest`.
- **HUD** — `LatencyHUD.swift`. (1) Always installed and always visible (`CanvasViewController.swift:102`), at the same origin as `missingLabel` (`:587,590`). Put it behind a launch argument or a debug menu switch, default on for Debug builds only. (2) `armCommit` allocates a closure per delivery and chains the previous block; arm once per run-loop turn (a `armed` flag cleared in the block). (3) The completion block waits for any animation added in the same transaction (scroll indicators fading after a rollback, for example), so a few "commit" samples will read hundreds of ms. Show p50 and p95, and say so in `LATENCY.md`. (4) `coalescedTouches(for:)` is called twice per delivery (`CanvasInk.swift:339,428`) and `noteDelivery` builds a timestamp array; pass the array in and read `.last?.timestamp`. (5) `WetDrawMeter.samples` grows on the pen path and stops at 5 000; `reserveCapacity(5000)` in `init`.
- **Hover** — `HoverController.swift`. (1) `allowedTouchTypes = [pencil]` on a hover recogniser is untested; device: if the ring never shows, remove line 11 and filter on `recognizer.zOffset > 0`. (2) A new `UIBezierPath` per hover event re-rasterises the shape layer; set the path once and move `layer.position`. (3) Hide the ring when the point is over chrome.
- **`updateCentering()` during a pinch** — `DocumentScrollView.swift:234-237`. This writes `contentInset` in the middle of the system pinch. Device: pinch below fit width; if the focal point jumps, go back to the early return.
- **`shouldReceive` on the scroll view** — `DocumentScrollView.swift:289-292` replaces whatever `UIScrollView` does in its own private implementation. Device: check the scroll indicators can still be dragged and that buttons inside the scroll view still track.
- **Pressure units** — `PencilSampling.swift:10` assumes Safari reports `force / maximumPossibleForce`. Device: the same fountain stroke in xournal-web and here, same pen width, compare the saved `width` lists.
- **Tile bitmap format** — still RGBA; the "Color Copied Images" check from M1d is still open.
- **`touchesBegan` age** — `StrokeGestureRecognizer.swift:46` uses `touches.first?.timestamp`; use the second finger's own timestamp.

## M1e fidelity against the web

- **Pressure curve**: exact (`0.45 + 0.9 p^0.7`, clamp 0.35 to 1.35, zero stays zero). Fountain only for pen tool + Pencil; ball pen, highlighter and fingers have no pressure. Release pressure is passed to `finishStroke`. Matches `strokeInput.ts`.
- **Estimated force**: wired end to end, but must-fix 1 means few corrections reach the stroke.
- **Stabiliser**: config, time window, inertia, catch-up and `stabilizeEnd` match. Level is read once at pen-down. Order is coalesced → stabiliser → `extendStroke`, flushed before `finishStroke`. The predicted tail differs (must-fix 3).
- **Palm rules**: the pure functions and thresholds match `palm.ts` one for one (300 ms, 90 pt, 250/1000 ms, 48 pt). The controller differs in: rule 1 not applied and finger strokes unguarded (must-fix 2), rollback save point (should-fix).
- **Hover**: not contact, own layer, does not touch the quiet time or the recognisers. Correct by reading.

## First iPad session: what to watch, in order

1. Before anything: fixes 1a to 1d, 2a to 2c, 3, 4, 5. Item 2d can wait if Finger draws is left off.
2. HUD: interval about 8.3 ms, coalesced about 2, display p95 under 1.5 ms, estimate counters (received ≈ remembered), `pinchTrackerApplies` 0.
3. Draw on page 1, then page 3 after scrolling. Flick and put the pen down mid-glide on a PDF (fix 5).
4. Rest the palm, write three lines, lift the pen with the palm still down, then slide the palm: page must not move. Then scroll with one finger straight after: it must work after 300 ms.
5. Fountain pen: light and hard strokes, quick dots, fast stroke starts. Compare with xournal-web on the same iPad.
6. Stabiliser Strong: the wet line must not hook back at the nib.
7. Pinch below fit width, pinch past the limits (bounce), hover ring.
