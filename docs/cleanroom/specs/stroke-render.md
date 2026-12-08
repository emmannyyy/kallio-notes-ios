# Spec: stroke rendering (`stroke-render`)

Approved by the review gate (Lead E), 2026-12-08. 45 acceptance tests.

## 1. Purpose and scope

Paint one pen or highlighter stroke into a Core Graphics context. The same painter is used for live (wet) ink,
page tiles, thumbnails, selection previews, the ink raster used by handwriting search, and PDF export, so a stroke
must look the same everywhere. It covers pressure (variable-width) and constant-width strokes, cap styles, dash
patterns, filled shapes, highlighter compositing, dots, and painting only part of a stroke.

## 2. Data

### 2.1 Coordinates

Points are in **page points, x to the right, y downwards**. The caller has already set the context's transform so
that page points map to the destination (the painter adds no flip, scale or offset of its own). All lengths below
(widths, dash lengths, phase) are in page points.

### 2.2 Inputs

A `Stroke` (or the same values passed loose):

- `tool`: a string. Only exactly `"highlighter"` is a highlighter. Anything else (`"pen"`, `"eraser"`, unknown) is
  painted as pen ink.
- `color`: `Rgba` bytes. **The colour's alpha is ignored**; the painter uses r, g, b only.
- `width`: the nominal width (a diameter). Used by constant-width strokes and by all highlighter strokes.
- `points`: ordered list of `StrokePoint` (x, y, z). `z` is a width (diameter) or the value **-1 = "no width"**.
- `fill`: `-1` = not filled; otherwise a fill opacity out of 255.
- `cap`: `CapStyle` round / butt / square.
- `dashes`: list of lengths, alternately on and off. Empty = solid.
- Optionally, an **index range** into the points (paint only those points).
- Optionally, a **starting phase**: how far into the dash pattern the first painted point is (default 0).

`Stroke` values are never modified.

### 2.3 What `z` means

`z` of point *i* is the width of the **segment from point i to point i+1**. The last point's `z` is never used as a
width (in files and in committed strokes it is -1).

(File-format fact: a `.xopp` pressure stroke stores `width="nominal w1 w2 … w(n-1)"`, one width per segment.)

### 2.4 Which kind of stroke

- **Highlighter** (`tool == "highlighter"`): always constant width = `width`. Point `z` values are ignored.
- Otherwise, if **any** painted point has `z != -1` (NaN counts as "not -1"): **pressure stroke**.
- Otherwise (every `z` is exactly -1): **constant-width stroke**.

## 3. Required results

### 3.1 General

- Fewer than 2 points (after applying the range): paint nothing.
- Anti-aliasing is on. A pixel's coverage is proportional to how much of it the shape covers.
- All ink of one outline is anti-aliased **as one shape**. Overlaps within one stroke (self-crossings, many short
  segments, joins) must not make ink or edges heavier than a single coverage.
- The painter works in an 8-bit sRGB RGBA bitmap, an 8-bit device-gray bitmap, and a PDF context. It must not
  depend on the destination having pixel dimensions.
- In a PDF context the output stays vector (paths and, where needed, transparency groups): no raster images.
- The context's graphics state is the same after the call as before. The result does not depend on any line width,
  line cap, line join, dash, colour or current path the caller left in the context. The caller's transform and clip
  apply. Callers use normal blend mode and global alpha 1; behaviour under other values is unspecified.

### 3.2 Pressure strokes (pen tool)

**Segment i is painted if and only if `z_i > 0`** (so 0, negative, -1 and NaN leave a gap).

The inked set is the **union, over all painted segments, of the capsule**: all points within distance `z_i / 2` of
the straight segment from point *i* to point *i+1*.

Consequences (all follow from the union):

- Each segment has a **constant** width. The width does **not taper** between points and there are no slanted
  tangent lines between circles of different radius. A change of width is a step.
- Where two segments meet, the corner is rounded, and the disc of the **larger** of the two radii shows at the
  shared point. The inner side of a corner is just the overlap of the two bands.
- It does not matter if a width changes faster than the distance between points, or if a segment is much shorter
  than its width: the union still applies. One short wide segment between thin ones shows as a fat blob of exactly
  its own capsule.
- Both stroke ends and both sides of every gap are **round** (semicircle of the adjacent painted segment's radius).
  **The stroke's `cap` setting has no effect on pressure strokes**, and `width` has no effect either.
- Coincident consecutive points are a zero-length capsule (a disc). They must never remove ink from neighbours.

The union is filled opaque in the stroke colour.

If no segment is painted, the outline paints nothing.

### 3.3 Constant-width strokes

The outline is an ordinary stroked polyline through all the points, line width `width`, **round joins** (never
miter or bevel), with the stroke's cap:

- **round**: each open end extends by a half disc of radius `width/2`.
- **butt**: ink stops flat at the end point.
- **square**: ink extends `width/2` past the end point, with square corners.

This is exactly Core Graphics path stroking; matching it is the goal.

### 3.4 Dash patterns

**Validity.** A dash list is used only if it is non-empty, every entry is finite and ≥ 0, **and** the sum of the
entries is greater than 0.000001. Any other list (including `[]`, `[0]`, `[0,0]`, negative, NaN or infinite
entries) paints the stroke **solid**, pixel-identical to no dashes. This applies to every stroke kind, and a bad
list must never hang or crash.

**Meaning.** Entries are lengths in page points measured **along the polyline's centre line** (arc length), not
scaled by the stroke width or the zoom. They alternate on, off, on, off, …, starting "on". The list repeats; with
an **odd count** the on/off roles swap on each repetition (`[5]` = 5 on, 5 off; `[4,2,1]` = 4 on, 2 off, 1 on,
4 off, 2 on, 1 off), so the full period of an odd list is twice its sum.

**Continuity.** The pattern runs continuously along the whole painted stroke, around corners and through every
point. On pressure strokes it also **continues across gaps**: unpainted segments (leading ones too) still consume
pattern length.

**Starting phase.** With phase φ, the first painted point (of the range) is φ along the pattern. φ is taken modulo
the full period. Negative, NaN or infinite φ means 0.

**How dash ends look.**

- Constant width and highlighter: each dash gets the stroke's `cap` (round and square caps therefore make each dash
  `width` longer than its length; butt does not). A zero-length "on" entry shows a dot with round caps and nothing
  with butt caps.
- Pressure: every dash end is **round** whatever `cap` says. The inked set is the union, over each painted segment
  *i* and each part of it lying in an "on" interval, of the capsule of radius `z_i/2` around that part. A dash that
  spans a point therefore changes width there. A zero-length "on" entry is a disc.
- Where a dash begins or ends exactly on a stroke point where the width changes, either neighbouring radius is
  acceptable for that tip. No ink may be missing or distorted because a dash boundary falls on a point.

### 3.5 Dots (two identical points)

A dot is a painted point list of **exactly two points with identical x and y**.

- Constant width, round cap: a filled disc of diameter `width`. Dashes and phase are ignored.
- Constant width, butt cap: nothing.
- Constant width, square cap: the platform's native result for stroking a zero-length path with a square cap,
  which is a square of side `width` centred on the point and **turned 45°**.
- Highlighter: the same rules, composited as highlighter.
- Pressure with first `z > 0`: a filled disc of diameter `z` of the first point. `cap`, `width`, dashes and phase
  are ignored. First `z ≤ 0` or NaN: nothing.
- The same applies when splitting at gaps leaves one painted segment of zero length: it is a disc.
- Three or more identical points are not a "dot" by the definition above, but must give: constant width as native
  stroking does (round cap: a disc; butt: nothing); pressure: the union of the discs.

### 3.6 Filled pen strokes

When the stroke is not a highlighter and `fill != -1`:

1. First the **polygon through the painted points** (implicitly closed from last back to first, non-zero winding
   rule, so the middle of a self-crossing star is filled) is filled with the stroke colour at opacity `fill/255`,
   normal blending. Values below 0 act as 0, above 255 as 255.
2. Then the outline is painted **opaque** on top, by the pressure or constant-width rules. Dashes apply to the
   outline only; the fill is always whole.

With a range, the polygon is that of the range's points only.

### 3.7 Highlighter

Highlighter ink is composited with the **multiply** blend mode. Per channel, over an opaque backdrop B with
highlighter colour S, opacity α and shape coverage c (all 0–1):  result = B · (1 − c·α·(1 − S)).

- **Unfilled** (`fill == -1`): α = **0.47**. The whole stroke is one shape composited once, so a stroke that crosses
  itself does not darken. Two separate highlighter strokes do darken where they overlap.
- **Filled** (`fill != -1`): α = `fill/255` (0.47 is **not** also applied). The shape is the union of the filled
  polygon (rule as in 3.6) and the constant-width outline (with cap, joins, dashes). Both are drawn opaque into one
  group and the group is composited **once** with multiply at α, so the outline and interior have the same colour and
  their overlap does not darken. `fill = 0` is invisible.

The highlighter always uses constant `width`; point widths are ignored.

The live-ink overlay relies on this: painting the highlighter's points as opaque **pen** ink on a transparent layer
and then compositing that layer with multiply at 0.47 gives the same picture as painting the highlighter stroke.
The 0.47 value is shared with that overlay.

### 3.8 Painting an index range

Painting a half-open index range `[a, b)` is the same as painting a stroke made of only those points:

- Segments a … b−2 are painted; point b−1's `z` is not used.
- Pressure/constant detection, dot detection, fill polygon and end caps apply to that sub-list.
- The starting phase refers to point a.
- The point array is only read (no whole-array copy). Cost is proportional to the length of the range, not of the
  whole stroke.
- A range with fewer than 2 points paints nothing. Callers always pass ranges inside the array.

### 3.9 Incremental (wet ink) consistency

Live ink is painted as several overlapping or adjoining ranges. For round-cap, unfilled strokes: painting
`[0, k+1)` with phase 0 and then `[k, n)` with phase = (arc length from point 0 to point k) must match painting the
whole stroke once, apart from slight anti-aliasing differences at the seam. This holds for constant and pressure
strokes, solid and dashed.

### 3.10 Ink bounds (other code culls and clips by this)

Let W = the larger of `width` and the largest finite point `z`. No ink lies farther than W/2 from the stroke's
polyline (round and butt caps, joins), or (W/2)·√2 (square caps), plus at most 1 pixel of anti-aliasing.

## 4. Compatibility numbers

| Item | Value |
|---|---|
| "No width" marker in `z` | exactly -1 |
| Segment painted on a pressure stroke | only if its start point's `z` > 0 |
| Highlighter opacity, unfilled | 0.47, multiply |
| Highlighter opacity, filled | fill / 255, multiply, one group |
| Pen fill opacity | fill / 255, normal blend |
| `fill` "none" | -1 |
| Joins | always round |
| Caps, pressure strokes | always round |
| Dash list valid | non-empty, all finite and ≥ 0, sum > 1e-6 |
| Full period of a dash list | sum (even count), 2 × sum (odd count) |
| `.xopp` named patterns (the painter just paints the lengths given) | dot `[0.5, 3]`, dash `[6, 3]`, dashdot `[6, 3, 0.5, 3]` |
| Colour alpha | ignored |

## 5. Edge cases

| Input | Required result |
|---|---|
| 0 or 1 point | nothing |
| All pressure widths ≤ 0 / NaN | no outline |
| Every `z` is -1 except the last | pressure stroke with no painted segment: no outline |
| Constant stroke or highlighter, `width` 0, NaN, +∞ or negative | no outline (a fill, if any, is still painted); no crash |
| Very large finite `width` (e.g. 1e6) | covers the area |
| NaN or ±∞ coordinate in a point | no crash, no hang; segments with two finite ends are still painted. What happens next to the bad point is unspecified |
| ±∞ coordinate in a **dashed** pressure stroke | must return (no endless loop) |
| Huge finite coordinates or widths (≥ 1e9) | no crash or hang; picture unspecified |
| Huge finite phase (e.g. 1e15) | taken modulo the period |
| `z` = +∞ | no crash or hang; other segments unspecified |
| Invalid dash list | solid |
| `fill` outside 0…255 and ≠ -1 | opacity clamped to 0…1 |

## 6. Acceptance tests

**Setup unless stated.** Bitmap W×H, 8-bit premultiplied sRGB, filled opaque white; transform: pixel = S × page
point, y down, origin top-left. Pixel (x, y) = column, row from the top (its centre is at x+0.5, y+0.5).
Tool pen, colour black (0,0,0), fill -1, cap round, no dashes, phase 0. A point written `(x,y)` has z = -1;
`(x,y,w)` has z = w.

**Terms and tolerances.** "ink" = every channel within 8 of the ink colour; "paper" = within 2 of the background;
"inked run a–b" along a row/column = the maximal run of pixels with red < 128, each end ±1 px; "column coverage" =
sum over the column of (255 − red)/255; "area" = the same sum over the whole bitmap; colour triples ±3 unless
stated.

### Constant width

1. **Caps.** 200×80, S=4, (10,10)→(40,10), width 4. Rows 32–47 of column 100 are ink; rows 31 and 48 paper.
   Inked columns: round 32–167, butt 40–159, square 32–167. Areas ±1 %: round 2120, butt 1920, square 2176.
   Pixel (33,33): ink for square, paper for round and butt.
2. **Round join.** 200×200, S=4, (10,30)→(30,30)→(30,10), width 8, butt. (130,130) ink; (131,131) grey 207 ±30;
   (134,134) paper (a miter would ink it).
3. **Anti-aliasing.** 40×20, S=1, width 1, (5,10.5)→(35,10.5): (20,10) ink, (20,9) and (20,11) paper. Same at y=10:
   (20,9) and (20,10) are grey 128 ±10, (20,8) and (20,11) paper. 200×80, S=4, width 0.85, (10,10)→(40,10):
   column 100 coverage 3.4 ±0.2.

### Pressure outline (240×160, S=4 unless stated)

4. **Widening step.** (10,20,4),(30,20,12),(50,20), width 99 (ignored). Column coverage: col 60 = 16, col 100 = 28,
   col 140 = 48, col 160 = 48 (each ±1). Inked columns 32–223, rows 56–103. (80,73) ink, (80,71) paper; (160,57)
   ink, (160,55) paper. Area 6651 ±1 %.
5. **Narrowing step.** (10,20,12),(30,20,4),(50,20). Column coverage: col 60 = 48, col 100 = 48, col 140 = 25,
   col 180 = 16 (±1). Area 6651 ±1 %.
6. **Width changes faster than distance.** (20,20,2),(21,20,16),(22,20,2),(40,20). Ink at (84,50), (84,110),
   (54,80), (120,80); paper at (120,84), (120,70). Inked bounds columns 52–163, rows 48–111. Area 3815 ±1 %.
7. **Corner.** 200×200, (10,30,8),(30,30,8),(30,10). (130,130) ink; (131,131) grey 207 ±30; (134,134) paper;
   (105,105) ink; (103,103) paper.
8. **Union property.** For these point lists, compare with a super-sampled (≥ 8×8 per pixel) rasterisation of the
   union of capsules: no pixel differs by more than 0.25 coverage, area within 1 %:
   (a) (10,15,8),(50,20,8),(12,28); (b) (10,20,8),(50,20,4),(25,20); (c) (10,10,5),(45,30,5),(45,10,5),(10,30,5),(10,5);
   (d) (5,10,7),(9,30,2),(13,10,7),(17,30,2),(21,10,7),(25,30);
   (e) (20,20,10),(20.5,20,10),(21,20.5,10),(21,21,10),(20.5,21.5,10),(25,25);
   (f) the "wave": for i = 0…60, x = 5+0.8i, y = 20+10·sin(i/7), z = 2+1.5·sin(i/5), last z = -1.
9. **No heavier edges from many segments.** 40×20, S=1, 61 points (5+0.5i, 10, 1): (15,9), (15,10), (25,9) grey
   128 ±10; (15,8), (15,11) paper.
10. **Coincident points.** (10,20,4),(30,20,6),(30,20,6),(40,30,4),(50,30): (120,80) is ink; area 3576 ±1.5 %.
    (20,20,6),(20,20,6),(20,20): a full disc, area 452 ±2 %.
11. **Cap ignored.** (10,20,8),(50,20) with cap butt: inked columns 24–215, rows 64–95.
12. **Last z ignored.** (10,20,4),(30,20,12),(50,20,L) for L = -1, 0, 50: the three bitmaps are identical.

### Gaps (240×80, S=4)

13. (10,10,4),(20,10,4),(30,10,g),(40,10,4),(50,10) for g = 0, -2, -1, NaN: row 40 inked runs 32–127 and 152–207.
14. width 6: (10,10,0),(20,10,4),(30,10,4),(40,10) → row 40 run 72–167 only. (10,10,4),(20,10,4),(30,10,0),(40,10)
    → run 32–127 only. (10,10,0),(20,10,0),(30,10) and (10,10),(20,10),(30,10,5) → bitmap all white.

### Dashes (240×80, S=4; line = (10,10)→(50,10), width 2)

15. **Butt runs, row 40.** `[6,3]`: 40–63, 76–99, 112–135, 148–171, 184–199. `[5]`: 40–59, 80–99, 120–139, 160–179.
    `[4,2,1]`: 40–55, 64–67, 84–91, 96–111, 120–123, 140–147, 152–167, 176–179, 196–199.
16. **Round and square.** `[6,3]`: runs 36–67, 72–103, 108–139, 144–175, 180–203 for both. Areas ±1.5 %: butt 896,
    round 1146, square 1216. `[0,5]` round: dots (8 px runs) starting at 36, 56, 76, …, 176 (anything at the very
    end point is unspecified); `[0,5]` butt: nothing.
17. **Phase**, butt, `[6,3]`: φ=2, 11 and 20 each give 40–55, 68–91, 104–127, 140–163, 176–199. φ=4.5 starts
    40–45, 58–81. φ=9, -3, NaN, +∞ equal φ=0. `[5]`: φ=7 gives 52–71, 92–111, 132–151, 172–191; φ=10 equals φ=0;
    φ=12 starts 40–51, 72–91.
18. **Around a corner.** 200×200, (10,10)→(20,10)→(20,40), butt, `[8,4]`: row 40 run 40–71; column 80 runs 48–79,
    96–127, 144–159.
19. **Dashed pressure.** (10,10,2),(30,10,2),(50,10), `[6,3]`: row 40 runs 36–67, 72–103, 108–139, 144–175, 180–203,
    identical for cap round and butt. With φ=3: 36–55, 60–91, 96–127, 132–163, 168–199.
20. **Round dash ends on pressure.** (10,10,4),(30,10,4),(50,10), `[6,6]`: row 40 runs 32–71, 80–119, 128–167,
    176–207; row 33 runs 35–68, 83–116, 131–164, 179–204 (shorter, because the ends are semicircles).
21. **Pattern crosses gaps.** `[6,3]`: (10,10,2),(20,10,0),(27,10,2),(50,10) → row 40 runs 36–67, 72–83, 108–139,
    144–175, 180–203. (10,10,0),(17,10,2),(50,10) → runs 72–103, 108–139, 144–175, 180–203.
22. **Dashed union property.** 240×160. For patterns `[6,3]`, `[0.5,3]`, `[6,3,0.5,3]`, `[5]`, `[4,2,1]`, `[0,5]`, on
    both the wave of test 8f and (10,20,4),(25,20,4),(25,35,8),(55,35): matches the super-sampled union of dashed
    capsules (3.4) to within 1.5 % of area, and no pixel that should be fully ink is paper. The second path has dash
    boundaries exactly on its points; it must show no notches. For `[5]` on it, area 5442 ±1.5 % (corrected at the gate on 2026-12-08: the draft stated 6251, which does not follow from §3.4; an independent brute-force union gives 5442). The wave also
    matches with φ = 7.3.
23. **Invalid lists are solid.** For `[0,0]`, `[0]`, `[-2,4]`, `[NaN,4]`, `[+∞,4]`, `[4,-0.5]`, `[1e-7]`, on both the
    constant line and (10,10,2),(50,10): bitmap identical to the undashed one; the call returns.
24. **Huge phase.** 80×80, (2,10)→(18,10), width 2, `[6,3]`, φ = 1e15 (≡ 1 mod 9), constant and with first z=2:
    row 40 runs 4–31 and 36–67.

### Dots (80×80, S=4, points (10,10),(10,10))

25. **Constant, width 6.** round: disc, inked columns and rows 28–51, area 452 ±2 %, and the same with dashes
    `[0.5,3]` φ=2. butt: all white. square: area 576 ±2 %; (40,40), (40,25), (25,40), (54,40), (40,54) ink; (29,29),
    (50,50), (40,22) paper. Three identical points, round: area 452 ±2 %.
26. **Pressure.** z=8 on the first point, width 2, any cap, with or without dashes: disc, inked 24–55 both ways,
    area 804 ±2 %. First z = 0 or -3: all white.
27. **Too few points.** [], [(10,10)], [(10,10,5)]: all white.

### Range

28. 200×80, S=4, points (10,10),(20,10),(30,10),(40,10), width 2: range 1..<3 → row 40 run 76–123; 2..<4 → 116–163;
    0..<4 → 36–163; 0..<0 and 1..<2 → white.
29. (10,10,2),(20,10,6),(30,10,10),(40,10), range 1..<3: inked columns 68–131, rows 28–51 (only the width-6 segment).
30. **Seam consistency.** 240×160, S=4, the wave, once with all z=-1 (width 2) and once with its pressures; dashes
    none, `[6,3]`, `[0.5,3]`. Painting 0..<31 then 30..<61 with φ = arc length to point 30, versus one full paint:
    fraction of pixels differing by > 12 in any channel < 0.5 %, none differing by > 96.

### Highlighter (S=1, colour yellow (255,255,0) unless stated)

31. 40×20, (5,10)→(35,10), width 8, pixel (20,10): on white (255,255,135); on (128,128,128) → (128,128,68); on black
    (0,0,0); on red (255,0,0); on blue (0,0,255) → (0,0,135). Black highlighter on white: (135,135,135). Colour
    alpha 10 gives the same as alpha 255. A dot at (20,10) gives (255,255,135) there.
32. Same line with `fill` = 0 / 64 / 128 / 255 on white → white / (255,255,191) / (255,255,127) / (255,255,0).
33. First point z=18, width 4: (20,9),(20,10),(20,11) = (255,255,135); (20,6), (20,14) white (z ignored).
34. 60×60. One stroke (10,30)→(50,30)→(50,50)→(30,50)→(30,10), width 8: (30,30), (20,30), (30,18) all
    (255,255,135). Two separate strokes (10,30)→(50,30) and (30,10)→(30,50): (30,30) = (255,255,71).
35. **Filled square** 60×60, (10,10),(50,10),(50,50),(10,50),(10,10), width 8. fill 128: (30,30), (30,10), (30,8),
    (30,12) all (255,255,127); (30,3) white. fill 64 → (255,255,191), fill 255 → (255,255,0) likewise. fill -1:
    (30,30) white, (30,10) (255,255,135). Width 4, fill 128, dashes `[6,6]`: (30,30), (13,10), (19,10), (13,8) =
    (255,255,127); (19,8) white.
36. **Overlay equivalence.** 40×20, line (5,10)→(35,10), width 7.5: pen-yellow painted on a transparent bitmap and
    composited onto white with multiply at 0.47 equals the highlighter paint within 2 per channel everywhere.
37. **PDF.** 60×60 PDF page with a (128,128,128) background: the filled square of test 35 (fill 128) and a width-4
    unfilled line (2,55)→(58,55); rasterised at 1 px/pt: (30,30), (30,10), (30,12) ≈ (128,127,64); (30,55) ≈
    (128,128,68); (30,2) background. The PDF contains no image objects.

### Pen colour and fill (60×60, S=1, colour red; square as in 35, width 4)

38. `fill` 0 / 64 / 128 / 255 / -5 / 300 → centre (30,30) white / (255,191,191) / (255,127,127) / red / white / red;
    outline pixels (30,8), (30,10), (30,11) are red in every case. With every outline z=4 (pressure) and fill 64:
    (30,30) and (30,13) are (255,191,191), (30,10) red.
39. (10,10)→(50,10)→(50,50), width 2, fill 255: (40,20) red, (20,40) white (implicitly closed polygon). A five-point
    star (pentagram) centred on (30,30), radius 25, drawn in one closed stroke with fill 255: centre red.
40. Colour (12,200,99) with alpha 10 paints (12,200,99). Tool `"eraser"`, colour red, paints opaque red.

### Context behaviour and robustness

41. With an ambient dash `[1,1]`, line width 20, butt cap and red fill colour set beforehand, test 15's solid line
    is identical to a clean context's, and a rectangle filled afterwards without setting a colour is still red.
42. 40×20 8-bit gray context (white, y flipped by the caller), black width-4 line (5,5)→(35,5): gray value at
    (20,5) is 0, at (20,15) is 255.
43. 200×80, S=4, width 4, (5,10),(15,10),(v,10),(30,10),(40,10) for v = NaN and +∞, once constant and once with
    z=4: returns; (40,40) and (140,40) are ink. With z=4 and dashes `[6,3]`: returns within 5 s.
44. (2,10)→(18,10) on 80×80, S=4: width 0, -3, NaN, +∞ → all white; width 1e6 → all black.
45. **Speed** (debug build on a Mac). Painting a 20 000-point pressure stroke once, solid, `[6,3]` or filled: < 0.08 s (tightened at the gate on 2026-12-08; it is redrawn for every tile).
    Painting a 10-point range of it 1000 times (with and without dashes): < 0.2 s.

## 7. Out of scope

Smoothing, pressure curves and turning pen samples into points; choosing or scaling dash patterns per width;
reading/writing `.xopp`; deciding which strokes to redraw, culling, tile and wet-frame planning; hit testing and
erasing; page backgrounds, text and images; selection chrome and handles.
