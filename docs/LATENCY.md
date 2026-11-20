# Latency

Camera test (PLAN.md section 2.7): film the nib at 240 fps while drawing fast straight lines along a ruler. Gap between nib and ink head in mm, divided by pen speed, is the lag. Do the same line in GoodNotes and in xournal-web on the same iPad.

Gate: our gap ≤ GoodNotes' gap + about one frame (8 ms on ProMotion). If it fails after tuning, M6a swaps in a Metal wet surface.

| Date | Device | xournal-ios | GoodNotes | xournal-web | Notes |
| --- | --- | --- | --- | --- | --- |
| | | | | | |

## Simulator wet-draw CPU (M1d)

`CACurrentMediaTime` around `WetInkView.draw(_:)`, plus an `os_signpost` interval named `WetDraw`. The long-stroke replay is 1000 points, one `displayIfNeeded` per point, on the iPad Pro 11-inch (M5) simulator. This is CPU inside the draw, not nib-to-glass lag, and a simulator is not the iPad.

| Date | Where | Frames | Mean | p50 | p95 | Max | Tiles appended |
| --- | --- | --- | --- | --- | --- | --- | --- |
| 20 Nov 2026 | iPad Pro 11-inch (M5) simulator, `draw(_:)` only | 1000 | 0.142 ms | 0.140 ms | 0.262 ms | 0.554 ms | 8 |
| 20 Nov 2026 | same simulator, `display()` (copy + draw) | 1001 | 0.171 ms | 0.164 ms | 0.287 ms | 5.741 ms | 8 |
| 20 Nov 2026 | same simulator, shading replay, `display()` | 1501 | 0.261 ms | 0.257 ms | 0.473 ms | 4.781 ms | |

`wetFullRedraws` was 1 (the reset at pen-down). `wetTailDraws` was 1000 on the long stroke and 1500 on the shading replay. `fullRepaints` did not move. The p95 of `display()` is under 0.5 ms, so the overlay stays one layer. The max is the first frame. No cell grid.

## How a number is taken

1. **HUD** (`latency-hud`, hidden until Opts → Latency HUD). For each touch delivery it records, without allocating on the pen path:
   - touch age: `CACurrentMediaTime() − newest coalesced UITouch.timestamp`, at the handler
   - coalesced count and the interval since the previous delivery
   - `WetInkLayer.display()` (backing-store copy plus `draw(_:)`, signpost `WetDraw`)
   - touch-to-commit: one completion block per run-loop turn, not per delivery. `CATransaction.addCommitHandler` is not in this SDK. The completion block runs when the transaction group commits, after `display()`, and it also waits for any animation added in that group (scroll indicators fading after a palm rollback, for example). A few commit samples can therefore read hundreds of milliseconds. Read p50 and p95, not the max.
   - estimated force: samples remembered, corrections received, corrections applied. On a Pencil, received should be close to remembered. Received at 0 means the update callback was filtered out.
   - on pen-up: time inside `commit` and how many tiles were appended
   The label refreshes at most twice a second and never while the pen is down. It also shows Low Power Mode and `UIScreen.maximumFramesPerSecond`. On a ProMotion iPad the delivery interval should be about 8.3 ms with 2 coalesced samples. 16.7 ms means the screen is at 60 Hz (Low Power Mode does that).
2. **Camera test** (the number that decides Metal). Film the nib at 240 fps while drawing fast straight lines along a ruler. Gap between nib and ink head, in mm, divided by pen speed, is the lag. Do the same line in GoodNotes and in xournal-web on the same iPad.
3. **Gate**: our gap ≤ GoodNotes' gap + about one frame (8 ms on ProMotion). If it fails after the display work in the M1d review (backing store kept, partial clear, 8-bit overlay), M6a tries a grid of ~512 pt cells before a Metal surface.

The rows below are filled on the owner's iPad. The simulator table above is CPU inside `display()`, not nib-to-glass lag.

| Date | Device | Median | p95 | Wet-draw CPU | Notes |
| --- | --- | --- | --- | --- | --- |
| | | | | | owner's iPad: HUD p50/p95, then the camera gaps |
