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
| 20 Nov 2026 | iPad Pro 11-inch (M5) simulator | 1000 | 0.142 ms | 0.140 ms | 0.262 ms | 0.554 ms | 8 |

`wetFullRedraws` was 1 (the reset at pen-down). `wetTailDraws` was 1000. `fullRepaints` did not move.

HUD (debug menu, from M1e): for each touch delivery, time from the newest coalesced `UITouch.timestamp` to the end of the Core Animation commit that drew it. Record median and 95th percentile, plus wet-draw CPU time.

| Date | Device | Median | p95 | Wet-draw CPU | Notes |
| --- | --- | --- | --- | --- | --- |
| | | | | | |
