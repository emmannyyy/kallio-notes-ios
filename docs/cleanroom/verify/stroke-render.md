# Black-box verification: `stroke-render`

2026-12-08. OLD = `origin/master` (73091e7). NEW = the same tree with the clean-room unit swapped in.
Debug builds on macOS. Only inputs and outputs are described here.

## Verdict: DIFFERS (in edge cases; everyday ink matches within tolerance)

- Constant-width and highlighter strokes, solid or dashed, filled or not, with 3 or more distinct points or an
  ordinary line: **pixel-identical** in all 240 fuzz cases of those classes.
- Solid pressure strokes: anti-aliasing differences only (max channel difference 13/255).
- Visible differences are limited to: dash tips on stroke points (pressure), dashes at the very end of a stroke
  (pressure), dashed or repeated-point "dots", and invalid input.
- Two things in NEW are worth fixing or accepting knowingly: **PDF outlines slightly larger than the shape**
  (D1) and **slower long pressure strokes** (D2).

## Existing tests

| Run | OLD | NEW |
|---|---|---|
| `StrokePainterTests`, `PageRendererTests`, `AppendStrokeTests`, `WetInkPlannerTests`, `FixtureRenderTests`, `PdfExportTests`, `WhiteboardRenderTests` | 47/47 pass | 47/47 pass |

No test passes in OLD and fails in NEW. The only change needed to compile was a private `dashesPaint` helper
at the bottom of `StrokePainterTests.swift` (the new sources do not have it). The public API is the same.

### Closeness to desktop Xournal++ 1.2.7

| Reference | OLD | NEW |
|---|---|---|
| Plain page: pixels > 8 / > 16, max difference | 0.28 % / 0 %, max 16 | 0.28 % / 0 %, max 14 |
| Line styles, solid / dash / thick dot / thick dash-dot / dashed highlighter bands: pixels > 16, max | 0, max ≤ 11 | identical figures (0, max ≤ 11) |
| Line styles, dotted fountain band: pixels > 16, max | 4 of 7000, max 46 | 4 of 7000, max 47 |
| Fixture `strokes`: pixels > 8, ink-mass gap | 1.0326 %, 0.0311 | 1.0332 %, 0.0311 |
| All other fixture pages | | same printed figures as OLD |

## Spec tests (`StrokeRenderSpecTests`, 49 methods)

**NEW:** 48 pass; only `test22_statedAreaForFiveOnCorner` fails (see below).

**OLD:**

| Test | Result on OLD | Expected |
|---|---|---|
| 10, coincident points | (120,80) is paper; area 3469 | ink; 3576 ± 1.5 % |
| 10, three coincident pressure points | area 225.6; (80,80) paper | full disc, 452 ± 2 % |
| 22, stated area | 6031.9 | 6251 ± 1.5 % (the number is wrong, see below) |
| 43, non-finite coordinates | **never returns** (+∞ with a dashed pressure stroke); run killed after 10 min | returns within 5 s |
| 44, extreme widths | not all white (a negative width paints a thin line) | all white |
| extra: 2401-point union | worst pixel error 0.46 solid, 0.50 `[6,3]` (limit 0.25); `[6,3]` area 2465.8 | 2417.7 ± 1.5 % |
| extra: huge and infinite values | **never returns** (killed after 60 s) | < 5 s |

All other tests, including the test 22 union property and test 45 (speed), pass on OLD.

## Spec test 22: which number is right

Path (10,20,4), (25,20,4), (25,35,8), (55,35), dashes `[5]`, 240×160 at 4 px/pt. The path is 60 pt long, so the
pattern is on at 0–5, 10–15, 20–25, 30–35, 40–45, 50–55, and a seventh dash would begin exactly at the end.

Independent brute force (distance to segment, union of the capsules written out by hand, 16×16 samples per pixel):

| Shape | Area |
|---|---|
| Union of the six dashed capsules (§3.2/§3.4) | **5442.0** |
| Same, plus radius-2 tips at the interior points (either-radius allowance) | 5442.0 |
| Same, plus a zero-length dash (radius 4) at the last point | 6037.5 |
| NEW | **5436.9** (−0.09 % from 5442.0) |
| OLD | **6031.9** (−0.09 % from 6037.5) |

**6251 is wrong; it matches neither reading.** The correct value is **5442** if nothing is painted for a dash that
would start at the very end, or **6037** if a dot is painted there. NEW does the first, OLD the second.
(Inference only: 6251 is very close to 5442 plus the end disc's 804 added without removing their overlap, 6246.)
Suggested spec text: "area 5442 ± 1.5 % (anything at the very end point is unspecified)", and the test should then
allow 5442 to 6037.

## Differential fuzz

720 strokes from a fixed seed, 60 in each of 12 classes, 256×256 at 4 px/pt. A third were also exported to PDF and
re-rasterised, a third drawn at 32×, a third drawn rotated, non-uniformly scaled and clipped on a transparent
bitmap.

Main renders: **431 identical, 611 within 8/255, 662 within 32/255, 58 with some pixel beyond 32.**

| Class | identical | any pixel > 32 | max channel diff | worst % of pixels > 8 / > 32 | ink-area difference (NEW vs OLD) |
|---|---|---|---|---|---|
| constant solid | 60/60 | 0 | 0 | 0 / 0 | 0 |
| constant dashed | 60/60 | 0 | 0 | 0 / 0 | 0 |
| highlighter unfilled | 60/60 | 0 | 0 | 0 / 0 | 0 |
| highlighter filled | 60/60 | 0 | 0 | 0 / 0 | 0 |
| pressure solid | 3/60 | 0 | 13 | 0.02 / 0 | −0.33 … +0.63 % |
| pressure dashed | 12/60 | 0 | 14 | 0.00 / 0 | −0.06 … +0.15 % |
| pen filled | 33/60 | 0 | 18 | 0.01 / 0 | −0.03 … +0.23 % |
| index range + phase | 44/60 | 0 | 17 | 0.01 / 0 | −0.07 … +0.06 % |
| pressure with gaps | 9/60 | 14 | 58 | 1.07 / 0.11 | −1.01 … +0.39 % |
| dash boundaries on points | 28/60 | 20 | 253 | 1.41 / 1.33 | −7.0 … +34.9 % |
| dots | 30/60 | 20 | 229 | 5.64 / 5.64 | −8.1 … +100 % |
| degenerate (repeated points) | 32/60 | 4 | 237 | 1.04 / 1.02 | −0.1 … +100 % |

Against a brute-force reference of the spec union (pressure strokes, and round-cap constant strokes, no fill),
NEW is never worse than OLD on bitmaps. No NEW case has ink missing where the shape is solid, or ink where the shape
is empty. OLD has one case with missing ink. A few wide constant-width round-cap strokes differ from the ideal union
by more than 0.25 coverage at some pixels, identically in OLD and NEW (platform stroking).

## Difference classes

Images are in `stroke-render-shots/` (OLD | NEW | difference; green = NEW has more ink, red = OLD has more).

### A. Dash that begins on a stroke point where the width changes (pressure only)
OLD also shows a round tip of the **preceding** segment's radius at that point; NEW shows only the radius of the
segment the dash runs along. A dash that *ends* on a point is identical in both.
Example: (10,20,8),(20,20,2),(40,20), a dash starting at 10 pt: area OLD 1824, NEW 1173.
Fuzz: part of the 20 "on-point" cases (NEW down to −7 % area). **Spec: both allowed** (§3.4, "either radius").
Shots 03, 10.

### B. Zero-length "on" entry on a stroke point (pressure only)
OLD uses the **preceding** segment's radius; NEW uses the **larger** one.
Example: (10,20,2),(20,20,8),(40,20), `[0,10,0,100]`: area OLD 100, NEW 853. Test-22 path with `[0,5]`:
OLD 5144, NEW 5540. Fuzz: dotted-on-point cases, NEW up to +35 % area at 4 px/pt and +94 % in one 32× view.
**Spec: both allowed.** This is the most visible change for dotted pressure lines whose dots land on points
(rare with real pen coordinates). Shots 02, 04, 09.

### C. Dash that would begin exactly at the last point (pressure only)
OLD paints a round dot of the last segment's radius; NEW paints nothing. Constant-width strokes paint nothing in
both. Example: (2,10,2),(38,10), `[6,3]`: area OLD 1018, NEW 968. The same appears for phases −1, NaN, +∞
(which act as 0). **Spec: not stated** (test 16 calls the end point unspecified). NEW is consistent with
constant-width strokes. Shots 01, 05.

### D1. PDF export: pressure outlines slightly larger than the shape (NEW only)
In PDF contexts, some chains of segments that are short compared with their width come out **bigger than the spec
union**. Bitmaps of the same strokes are correct, and a single dot or single segment in PDF is exact
(widths 0.5 to 20 pt, within 0.4 %).

| Fuzz case | true area (4 px/pt units) | OLD PDF | NEW PDF | max ink outside the true shape (NEW) |
|---|---|---|---|---|
| 177 | 40.1 | 40.0 | 43.3 (+8 %) | 0.051 pt (7 % of radius) |
| 141 (`[0.5,3]`) | 23.8 | 23.8 | 26.3 (+10.5 %) | 0.085 pt (22 % of radius) |
| 87 (`[6,3,0.5,3]`) | 286.4 | 286.7 | 295.0 (+3 %) | 0.092 pt (14 % of radius) |

Measured with `pdftoppm` at 32 px/pt; the system PDF rasteriser agrees. OLD's excess is ≤ 0.007 pt.
Of 216 non-blank PDF cases, NEW's PDF raster differs from its own bitmap by more than 3 % in 8 cases, OLD's in 4
(the 4 are the same in both).
Reproduction for case 177 (pen, no dashes, points as x, y, z):
(23.331156, 32.728621, 1.537094), (23.108101, 32.551285, 1.641155), (23.094318, 32.534893, 1.554598),
(23.083302, 32.466875, 1.44185).
**Spec supports OLD** (§3.1 independence from pixel dimensions, §3.2 union, §3.10 bounds). The size is under
0.1 pt, so it shows only at high zoom. PDFs from both are vector with no image objects. Shots 14–16.

### D2. Speed (NEW slower on long pressure strokes)
One paint of a 20 000-point stroke, seconds (two runs agree):

| Variant | OLD | NEW |
|---|---|---|
| pressure solid | 0.045 | **0.180** |
| pressure `[6,3]` | 0.058 | **0.143** |
| pen filled (pressure) | 0.052 | **0.189** |
| pressure `[0.5,3]` | 0.072 | 0.078 |
| constant solid / dashed, highlighter | 0.021 / 0.029 / 0.083 | 0.022 / 0.030 / 0.086 |
| 1000 × 10-point ranges (all variants) | 0.007 – 0.015 | 0.008 – 0.023 |

NEW passes the spec's < 0.2 s limit but with little margin. One fuzz case (520: 178 points, width 19.6, dashes
`[0, 7.07, 0]`) took 0.81 s on NEW and under 0.15 s on OLD.
Shared by both (not a difference): fuzz case 437 (highlighter, square cap, dashes `[1.33, 0]`, 69 points) takes
3.2 s, case 519 (dotted pressure, width 15) 2.7 s, and a 36 pt pressure line with `[0.01,0.01]` 1.5 s.

### E. Dashed "dots" and repeated points

| Input | OLD | NEW | Spec |
|---|---|---|---|
| 2 identical points, square cap, any valid dashes (constant or highlighter) | nothing | the 45° square, as when solid | §3.5 says "dashes ignored" only for round and pressure; reads closer to NEW. 16 fuzz cases |
| 3+ identical points, round or square cap, dashed (constant or highlighter) | nothing | disc / square | **Ambiguous.** "As native stroking does": platform stroking of this dashed path paints nothing (OLD). The parenthesis "round cap: a disc" reads as NEW. 5 fuzz cases |
| 3 identical points, pressure | half the disc's area (401.6) | full disc (803.2) | NEW (union of discs) |
| Coincident consecutive pressure points inside a stroke | can remove ink (fuzz 659: −35 % area; spec test 10) | full union | NEW |
| 2 identical points, round or butt, dashed; solid dots of any cap | same | same | |

Shots 06–08, 11, 12. A width-0.3 dot differs by 0.1 px of area (negligible).

### F. Anti-aliasing only
Pressure outlines differ at edges: max 13–18/255 for solid, dashed and filled strokes. With gaps, 14 of 60 cases
have a few pixels (1 to 75) between 33 and 58/255, mostly thin dashed strokes; both are within the reference
tolerance (OLD slightly outside in one, case 352). Shot 13.

### G. Invalid and extreme input

| Input | OLD | NEW | Spec supports |
|---|---|---|---|
| Negative constant width | paints a thin line | no outline (fill still painted) | NEW |
| ±∞ coordinate, dashed pressure stroke | **hangs** | returns | NEW |
| Pressure dashes `[2e-6]`, `[1e-5,1e-5]` | **> 4 s (treated as a hang)** | returns, looks solid | NEW |
| Pressure dashed, far point ≥ 1e9 | **> 4 s** | returns; paints nothing, including the near part | NEW (picture unspecified) |
| NaN/±∞ point, constant stroke | also paints across the bad point (area 1106) | only segments with two finite ends (676) | either (next to bad point unspecified) |
| NaN point, pressure stroke | stray ink far from the polyline | only the finite segments | NEW |
| Dashed stroke past a bad point | pattern position differs | | unspecified |
| Width 1e300 | blank | covers the bitmap | unspecified |
| `z` = +∞ | other segments drawn differently | | unspecified |

61 of 102 edge probes give identical output.

### Context state
Ambient line width, cap, join, dash, miter limit, colours, current path and anti-aliasing-off have no effect on
either. A caller-set shadow or a coarse flatness changes the output of both, about equally; the spec does not cover
them.

## Suggested follow-ups
1. D1: make PDF pressure outlines match the union as closely as bitmaps do.
2. D2: look at long solid, dashed and filled pressure strokes (3 to 4 times slower than OLD).
3. Spec: correct the test 22 number; state what happens for a dash starting at the end (C) and for dashed dots (E).
4. Decide whether B (larger radius for dots on points) is acceptable; the spec allows it.
