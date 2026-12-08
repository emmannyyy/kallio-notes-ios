# Black-box verification: unit `eraser`

2026-12-08. OLD = commit `73091e7`. NEW = `73091e7` with `Eraser.swift`, `EraserCut.swift`, `EraserSquare.swift`
and `EraserSpecTests.swift` copied from `wt/cleanroom-eraser` (HEAD `35dba9f`). Spec: `cleanroom/specs/eraser.md`.

## Verdict: DIFFERS

One difference touches every ordinary cut (D1). It is tiny (about 1e-9 pt) but it makes 2 old tests fail, and the
spec supports OLD on it. Apart from D1, all random freehand-like inputs give the same results. The other differences
are on exact integer coincidences and invalid inputs, and the spec mostly supports NEW there. If D1 is removed, the
result should be **MATCH EXCEPT BOUNDARY CASES** (this has not been re-run).

## 1. Old tests

Filter `EraseTests|ErasePerfTests|M4GoldenTests|DocumentEditTests|SquiggleTests|TapeLayerTests|HitPerfTests`.

- OLD: 44 / 44 pass.
- NEW: 44 run, 10 assertion failures in 2 tests. Both are in `M4GoldenTests`:
  - `testEraserSplitsMatchWithin1e9` (rows `pressured`, `horizontal`)
  - `testThickerEraserCasesMatchWithin1e9` (rows `closed-loop`, `butt`, `square`, one stress trial on stroke 9)
- Observed vs expected, for example: `44.199999999` vs `44.2`, `55.80000000100001` vs `55.800000000000004`,
  `33.199999999` vs `33.2`, `71.72394275071197` vs `71.72394275377528`.
- `testStructureAndEraseXmlMatchTheWeb` and all the other tests pass.

Golden eraser rows, replayed one by one (205 rows; OLD reproduces all of them with difference 0):

| Group | Rows | Rows with pieces | NEW differs at all | NEW over 1e-9 | Max difference |
|---|---|---|---|---|---|
| named | 2 | 2 | 2 | 2 | 1.0e-9 |
| cases | 4 | 3 (+1 fully removed) | 3 | 3 | 1.0e-9 |
| stress | 199 | 3 | 3 | 1 | 3.06e-9 |

No row differs in outcome kind, piece count, point count or width.

## 2. New spec tests on OLD

`EraserSpecTests`: OLD 61 / 61 pass, NEW 61 / 61 pass. The spec tests do not separate the two sides.

## 3. Differential fuzz (fixed seed)

Calls per mode: 40,000 random (open and closed, 2–60 points, smooth and zigzag, with and without point widths,
widths 0.5–15, three caps, h 1–20), 40,000 integer grid (1–8 points, widths 0/2/4/5/10, h 1–8) and 9,240 edge inputs.

| Set | Mode | Result |
|---|---|---|
| random + grid (80,000) | whole-stroke | 0 differences in answer or counter |
| random (40,000) | standard | 0 differences in kind, piece count, point count, widths, style or counter. Coordinates differ (D1) |
| grid (40,000) | standard | kind 474, piece count 26, point count 315, coordinates over 1e-8: 8, widths (equal point counts) 0, counter 0 |
| edge (9,240) | standard | kind 18, counter 5,832 |
| edge (9,240) | whole-stroke | answer 343, counter 3,745 |

Style fields were correct and `kshape` was dropped on every piece on both sides.

To decide which side is right, the verifier wrote its own exact-arithmetic reading of spec §4.4–4.6 and checked all
80,000 finite standard calls against it (tolerance 1e-6; zero-length slivers and repeated points ignored):
**NEW agrees on 80,000 / 80,000. OLD agrees on 79,364 and differs on 636, all in the grid set.**
That tolerance does not see D1.

## 4. Difference classes

Notation: points `(x,y[,z])`; eraser `E(x, y, h)`.

### D1. NEW's cut positions are 1e-9 pt outside the outer square (spec supports OLD)

Every cut position NEW produces is 1.000e-9 pt (larger of |dx|, |dy| from E, minus H) outside the boundary of O.
OLD's cut positions are on the boundary to within 5e-14. So NEW removes a 1e-9 pt strip outside O at each cut.
Spec §4.5 asks for exact interpolations and §4.4 says ink outside O is never removed.

- Input: `(0,0) (100,0)`, width 2, round, `E(50,0,5)`.
  OLD ends/starts at `44.2` / `55.800000000000004`; NEW at `44.199999999` / `55.800000001`.
- Random set: all 25,211 calls that return pieces differ from OLD. 11,082 are within 1e-9, 13,743 are 1e-9 to 1e-8,
  386 are 1e-8 to 1.9e-7 (shallow crossings magnify the offset). 166,657 cut positions were measured.
- Grid set: 6,900 within 1e-9, 336 are 1e-9 to 1e-8, 1 is 1e-8 to 1e-6.
- Visible effect: none at screen or print scale. It does break the web-parity golden vectors at their 1e-9 tolerance.

### D2. A vertex exactly on the outer square's edge: OLD leaves untouched, NEW cuts (396 calls; spec allows both, §4.7)

- `(-1,0,1) (9,0,2) (9,7,3)`, width 5, round, `E(11,7,5)`:
  OLD untouched; NEW one piece `(-1,0,1) (3.999999999,0,-1)`.
- NEW gives the geometric cut in 356 (pieces) and 40 (fully removed). In 253 of the 396, OLD leaves ink inside the
  inner square (up to 39 pt).

### D3. A vertex exactly on the outer square's edge: OLD gives a wrong cut (191 calls; spec supports NEW)

Spec §4.7 allows only the correct cut or untouched. OLD gives neither: 152 wrong pieces, 24 fully removed instead of
pieces, 11 pieces instead of fully removed, 4 cut instead of untouched.

- In 48 of these OLD deletes ink **outside** the outer square (up to 83 pt); 24 of those delete the whole stroke.
  `(-1,7) (-1,-2) (-1,10) (-5,10) (-1,7)`, width 4, square, `E(-4,8,1)`:
  OLD fully removed; NEW one piece `(-1,7) (-1,-2) (-1,5)`.
- In 41 OLD keeps ink inside the inner square (up to 26 pt).
  `(7,6) (7,-2) (12,-2)`, width 5, round, `E(2,5,5)`:
  OLD one piece `(7,-2) (7,-2) (12,-2)`; NEW `(9,-2) (12,-2)`.
- NEW removes no ink outside O (beyond D1) and keeps none inside I in any of D2–D6.

### D4. Stroke meets the inner square's side or corner and then turns inwards (28 calls; spec supports NEW)

No vertex on the outer square's edge. OLD keeps ink that goes inside the inner square: 17 untouched, 11 partial.

- `(12,5,1) (12,-4,2) (8,-8,3)`, width 5, round, `E(6,-9,6)`:
  OLD untouched; NEW one piece `(12,5,1) (12,-1,-1)`.
- `(-8,8) (-17,8) (-9,8) (-9,6)`, width 5, square, `E(-7,3,5)`:
  OLD `(-14.5,8) (-17,8) (-9,8) (-9,6)`; NEW `(-14.5,8) (-17,8) (-14.5,8)`.

### D5. Segment passes exactly through one corner of the inner square (16 calls; spec supports NEW)

OLD counts the corner touch as reaching the core (it does not do so for every such input). §4.4 says it does not.

- `(-6,-6,1) (-9,-9,2)`, width 5, round, `E(-8,-2,3)`:
  OLD one piece `(-7,-7,1) (-9,-9,-1)`; NEW untouched.
- `(-6,-10) (-1,-5)`, width 2, round, `E(-1,-11,3)`:
  OLD two pieces `(-6,-10) (-4.8,-8.8)` and `(-3.2,-7.2) (-1,-5)`; NEW untouched.

### D6. Stroke touches or ends on a side of the inner square head-on (5 calls; spec supports NEW)

- Last point on the side with the larger y, arriving from outside (4 of 50 such inputs; the other sides and the
  first point showed none): `(-3,6) (-3,16) (-3,8) (8,-3)`, width 5, round, `E(6,-10,7)`:
  OLD untouched; NEW `(-3,6) (-3,16) (-3,8) (6,-1)`.
- Mid-stroke touch on a side, then running along it (1 call): `(9,-3) (9,-9) (-2,-9) (-2,-19) (7,-19) (-3,-19)`,
  width 10, square, `E(-9,-9,7)`: OLD untouched; NEW cuts it into two pieces
  (`(9,-3) (9,-9) (3,-9)` and `(3,-19) (7,-19) (-3,-19)`).

### D7. Cut exactly on an original point: repeated points and slivers (spec allows both)

- 176 calls: OLD repeats the position, NEW does not (more cases of this fall inside D2–D6).
  `(8,-12,1) (-4,-12,2) (-10,-12,3)`, width 2, square, `E(5,-5,8)`:
  OLD `(-4,-12,1) (-4,-12,2) (-10,-12,-1)`; NEW `(-4,-12,2) (-10,-12,-1)`.
- 10 calls: OLD emits a rounding sliver (about 2e-15 long), NEW does not.
  `(-10,-3) (-2,-3) (-2,9)`, width 0, square, `E(-3,2,7)`:
  OLD one piece `(-2,8.999999999999998) (-2,9)`; NEW fully removed.
- Random set, 2,894 piece ends: OLD returns an original point with up to 2e-14 rounding, NEW copies it exactly.

### D8. Invalid and non-finite inputs (edge set)

| Input | OLD | NEW | Count | Spec supports |
|---|---|---|---|---|
| Standard, NaN width, one point in core | removed | untouched | 3 | NEW (§5) |
| Standard, infinite width, one point in core | removed | untouched | 3 | OLD, weakly ("same rules"); infinity not listed |
| Standard, width −2 | pieces or removed | untouched | 12 | neither (unspecified) |
| Whole, h = ∞, points `(NaN,0) (100,0)`, finite E | yes | no | 70 | OLD ("any finite point is inside") |
| Whole, infinite E, point with infinite x, finite h | yes | no | 21 | unspecified |
| Whole, h = ∞ and infinite E | no | yes | 252 | unspecified (leans NEW: infinite h → yes) |
| Counter, finite inputs, h = −1 with width 1000 (standard) | 1 | 0 | 48 | OLD, by a literal reading of §4.2 |
| Counter, finite inputs, width −2 (standard) | 1 | 0 | 36 | unspecified |
| Counter, non-finite inputs | 1 | 0 (typical) | rest | unspecified |

No crash on either side. Neither side emitted a non-finite piece position for non-NaN widths.

## 5. Timing

5,000 calls on 300-point strokes (50 different strokes), best of 7, two rounds, same Mac, queued run.
Ratio is NEW / OLD; below 1 means NEW is faster.

| Case | Release OLD | Release NEW | Release ratio | Debug ratio |
|---|---|---|---|---|
| Standard, miss rejected by box | 0.019 ms | 0.024 ms | 1.26 (about 1 ns per call) | 0.94 |
| Standard, miss that reads points | 5.3 ms | 5.3 ms | 0.99 | 1.37 |
| Standard, hit h=5 | 16.2 ms | 12.5 ms | **0.77** | 0.86 |
| Standard, hit h=20 | 16.4 ms | 12.6 ms | 0.77 | 0.88 |
| Whole, miss that reads points | 3.8 ms | 4.0 ms | 1.06 | 1.22 |
| Whole, hit | 1.46 ms | 1.49 ms | 1.02 | 1.27 |

No performance concern.

## 6. Raw data

`kallio-qa/tmp/verify-eraser-old.json` and `verify-eraser-new.json` (one JSON object per line, about 180 MB each,
inputs included).

## Round 2 (Lead E, 2026-12-08, black-box re-check after the fix)

The implementer was sent a behaviour-only report (cuts 1e-9 pt outside the outer square; two invalid-input cases) and
fixed it (clean-room commit `c145d69`). On `master` `39e9c73` with the new eraser files, the old tests
`EraseTests`, `ErasePerfTests`, `M4GoldenTests` (all 205 stored eraser rows), `DocumentEditTests`, `SquiggleTests`,
`TapeLayerTests`, `HitPerfTests` and the 66 `EraserSpecTests` all pass: 110 tests, 0 failures. Verdict:
MATCH EXCEPT BOUNDARY CASES (where the new build follows the spec; see classes D2–D7 above).
