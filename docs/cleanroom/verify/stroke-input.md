# Black-box verification: `stroke-input` (2026-12-08)

## Verdict: MATCH

On every input the app can produce that was tried, OLD and NEW give the same results within 1e-9: same smoothed samples,
same true/false results, same point counts, same stored points. The only behaviour differences are on degenerate inputs
that the app never produces. There, NEW meets the spec and OLD either crashes or does something the spec merely allows.

OLD = `origin/master` at `73091e7`. NEW = the same commit with the clean-room `Stabilizer.swift` and
`StrokeBuilder.swift`. Host: macOS `swift test` (debug). No simulator, and the app target was not built.

## 1. Old tests against NEW

Filter `StabilizerTests|StrokeBuilderTests|GoldenTests|WetInkPlannerTests` (the filter also picks up `M4GoldenTests`):
**45 tests, 0 failures.** No test file needed changes.

## 2. Spec tests against OLD

`StrokeInputSpecTests`, 65 tests. On NEW: 65 pass. On OLD: 62 pass, 1 fails, 2 crash the test process.
All numbered acceptance tests (§6, 1–61) pass on OLD. The three that do not pass are extra edge tests:

| Test | Input | OLD | Expected / NEW |
|---|---|---|---|
| `testEdge_capacityBelowOneActsAsOne` | averaging capacity 0, first (0,0), push (4,2) | output (NaN, NaN), no crash | (4,2) |
| `testEdge_hugeFiniteDistanceDoesNotOverflow` | pressure stroke W=10 `[(0,0,1)]`, add (1e300, 0, 0.5) | process traps | true, 15 points, last x = 1e300 |
| `testEdge_overflowedDistanceStoresOnlyFinitePoints` | pressure stroke W=10 `[(−1e308,0,1)]`, add (1e308, 0, 0.5) | process traps | true, 2 finite points |

## 3. Differential fuzz (seed 20261208)

- 3,000 random streams (73,693 samples after pen-down): light/strong × pen/mouse (some `touch`), pressure and plain
  strokes (1,500 each), widths 0.5–12, pressures 0–1.4 including exact 0 and −0, times at 4 ms, 16.7 ms, missing, mixed,
  and odd (repeated, backwards, NaN, ±∞).
- Each stream ran twice: stabiliser → add → pen-up finishing, and raw add → `finishStroke`. That is 6,000 stored point
  lists (96,102 stabilised and 106,625 raw points).
- Release samples: none, same place, under 0.3 pt away, back at the start, far away, with zero, missing or positive
  pressure.
- 20,000 direct catch-up calls, including no previous point, 1e-10 to 1e-8 offsets, right angles and exact reversals.

| Compared | Streams / calls that differ beyond 1e-9 | Largest difference |
|---|---|---|
| Smoothed samples (incl. ignored ones) | 0 / 3,000 | 0 (bit-exact) |
| Add results (true/false), stabilised and raw | 0 / 3,000 | 0 |
| Latest real and latest smoothed sample | 0 / 3,000 | 0 (bit-exact) |
| Points added by the finishing step (count) | 0 / 3,000 | 0 |
| Stored points, stabilised | 0 / 3,000; 0 count differences | 2.4e-11 pt (position), 2.5e-14 (width) |
| Stored points, raw + `finishStroke` | 0 / 3,000; 0 count differences | 3.6e-12 pt (position), 2.3e-14 (width) |
| Catch-up lists | 0 / 20,000; 0 count differences | 2.3e-13 pt |

Also checked in both:

- Adding to a copy holding only the last two points appends the same points as adding to the full stroke (§B5):
  0 violations.
- Cost of 5,000 additions does not grow with stroke length (§B5): about 5 ms at both 1,000 and 200,000 stored points.

## 4. Difference classes

### R. Rounding only (reachable, within tolerance)
Positions and widths of generated points (width-jump points and catch-up points) are often not bit-identical, but stay
within the figures in the table (stored lists not bit-identical: 1,033 of 3,000 stabilised, 1,136 of 3,000 raw). No count
or accept/reject decision changed. §B4 fixes the formulas, not the order of
evaluation, so **both are right**. A file written at full precision could differ in the last digits.

### D1. Non-finite raw position given to the stabiliser (unreachable)
8 of 8 probe streams differ (x = NaN or y = ∞, × light/strong × pen/mouse; one bad sample, then normal ones).

- OLD returns non-finite smoothed samples. With **light**, for as long as the bad sample is being averaged (3 samples for
  pen, 5 for mouse). With **strong**, for the rest of the stroke, so nothing more is stored while drawing and the pen-up
  tail jumps from the last good point to the pen.
- NEW returns nothing for the bad sample (it does not become the latest real sample) and carries on with finite output.

§5 allows either ignoring or passing through, so **both meet the spec**. NEW's behaviour is better for strong.

### D2. Averaging capacity 0 (unreachable)
OLD outputs NaN; NEW behaves as capacity 1. §5 says no required result beyond not crashing, and that treating it as 1
is fine. **Both acceptable.** Negative capacity was not run on OLD.

### D3. Enormous distance together with a width jump (unreachable)
Two inputs (1e300 apart; a distance that overflows to infinity). OLD traps. NEW appends the limited number of points
(14 new for the first), or only the sample itself (for the overflow). §5 says huge finite distances must not crash:
**NEW is right**.

### D4. Catch-up with a non-finite previous point A (unreachable)
A = (NaN,0) or (∞,0), B = (1,0), C = (4,0): OLD returns 4 samples, the first three NaN and the last at C. NEW returns the
single sample at C. The spec does not cover this (stored points are always finite). Since adding rejects non-finite
samples, **either is acceptable**.

NaN and ∞ **pressure** given to the stabiliser behaved identically (8 of 8 probe streams).

## 5. Non-behaviour note
NEW no longer declares the public constants `pixelMotionThreshold` and `maxWidthVariation`. No Swift file in the
repository (app, sources, tests) refers to them outside the replaced file. The app target itself was not compiled here.

Raw dumps: `kallio-qa/tmp/verify-stroke-input-{old,new}.json`.
