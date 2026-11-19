# Latency

Camera test (PLAN.md section 2.7): film the nib at 240 fps while drawing fast straight lines along a ruler. Gap between nib and ink head in mm, divided by pen speed, is the lag. Do the same line in GoodNotes and in xournal-web on the same iPad.

Gate: our gap ≤ GoodNotes' gap + about one frame (8 ms on ProMotion). If it fails after tuning, M6a swaps in a Metal wet surface.

| Date | Device | xournal-ios | GoodNotes | xournal-web | Notes |
| --- | --- | --- | --- | --- | --- |
| | | | | | |

HUD (debug menu, from M1e): for each touch delivery, time from the newest coalesced `UITouch.timestamp` to the end of the Core Animation commit that drew it. Record median and 95th percentile, plus wet-draw CPU time.

| Date | Device | Median | p95 | Wet-draw CPU | Notes |
| --- | --- | --- | --- | --- | --- |
| | | | | | |
