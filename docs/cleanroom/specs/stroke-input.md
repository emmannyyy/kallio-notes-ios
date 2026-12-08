# Behaviour spec: stroke input (`stroke-input`)

Approved by the review gate (Lead E), 2026-12-08.

Two parts:

- **Part A, the stabiliser:** smooths the pen's raw samples while a stroke is drawn, and catches up with the pen when it
  lifts.
- **Part B, adding one sample:** decides what one (raw or smoothed) sample does to the stroke being drawn.

Function signatures come from the stubs. This document uses its own words and symbols for everything else.

**What you implement:** the stabiliser object (A2–A4: its state, smoothing one sample, the catch-up curve) and Part B
(adding one sample). The settings table (A1) and the pen-up finishing step (A5) already exist in the working copy as the
owner's code; do not rewrite them. They are described here because the acceptance tests exercise them together with your
code.

## 1. Purpose and scope

While the user draws, the app receives a stream of pen, finger or mouse samples. With the stabiliser on, each sample is
first turned into a smoothed sample, which trails the pen slightly; that smoothed sample is then added to the stroke.
With the stabiliser off, the raw sample is added directly. Adding a sample stores zero, one or several points. At pen-up,
a stabilised stroke gets a short curved tail so that it ends exactly where the pen lifted.

Context (not part of this unit, do not re-specify it): a stroke is started with one point (the pen-down position). It is
a **pressure stroke** when the tool is the pen, pressure use is enabled and the pen-down sample has a pressure; then the
first point's width is pressure × nominal width. Otherwise every point has "no width". Finishing a stroke (duplicating a
lone point, marking the last point "no width"), previewing predicted samples, and the fountain-pen pressure curve are
separate code that happens before or after this unit.

## 2. Data

- **Sample** (`Sample`): x, y in page points (y grows downwards) and an optional pressure. "No pressure" means the device
  has none. In the app, pressure is already mapped to a width factor (0, or about 0.35 to 1.35) before it reaches this
  unit, so it can exceed 1.
- **Time:** optional, milliseconds, one per sample. In the app, times given with moving samples strictly increase.
- **Stroke being drawn** (`StrokeDraft`): nominal width W in points, a flag "pressure stroke", and an ordered list of
  `StrokePoint`s. A point's `z` field is its width in points, or −1 meaning "no width".
- **Notation below:** a sample is `(x, y, p)`, with `–` for no pressure, optionally `@ t`. A stored point is `(x, y, w)`.

## Part A: the stabiliser

### A1. Levels and settings (owner's design, keep as is)

Three levels, in this order, with the ids `off`, `light`, `strong` and the labels "Off", "Light", "Strong".

A stored preference string of exactly `off` or `strong` gives that level. Anything else (including empty, `light`,
`Strong`, junk) gives **light**.

Settings depend on the level and on the input kind. Only the input kind `pen` is special; `mouse`, `touch` and any other
string are treated alike.

| Level | Input | Samples averaged (capacity N) | Time window | Inertia (drag, mass) |
|---|---|---|---|---|
| off | any | no stabiliser exists | – | – |
| light | pen | 3 | 10 ms | none |
| light | not pen | 5 | none | none |
| strong | pen | 5 | none | 0.4, 3 |
| strong | not pen | 8 | none | 0.4, 3 |

### A2. State of a stabiliser

One stabiliser serves one stroke. It is created at pen-down from the settings, the first sample and (optionally) that
sample's time. It exposes two values, both equal to the first sample at creation:

- the **latest real sample**: the last raw sample it accepted;
- the **latest smoothed sample**: the last smoothed sample it returned.

It remembers the last N entries it has processed. At creation these are N copies of the first sample (unfiltered), each
with the first sample's time (or no time). So the start of a stroke is pulled towards the pen-down position.

### A3. Smoothing one new raw sample

**Zero pressure.** A sample whose pressure is present and equal to 0 (including −0) is ignored completely: nothing is
returned and no state changes (latest real sample, latest smoothed sample, remembered entries, inertia velocity). This
applies to every input kind and level. A sample with no pressure is *not* a zero-pressure sample.

Every other sample becomes the latest real sample, and produces exactly one smoothed sample, in two stages.

**Stage 1, inertia (only when configured).** Model the nib as a mass on a damped spring pulled by the pen, advanced by
one unit time step per accepted sample (sample times play no part). Let r = the new raw position, m = the position of the
latest smoothed sample *before* this one (the pen-down position at the start), and v = the nib velocity (2-D, zero at the
start). Then:

- new velocity v′ = (1 − drag)·v + (r − m) / mass
- filtered position f = m + v′

The velocity v′ is carried to the next sample. Note that the spring is anchored at the previous **smoothed output** (after
averaging), not at the previous filtered position. Without inertia, f = r.

**Stage 2, averaging.** The new entry (position f, the raw sample's own pressure, its time) joins the remembered entries,
and only the newest N are kept. The returned position is the arithmetic mean of the positions of a set of entries that
always includes the newest:

- if there is no time window, or the new sample has no finite time: all N entries;
- if there is a time window T and the new sample has a finite time t: the newest entry plus the unbroken run of entries
  immediately before it that have a finite time s with t − s ≤ T (the limit is inclusive). Counting stops at the first
  entry that fails, even if a still older one would pass. The set never exceeds N entries. An entry whose time is later
  than t passes.

**Pressure of the smoothed sample.** If the new raw sample has no pressure, the result has no pressure. Otherwise it is
the arithmetic mean of the pressures of those entries in the same set that have a pressure (entries without one are left
out of both sum and count). Inertia never alters pressure.

The returned sample becomes the latest smoothed sample. The stabiliser never reads or changes stored stroke points.

### A4. Catch-up curve (pen-up)

Inputs: A, the second-to-last stored point (may be absent); B, the last stored point; C, the release sample (position and
optional pressure); and a start pressure s (optional). Only the positions of A and B are used. Output: a list of samples
leading from B to C. B itself is not in the list.

Let L = |C − B|.

- **Nothing to do:** if L is not finite, or L < 1e-9, the list is empty.
- **No previous direction:** otherwise, if A is absent or |B − A| < 1e-9, the list is the single sample at C.
- **Curve:** otherwise the path is the quadratic Bézier curve with end points B and C and one control point Q. Q lies on
  the ray that continues the direction of travel A → B beyond B, at distance h from B, where θ is the angle between the
  direction A → B and the direction B → C and
  h = min( L / (2·|cos θ|), L ), with h = L when cos θ = 0.
  (For θ < 90° and h < L this makes Q equidistant from B and C. Q is in front of B even when the pen has doubled back.
  The length of AB does not matter.)
- **Sampling:** n = ⌈L / 0.75⌉, clamped to 1…16. The list is the curve at parameters τ = 1/n, 2/n, …, n/n (equal steps of
  the parameter, not of arc length). The last sample is at exactly C.

**Pressure of each listed sample** (for the single-sample case, τ = 1): if C has no pressure, none; else if there is no
start pressure s, C's pressure; else s + (pressure of C − s)·τ.

### A5. Pen-up finishing step (owner's design, keep as is)

Inputs: the stroke being drawn, the stabiliser, and an optional release sample. Result: points appended to the stroke so
that it ends exactly at the release position; the return value is the number of points the stroke gained.

- A stroke with no points is left alone; the result is 0.
- The **target** is the release sample, or the latest real sample if there is no release sample.
- The **end pressure**: none if the stroke is not a pressure stroke, or if the target has no pressure. Otherwise the
  target's pressure if it is greater than 0, else the pressure of the latest real sample (release events usually report
  0).
- The **start pressure** is the latest smoothed sample's pressure for a pressure stroke, none otherwise.
- The catch-up list of A4 is computed with B = last stored point, A = the point before it (absent if the stroke has only
  one point), C = target position with the end pressure, and s = the start pressure. Each listed sample, in order, is
  added to the stroke by the rules of Part B (so minimum motion, first-point thickening, pressure rules and width-jump
  points all apply).
- Afterwards, if the last stored position is not **exactly** equal to the target position, one more point is appended at
  exactly the target position, ignoring the minimum-motion rule and with no intermediate points. Its width is end
  pressure × W if this is a pressure stroke with an end pressure greater than 0; otherwise it copies the width of the
  point before it.

The finishing step never moves or removes stored points. (The only stored value it can change is the width of a lone
first point, through Part B's thickening rule.)

## Part B: adding one sample to a stroke being drawn

The operation takes the stroke and one sample, may modify the stroke, and returns **true if it appended a point**, false
otherwise.

### B1. Rejected samples (stroke untouched, false)

- x or y is not finite;
- a pressure is present and not finite (for every stroke, pressure or not);
- the stroke is a pressure stroke and the sample has no pressure, or pressure exactly 0.

A non-pressure stroke ignores pressure otherwise: none, 0 or any finite value are all accepted.

### B2. Width of an accepted sample

w₁ = pressure × W for a pressure stroke; −1 for a non-pressure stroke.

If the stroke has no points yet, the sample is appended as `(x, y, w₁)`.

### B3. Minimum motion

Let P = last stored point (width w₀) and d = distance from P to the sample. Distance is measured to the last **stored**
point, so several small moves can add up.

If d < 0.3 pt nothing is appended and the result is false. One side effect: if the stroke is a pressure stroke, has
exactly one point, and w₁ > w₀, that point's width is raised to w₁ (position unchanged). It is never lowered. Strokes with
two or more points are never changed this way.

d = 0.3 or more is stored.

### B4. Appending, and width jumps

With d ≥ 0.3, let Δ = w₁ − w₀.

**Ordinary case** (non-pressure stroke, or |Δ| ≤ 0.3 pt): one point `(x, y, w₁)` is appended.

**Width jump** (pressure stroke and |Δ| > 0.3 pt): the straight segment from P to the sample is cut into n equal parts,
where n = min( ⌈|Δ| / 0.3⌉, ⌊d / 0.3⌋ ): enough parts that the width changes by about 0.3 pt per part, but no part
shorter than 0.3 pt. If n < 2, one point `(x, y, w₁)` is appended. Otherwise n points are appended in order, the k-th
(k = 1…n) at fraction k/n of the way from P to the sample, with width

  w₀ + min(k + 1, n) · Δ/n.

So the widths run one step ahead: the first new point already has w₀ + 2Δ/n, and the last two new points both have w₁.
This matches how desktop Xournal++ files look (a point's width is used for the segment that starts there) and must be
kept. P is not modified. The only limit on the number of points is the ⌊d / 0.3⌋ bound.

Evaluate Δ, the quotients and the comparisons in ordinary double arithmetic with no extra tolerance.

### B5. Caller guarantees the implementation must keep

- The outcome depends only on the sample and on: whether the stroke is a pressure stroke, W, the last stored point, and
  whether it is the only point. The wet-ink preview calls this on a partial copy holding only the tail of a stroke.
- Points are only ever appended at the end (apart from B3's thickening). Callers count the points before and after to
  know which ones a sample produced.
- It runs for every sample at up to a few hundred per second: cost must not grow with the length of the stroke.

## 4. Compatibility numbers

| Item | Value |
|---|---|
| Default level for an unknown stored value | light |
| Averaged samples: light pen / light other / strong pen / strong other | 3 / 5 / 5 / 8 |
| Time window, light pen only | 10 ms, inclusive |
| Inertia, strong only | drag 0.4, mass 3 |
| Ignored raw sample | pressure exactly 0 |
| Catch-up: "no distance" and "no direction" limit | 1e-9 pt (strictly below) |
| Catch-up: nominal sample spacing / maximum samples | 0.75 pt / 16 |
| Catch-up: maximum control-point distance | L (the chord length) |
| Minimum motion before a point is stored | 0.3 pt (strictly below is dropped) |
| Width change per step before intermediate points | more than 0.3 pt |
| Shortest intermediate part | 0.3 pt |
| "No width" value | −1 |

## 5. Edge cases

- **First sample with pressure 0:** the stabiliser still accepts it at creation, and its 0 counts in later pressure means.
- **Non-finite raw position given to the stabiliser:** the app never produces it. It must not crash; what the
  smoothed output is while such an entry is remembered is free (ignoring the sample, or letting the non-finite value pass
  through, are both acceptable). Part B rejects non-finite outputs, so nothing non-finite is ever stored.
- **Capacity below 1, mass 0, other degenerate settings:** the app never creates them. No required result; do not crash on
  capacity below 1 (treating it as 1 is fine).
- **Catch-up with non-finite B or C:** empty list.
- **Non-finite release position in the finishing step:** UIKit does not produce this. No required result beyond not
  crashing.
- **Negative pressure, negative W:** never produced by the app. No required result beyond not crashing.
- **W = 0 in a pressure stroke:** widths are 0; positions are stored normally.
- **Huge but finite distances in Part B:** must not crash or overflow when computing the number of parts (take the minimum
  before converting to an integer). Huge pressures that make the width itself non-finite are unreachable.
- **Identical positions:** d = 0, so Part B's minimum-motion rule applies.

## 6. Acceptance tests

Tolerance 1e-6 on every coordinate, pressure and width unless "exactly" is stated. "mouse" means any non-pen input.
"Pressure stroke W" is a pressure stroke with nominal width W; "plain stroke" is a non-pressure stroke. Every test of Part
A that creates a stabiliser "from s₀" creates it with that first sample and, if written `@ t`, that time.

### Settings

1. **Stored value.** `""`→light, `"off"`→off, `"light"`→light, `"strong"`→strong, `"Strong"`→light, `"x"`→light.
2. **Settings table.** For levels × inputs {pen, mouse, touch, ""} the settings equal table A1 exactly; off gives no
   stabiliser for every input. The level list is off, light, strong with labels Off, Light, Strong.

### Averaging

3. **Light, mouse.** From `(0,0,–)`, feed `(10,0)`, `(20,5)`, `(30,5)`, `(40,0)`, `(50,0)`, `(60,10)` (all no pressure).
   Outputs: `(2,0,–)`, `(6,1,–)`, `(12,2,–)`, `(20,2,–)`, `(30,2,–)`, `(40,4,–)`. After the last, latest real =
   `(60,10,–)`, latest smoothed = `(40,4,–)`.
4. **No window ignores time.** Light mouse from `(0,0,–) @ 0`; feed `(5,0) @ 1000`, `(10,0) @ 2000` → x = 1, then 3.
   Light touch from `(0,0,–) @ 0`, feed `(10,0) @ 100` → `(2,0,–)`.
5. **Light pen, capacity limit.** From `(0,0,0.2) @ 1000`; feed `(3,0,0.4) @ 1002`, `(6,3,0.6) @ 1004`,
   `(9,3,0.8) @ 1006`, `(12,0,1.0) @ 1008`. Outputs: `(1,0,0.266666667)`, `(3,1,0.4)`, `(6,2,0.6)`, `(9,2,0.8)`.
6. **Window limit is inclusive.** Light pen from `(0,0,0.2) @ 1000`; feed `(6,0,0.4) @ 1005` → `(2,0,0.266666667)`;
   then `(12,0,0.9) @ 1010` → `(6,0,0.5)`.
7. **Outside the window.** Light pen from `(0,0,0.5) @ 1000`; feed `(6,0,0.5) @ 1010` → `(2,0,0.5)`;
   `(12,0,0.7) @ 1020.5` → exactly `(12,0,0.7)`; `(18,0,0.9) @ 1024` → `(15,0,0.8)`.
8. **Slow pen is unsmoothed.** Light pen from `(10,50.4,0.5) @ 1000`; for i = 1…20 feed
   `(10+3i, 50±0.4, 0.5) @ 1000+16.7i` (+0.4 for even i) → each output equals its input.
9. **240 Hz pen.** Same positions with times `1000 + 4.17i`: for i ≥ 2 the output is the mean of samples i−2, i−1, i.
10. **No times.** Light pen from `(0,0,0.5)` without time; feed `(3,0,0.5)`, `(6,0,0.5)` without time → x = 1, then 3.
11. **First sample untimed, later timed.** Light pen from `(0,0,0.5)` untimed; feed `(3,0,0.5) @ 100` → x = 3;
    `(6,0,0.5) @ 104` → x = 4.5.
12. **Missing or NaN time mid-stroke.** Light pen from `(0,0,0.5) @ 0`; feed x = 3 `@ 100` → 3; x = 6 untimed → 3;
    x = 9 `@ NaN` → 6; x = 12 `@ 101` → 12 (all y = 0, p = 0.5).
13. **Run is unbroken.** Light pen from `(0,0,0.5) @ 100`; feed `(3,0,0.5) @ 50` → x = 1; `(6,0,0.5) @ 105` → x = 6.
14. **Later times pass.** Light pen from `(0,0,0.5) @ 100`; feed `(3,0,0.5) @ 200` → x = 3; `(6,0,0.5) @ 150` → x = 4.5.
15. **Missing pressures.** Light pen from `(0,0,–) @ 0`; feed `(3,0,0.6) @ 1` → `(1,0,0.6)`; `(6,0,–) @ 2` → `(3,0,–)`;
    `(9,0,0.9) @ 3` → `(6,0,0.75)`.
16. **First pressure 0 counts.** Light pen from `(0,0,0) @ 0`; feed `(3,0,0.9) @ 1` → `(1,0,0.3)`.
17. **Zero pressure ignored.** Light mouse from `(0,0,0.5)`; feed `(10,0,0.5)` → `(2,0,0.5)`; `(99,99,0)` → nothing, latest
    real still `(10,0,0.5)`, latest smoothed still `(2,0,0.5)`; `(20,0,0.5)` → `(6,0,0.5)`. Also `(10,0,−0.0)` returns
    nothing.
18. **Zero pressure does not advance inertia.** Strong pen from `(0,0,0.5)`; feed `(9,0,0)` → nothing; `(10,0,0.5)` →
    `(0.666666667,0,0.5)`.
19. **Zigzag is flattened.** Light mouse from `(10,50.4,–)`; for i = 1…59 feed `(10+1.2i, 50±0.4, –)` (+0.4 for even i).
    For i ≥ 4 the output is x = 10 + 1.2(i−2), y = 50.08 for even i and 49.92 for odd i.

### Inertia

20. **Strong pen step.** From `(0,0,0.5)`, feed `(10,0,0.5)` twelve times. Output x: 0.666666667, 1.82222222, 3.34518519,
    5.15298765, 7.1899786, 8.75247846, 9.90528919, 10.7044205, 11.1951626, 11.4121229, 11.3801907, 11.2047357; y = 0,
    p = 0.5. It overshoots, peaking at the tenth (11.4121229); the 30th is 10.0280464 and the 50th 10.00056.
21. **Strong mouse step.** From `(0,0,–)`, feed `(10,0,–)`: first six x = 0.416666667, 1.11805556, 2.01747685, 3.0580652,
    4.20261288, 5.426871; 20th = 10.3557716; 50th = 10.0007668; maximum over 200 feeds = 10.8940897.
22. **Strong pen, 2-D, times irrelevant.** From `(100,200,0.2) @ 0`; feed `(106,200,0.4) @ 1000`,
    `(112,209,0.6) @ 5000`, `(112,221,0.8) @ 5001`, `(103,227,1.0) @ 5002`, `(94,227,0.5) @ 5003`, `(94,227,0.5) @ 5004`.
    Outputs: `(100.4,200,0.24)`, `(101.493333,200.6,0.32)`, `(103.100444,202.44,0.44)`, `(104.498904,205.597333,0.6)`,
    `(105.16578,209.745244,0.66)`, `(104.914808,214.661677,0.68)`.
23. **Non-finite raw input.** Light mouse from `(0,0,–)`; feed `(NaN,0)`, then x = 5, 10, 15, 20, 25, 30 (y = 0): no
    crash, and once the NaN sample is more than 5 samples old the outputs are finite again (the last output is finite).
    Strong mouse, same feeds: no crash. Every output that is added to a stroke by Part B leaves only finite points stored.

### Catch-up curve (A = (0,0) and B = (1,0) unless stated; no pressures unless stated)

24. **Straight on.** C = (4,0): `(1.75,0)`, `(2.5,0)`, `(3.25,0)`, `(4,0)`.
25. **Right angle (h = L).** C = (1,3): `(2.125,0.1875)`, `(2.5,0.75)`, `(2.125,1.6875)`, `(1,3)`.
26. **Gentle turn.** C = (5,3) (cos θ = 0.8, h = 3.125), 7 samples: `(1.84693878,0.0612244898)`,
    `(2.60204082,0.244897959)`, `(3.26530612,0.551020408)`, `(3.83673469,0.979591837)`, `(4.31632653,1.53061224)`,
    `(4.70408163,2.20408163)`, `(5,3)`. A = (−99,0) gives the identical list.
27. **Doubling back at an angle.** C = (−3,3) (cos θ = −0.8): `(1.68367347,0.0612244898)`, `(1.94897959,0.244897959)`,
    `(1.79591837,0.551020408)`, `(1.2244898,0.979591837)`, `(0.234693878,1.53061224)`, `(−1.17346939,2.20408163)`,
    `(−3,3)`.
28. **Straight back.** B = (2,0), C = (0,0): `(2.22222222,0)`, `(1.55555556,0)`, `(0,0)`.
29. **Capped control distance, and a diagonal direction.** C = (2,3): `(2.05192885,0.12)`, `(2.67789328,0.48)`,
    `(2.87789328,1.08)`, `(2.65192885,1.92)`, `(2,3)`. With B = (3,4), C = (3,7): `(3.421875,4.75)`, `(3.5625,5.5)`,
    `(3.421875,6.25)`, `(3,7)`.
30. **Sample count.** C = (1.5,0) is L = 0.5 → 1 sample; (1.75,0) → 1; (1.76,0) → 2: `(1.38,0)`, `(1.76,0)`; (12.25,0) → 15
    samples, 0.75 apart from x = 1.75; (101,0) → exactly 16 samples, x = 1 + 6.25k.
31. **Degenerate direction.** A absent, or A = B, or |B − A| = 1e-10, with C = (5,3): the single sample `(5,3)`. With A
    absent, C = `(5,3,0.9)`, s = 0.1: the single sample `(5,3,0.9)`. With A = (0,0), B = (1e-8,0), C = (0,3): 4 samples.
32. **Degenerate chord.** C = B, C = B + (1e-10, 0), C = (NaN,2), C = (∞,0) with A absent, or B = (NaN,0): empty list.
33. **Pressure.** C = (4,0) with pressure 1.0 and s = 0.2: pressures 0.4, 0.6, 0.8, 1.0. C pressure 0.7 and s absent: all
    0.7. C without pressure and s = 0.7: all without pressure. C = (21,0,0.9), s = 0.1: 16 samples with pressures
    0.15, 0.2, …, 0.9 in steps of 0.05.

### Adding a sample

34. **Rejects non-finite.** Pressure stroke W=2 `[(0,0,0.8)]`: `(NaN,1,0.5)`, `(1,∞,0.5)`, `(−∞,1,0.5)`, `(1,1,NaN)`,
    `(1,1,∞)` all return false and change nothing. Plain stroke `[(0,0,−1)]`: `(NaN,4,–)`, `(4,4,NaN)`, `(4,4,∞)` the same.
35. **Pressure rules.** Pressure stroke `[(0,0,0.8)]`: `(10,0,–)`, `(10,0,0)`, `(10,0,−0.0)`, `(0.1,0,–)` return false and
    change nothing. Plain stroke `[(0,0,−1)]`: `(10,0,–)`, `(20,0,0)`, `(30,0,0.9)` each return true and append width −1.
    A plain stroke given `(100,0,0.9)` appends just one point.
36. **Minimum motion.** Plain `[(0,0,−1)]`: `(0,0)`, `(0.29,0)`, `(0.2,0.2)` → false; `(0.3,0)` → true. From
    `[(0,0,−1)]`, `(0.22,0.22)` → true. From `[(10,0,−1)]`, `(10.3,0)` → true.
37. **Distance from last stored point.** Plain `[(0,0,−1)]`, add x = 0.2, 0.4, 0.6, 0.8 (y = 0): results false, true,
    false, true; stored x = 0, 0.4, 0.8.
38. **First point thickens.** Pressure W=2 `[(0,0,0.4)]`: `(0.1,0,0.9)` → width 1.8; `(0,0,0.5)` → still 1.8;
    `(0.2,0,0.95)` → 1.9; `(0,0.29,0.3)` → 1.9; `(0,0,1)` → 2. All return false, one point, still at (0,0).
39. **No thickening otherwise.** Pressure `[(0,0,0.4),(5,0,0.4)]` given `(5.1,0,0.9)`: false, unchanged. Plain
    `[(0,0,−1)]` given `(0.1,0,0.9)`: false, unchanged.
40. **Empty stroke.** Pressure W=2, no points, `(3,4,0.5)` → true, `[(3,4,1)]`. Plain, no points, `(3,4,–)` →
    `[(3,4,−1)]`.
41. **Threshold of the width jump.** Pressure W=1: from `[(0,0,0.3)]`, `(5,0,0.59)` appends 1 point; `(5,0,0.6)` appends 1
    point (Δ is exactly 0.3). `(5,0,0.61)` appends `(2.5,0,0.61)`, `(5,0,0.61)`. From `[(0,0,0.61)]`, `(5,0,0.3)` appends
    `(2.5,0,0.3)`, `(5,0,0.3)`.
42. **Widths run one step ahead.** Pressure W=10 `[(0,0,2)]`, `(10,0,0.29)` → appends `(3.33333333,0,2.6)`,
    `(6.66666667,0,2.9)`, `(10,0,2.9)`.
43. **Falling width, 2-D.** W=2 `[(0,0,1.6)]`, `(8,4,0.45)` → appends `(2.66666667,1.33333333,1.13333333)`,
    `(5.33333333,2.66666667,0.9)`, `(8,4,0.9)`. W=2 `[(0,0,0.4),(4,0,0.4)]`, `(4,8,0.55)` → appends
    `(4,2.66666667,0.866666667)`, `(4,5.33333333,1.1)`, `(4,8,1.1)`; earlier points unchanged.
44. **Length bound.** W=10 `[(0,0,1)]` with pressure 0.5: `(1,0)` appends 3 points `(0.333333333,0,3.66666667)`,
    `(0.666666667,0,5)`, `(1,0,5)`; `(0.65,0)` appends `(0.325,0,5)`, `(0.65,0,5)`; `(0.5,0)` appends only `(0.5,0,5)`.
    W=10 `[(0,0,5)]`, `(0,1.3,0.1)` appends y = 0.325, 0.65, 0.975, 1.3 with widths 3, 2, 1, 1.
45. **No other cap.** W=100 `[(0,0,1)]`, `(1000,0,1)` → 331 points in all; the second is `(3.03030303,0,1.6)`, the
    second-to-last `(996.969697,0,100)`. W=10 `[(0,0,1)]`, `(1000000,0,0.195)` → appends 4 points at x = 250000, 500000,
    750000, 1000000 with widths 1.475, 1.7125, 1.95, 1.95.
46. **Pressure above 1 and zero width.** W=2 `[(0,0,2.6)]`, `(10,0,1.35)` → appends `(10,0,2.7)`. W=0 `[(0,0,0)]`,
    `(10,0,0.5)` → appends `(10,0,0)`.

### Finishing step

Unless said otherwise the stabiliser is a freshly created light stabiliser (no samples fed) and strokes have W=2.

47. **Lands under the minimum motion.** Pressure `[(0,0,0.8),(5,0,0.8)]`; mouse stabiliser from `(0,0,0.4)`, fed
    `(5,0,0.4)`; release `(5.1,0,0.5)` → returns 1, appends `(5.1,0,1)` (x exactly 5.1).
48. **Already there.** Same stroke, release `(5,0,0.9)` → 0, unchanged. Release at x = 5 + 1e-10 → 1, appends
    `(5.0000000001,0,1.8)`.
49. **Empty stroke** → 0.
50. **Lone point.** Pressure `[(0,0,0.4)]`, pen stabiliser from `(0,0,0.2)`: release `(0.1,0,0.9)` → returns 1, stroke
    `[(0,0,1.8),(0.1,0,1.8)]`. Same start, release `(10,0,0.2)` → `[(0,0,0.4),(10,0,0.4)]`.
51. **Zero release pressure.** Pressure `[(0,0,0.8),(2,0,0.8)]`; mouse stabiliser from `(0,0,0.4)`, fed `(8,0,0.5)`;
    release `(5,0,0)` → returns 4: `(2.75,0,0.88)`, `(3.5,0,0.92)`, `(4.25,0,0.96)`, `(5,0,1)`.
52. **No release sample.** Same stroke; mouse stabiliser from `(0,0,0.4)`, fed `(5,0,0.4)`; no release → returns 4,
    x = 2.75, 3.5, 4.25, 5, all width 0.8.
53. **Release without pressure on a pressure stroke.** `[(0,0,0.8),(5,0,0.8)]`, release `(9,0,–)` → returns 1,
    `(9,0,0.8)`.
54. **Plain stroke.** `[(0,0,−1),(2,0,−1)]`, release `(5,0,0.9)` → returns 4, x = 2.75, 3.5, 4.25, 5, widths −1.
55. **Catch-up point swallowed by the minimum motion.** Plain `[(0,0,−1),(2,0,−1)]`, release `(1,0,–)` → returns 1,
    appends `(1,0,−1)` only.
56. **All pressures zero.** Pressure `[(0,0,0)]`, pen stabiliser from `(0,0,0)`, release `(5,0,0)` → returns 1,
    `(5,0,0)`.
57. **Width-jump rule applies during catch-up.** W=10 `[(0,0,4),(4,0,4)]`, light pen stabiliser from `(0,0,0.4)`, release
    `(4.7,0,1.0)` → returns 2: `(4.35,0,10)`, `(4.7,0,10)`.

### Whole strokes

W=2 pressure stroke (pen) or plain stroke (mouse) started at the first sample `(10,10)`. Stabiliser created from it
`@ 0`. Raw samples fed at t = 4, 8, 12, 16, 20, each output added to the stroke: positions (13,10), (16,10), (19,11),
(21,13), (22,16) with pen pressures 0.5, 0.6, 0.6, 0.7, 0.7 (first sample 0.5). Then finishing step with release (22,17),
pressure 0 for the pen, none for the mouse.

58. **Light pen.** Smoothed outputs `(11,10,0.5)`, `(13,10,0.533333333)`, `(16,10.3333333,0.566666667)`,
    `(18.6666667,11.3333333,0.633333333)`, `(20.6666667,13.3333333,0.666666667)`. Stored before pen-up: `(10,10,1)`,
    `(11,10,1)`, `(13,10,1.06666667)`, `(16,10.3333333,1.13333333)`, `(18.6666667,11.3333333,1.26666667)`,
    `(20.6666667,13.3333333,1.33333333)`. Finishing returns 6: `(21.1265432,13.8580247,1.34444444)`,
    `(21.491358,14.417284,1.35555556)`, `(21.7611111,15.0111111,1.36666667)`, `(21.9358025,15.6395062,1.37777778)`,
    `(22.0154321,16.3024691,1.38888889)`, `(22,17,1.4)`.
59. **Strong pen.** Stored before pen-up: `(10,10,1)`, `(10.7466667,10,1.04)`, `(11.7502222,10.0666667,1.08)`,
    `(13.2294519,10.3155556,1.16)`, `(15.1375565,10.898963,1.24)` (the first output, (10.2,10), is under 0.3 pt and not
    stored). Finishing returns 13; the first added point is `(15.8641186,11.1447964,1.25230769)`, the seventh
    `(19.5281046,13.4019667,1.32615385)`, the twelfth `(21.6708015,16.3072123,1.38769231)`, the last `(22,17,1.4)`.
60. **Strong mouse.** Stored before pen-up (all width −1): (10,10), (10.4604167,10), (11.0656597,10.0416667),
    (11.9414126,10.1951389), (13.0487243,10.5503588). Finishing returns 15; the first added point is
    (13.7757755,10.7994959), the last is exactly (22,17).
61. **Append-only property.** For light and strong pen: 80 samples `(10+1.5i, 50+20·sin(i/5), 0.3+0.08·(i mod 7))`,
    mixed 4.17 ms and 16.7 ms spacing. After every addition and after the finishing step, all points stored earlier
    (other than the width of a then-lone first point) are unchanged, and the final point is at exactly the release
    position.

## 7. Out of scope

Starting, finishing and previewing a stroke; the fountain-pen pressure curve and mapping device pressure to a sample;
choosing sample times; later correction of estimated stylus force; shape recognition, scratch-out detection, rendering,
and file reading or writing. Other stabilisation methods (dead zone, velocity-weighted averaging) are not offered.
