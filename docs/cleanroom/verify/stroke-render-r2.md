# Black-box verification, round 2: `stroke-render`

2026-12-08. OLD = 73091e7. NEW = the same tree with the clean-room unit at 1d64b3d swapped in.
Debug builds on macOS. Only inputs and outputs are described here.

## Verdict: MATCH WITHIN TOLERANCE

- **D1 (PDF outlines too large) is fixed.** NEW's PDF ink matches the exact union, including cases 177, 141, 87.
- **D2 (slow long pressure strokes) is fixed.** NEW is now faster than OLD on them and inside the 0.08 s limit.
- **No visual class where NEW is worse than OLD remains**, so no new shots were added. Shots 14–16 from round 1
  show the old D1 fault and no longer apply.
- "Match" does not mean identical: round-1 classes A, B, C, E and G are unchanged. All are allowed by the spec,
  unspecified, or cases where NEW is closer to the spec.
- Small residuals, listed at the end: a few anti-aliasing pixels, slower paint on some heavily overlapping
  strokes, and larger PDF files for dense pressure strokes.

## Existing and spec tests

| Run | OLD | NEW |
|---|---|---|
| `StrokePainterTests`, `PageRendererTests`, `AppendStrokeTests`, `WetInkPlannerTests`, `FixtureRenderTests`, `PdfExportTests`, `WhiteboardRenderTests` | 47/47 | 47/47 |
| `StrokeRenderSpecTests` | not re-run (see round 1) | **53/53** |

No test passes in OLD and fails in NEW. The only compile change was the private `dashesPaint` test helper.

### Closeness to desktop Xournal++ 1.2.7 (pixels > 8 / > 16, max difference)

| Reference | OLD | NEW |
|---|---|---|
| Plain page (18000 px) | 50 / 0, max 16 | 49 / 0, max 13 |
| Line styles: solid | 4 / 0, max 11 | same |
| dash, thick dot, thick dash-dot, dashed highlighter | 0 / 0, max ≤ 7 | same |
| 0.85 pt dot and dash-dot (pixels not asserted by the test) | 200 / 200 and 112 / 112, max 34 | same |
| dotted fountain (7000 px) | 5 / 4, max 46 | 5 / 4, max 47 |
| Fixture `strokes` | 1.0326 %, ink gap 0.0311 | 1.0326 %, ink gap 0.0311 |
| All other fixture pages | | same printed figures as OLD |

## Differential fuzz

The same 720 strokes and seed as round 1 (60 per class, 12 classes), plus 240 new "dense" strokes (segments of
0.001–1 pt, widths 0.4–20 pt: jitter, curves, back-and-forth, dashed). Bitmaps 256×256 at 4 px/pt. **All 960**
were also exported to PDF and rasterised at 32 px/pt.

### Bitmap, 4 px/pt, OLD vs NEW

| Class (60 each) | identical | within 8/255 | any pixel > 32/255 |
|---|---|---|---|
| constant solid / dashed, highlighter unfilled / filled | 60 each | 60 each | 0 |
| pressure solid | 6 | 47 | 1 |
| pressure dashed | 8 | 46 | 1 |
| pressure with gaps | 12 | 27 | 14 |
| pen filled | 33 | 53 | 0 |
| index range + phase | 42 | 57 | 0 |
| dots | 30 | 40 | 20 |
| dash boundaries on points | 27 | 40 | 20 |
| degenerate | 31 | 50 | 4 |
| dense jitter | 14 | 31 | 18 |
| dense curve | 16 | 27 | 10 |
| dense back-and-forth | 14 | 24 | 16 |
| dense dashed | 14 | 30 | 7 |
| **Total, first 720** | **429** | **600** | **60** (round 1: 431 / 611 / 58) |
| **Total, dense 240** | 58 | 112 | 51 |

Other views of the first 720 (a third each), identical / within 8 / any > 32: PDF at 4 px/pt 170/223/1, 32× zoom
156/208/9, rotated + scaled + clipped 126/190/27.

### Against the exact union (independent brute force)

Pixels more than 0.25 coverage from the shape:

| View | OLD | NEW |
|---|---|---|
| 4 px/pt, first 720 (395 modelled) | 162 px in 10 cases, 18 px of missing ink | 128 px in 8 cases, none missing |
| 4 px/pt, dense (240) | 2351 px in 76 cases, 42 missing | 1864 px in 59 cases, none missing |
| 32× zoom (200) | 7736 px in 11 cases, 5128 missing | 1979 px in 7 cases, none missing |
| rotated (236) | 687 px in 36 cases | 483 px in 27 cases |

Ink where the shape is empty is the same count on both sides (constant-width platform stroking).

## PDF

### 32 px/pt, OLD vs NEW

| Class | identical | within 8/255 | any pixel > 32/255 |
|---|---|---|---|
| constant solid / dashed, highlighter unfilled / filled | 60 each | 60 each | 0 |
| pressure solid / dashed / gaps | 6 / 8 / 12 | 6 / 8 / 12 | 48 / 49 / 48 |
| pen filled / range + phase | 33 / 41 | 33 / 41 | 27 / 17 |
| dots / on points / degenerate | 53 / 29 / 36 | 56 / 32 / 36 | 1 / 26 / 22 |
| dense jitter / curve / back-forth / dashed | 14 / 16 / 14 / 14 | 14 / 17 / 14 / 14 | 46 / 40 / 40 / 41 |

The high "> 32" counts in pressure classes are thin edge slivers between two vector outlines. Differences thicker
than 2 px (0.06 pt) occur only in:

- classes A, B, C, E (dash boundaries on points; case 176);
- cases 597, 659, 757, 820 and 371, 335, where **OLD's PDF has holes** (or, 597, extra ink) and NEW matches the union;
- case 226 (constant, square cap, dashes `[4,2,1]`, phase 10): in `pdftoppm`, OLD's dashes fall in different places
  from OLD's own bitmap; NEW agrees with its bitmap.

No case in the pen-filled or highlighter-filled classes has a thick difference.

### PDF area vs exact union (modelled cases)

| Class | cases | OLD area range % | NEW area range % | max ink outside, pt (OLD / NEW) | cases with holes (OLD / NEW) |
|---|---|---|---|---|---|
| constant solid | 18 | −0.79 … +0.77 | same | 0.030 / 0.030 | 0 / 0 |
| constant dashed | 17 | +0.06 … +0.57 | same | 0.015 / 0.015 | 0 / 0 |
| highlighter unfilled | 20 | −0.85 … +0.79 | same | 0.026 / 0.026 | 0 / 0 |
| pressure solid | 60 | −0.95 … +1.22 | −0.77 … +1.22 | 0.011 / 0.011 | 0 / 0 |
| pressure dashed | 60 | −1.96 … +0.77 | −1.96 … +0.89 | 0.010 / 0.010 | 0 / 0 |
| pressure gaps | 60 | −5.25 … +0.82 | −5.25 … +0.82 | 0.009 / 0.010 | 0 / 0 |
| dots | 26 | −8.00 … +0.42 | −8.00 … +0.41 | 0.003 / 0.003 | 0 / 0 |
| range + phase | 32 | −1.57 … +1.13 | −1.32 … +1.13 | **0.266** / 0.007 | 1 / 0 |
| on points | 43 | −0.11 … +0.08 | same | 0.006 / 0.006 | 0 / 0 |
| degenerate | 45 | **−34.5** … +0.65 | −2.09 … +0.86 | 0.010 / 0.010 | 4 / 0 |
| dense jitter | 60 | −1.66 … +0.71 | −0.45 … +0.71 | 0.035 / 0.035 | 2 (8.8 pt deep) / 0 |
| dense curve | 60 | −0.20 … +0.26 | +0.03 … +0.26 | 0.023 / 0.023 | 1 / 0 |
| dense back-forth | 60 | +0.05 … +1.07 | −0.14 … +0.73 | 0.038 / 0.038 | 0 / 0 |
| dense dashed | 60 | −0.18 … +0.27 | −0.31 … +0.27 | 0.021 / 0.021 | 0 / 0 |

The −5 % and −8 % extremes are very small strokes and are identical on both sides. **No NEW-worse PDF class**; the
only case scoring worse (335, a 0.31 pt line, +0.5 % area, nothing outside the shape) is one where OLD has a hole.
Neither side puts any image object in a PDF.

### Round-1 reproduction cases (areas in 4 px/pt pixel units)

| Case | true | OLD PDF | NEW PDF | NEW ink outside, pt (round 1 → now) |
|---|---|---|---|---|
| 177 | 40.1 | 40.0 | 40.1 | 0.051 → 0.000 |
| 141 | 23.8 | 23.8 | 23.8 | 0.085 → 0.000 |
| 87 | 286.4 | 286.7 | 286.7 | 0.092 → 0.007 (OLD 0.007) |
| 520 | 65038.5 | 65041.0 | 65040.5 | 0.004 (OLD 0.004) |

## Timing (seconds, one paint, same shapes as round 1, median of 3 runs)

| 20 000-point stroke | OLD | NEW | NEW round 1 | 1000 × 10-point ranges, OLD / NEW |
|---|---|---|---|---|
| pressure solid | 0.045 | **0.037** | 0.180 | 0.010 / 0.008 |
| pressure `[6,3]` | 0.059 | **0.055** | 0.143 | 0.012 / 0.011 |
| pressure `[0.5,3]` | 0.073 | 0.078 | 0.078 | 0.011 / 0.011 |
| pen filled (pressure) | 0.051 | **0.043** | 0.189 | 0.013 / 0.011 |
| constant solid | 0.021 | 0.022 | 0.022 | 0.007 / 0.008 |
| constant `[6,3]` | 0.029 | 0.030 | 0.030 | 0.009 / 0.010 |
| constant filled | 0.029 | 0.028 | | 0.010 / 0.010 |
| highlighter | 0.083 | 0.083 | 0.086 | 0.015 / 0.015 |
| **case 520** (178 points, width 19.6, `[0, 7.07, 0]`) | 0.011 | 0.029 | 0.81 | |

PDF export of the 20 000-point stroke, solid / `[6,3]` / filled: OLD 0.076 / 0.076 / 0.085 s and
1.25 / 1.23 / 1.36 MB; NEW 0.046 / 0.060 / 0.054 s and 0.75 / 0.94 / 0.86 MB.

Other slow inputs:

| Input | OLD | NEW |
|---|---|---|
| fuzz case 519 (dotted pressure, width 15) | 2.6 | **0.041** |
| fuzz case 437 (highlighter, square, `[1.33, 0]`) | 3.1 | 3.1 |
| fuzz case 946 (dense back-and-forth, width 18) | 0.10 | 0.16 |
| 36 pt pressure line `[0.01, 0.01]` | 0.57 | 0.001 |
| 36 pt pressure line `[0, 0.01]` | 2.6 | 2.6 |
| 36 pt pressure line `[0, 0.001]` | **> 25** | **> 25** |

### Heavily overlapping strokes (new stress shapes, bitmap)

| Shape | points | OLD | NEW |
|---|---|---|---|
| jitter within ±0.05 pt, width 8 ("pen held still") | 500 / 2000 | 0.30 / 5.8 | 0.37 / **9.2** |
| random scribble in 40×40 pt, widths 5–20 | 500 / 2000 | 0.31 / 15.5 | 0.29 / 17.2 |
| the same, `[6,3]` | 500 | 7.1 | 1.7 |
| all points identical, width 12 | 500 / 2000 | 0.10 / 1.9 | < 0.001 |
| spiral, width 4 | 20 000 | 0.16 | 0.11 |
| straight, 0.025 pt steps, width 6 | 20 000 | 0.009 | 0.004 |

At 20 000 points the jitter and both scribbles take over 45 s on **both** (`[6,3]` scribble already over 18 s at
2000). PDF export of all these shapes took ≤ 0.04 s where it completed.

## Behaviour classes carried over from round 1 (unchanged)

| Class | Example (area OLD → NEW) | Spec |
|---|---|---|
| A. dash starting on a narrowing/widening point | 1824 → 1173 | either allowed |
| B. zero-length dash on a point | 100 → 853 | either allowed |
| C. dash that would begin at the very end (pressure) | 1018 → 968 | unspecified |
| E. dashed square dot (2 identical points) | 0 → 1024 | reads as NEW |
| E. 3+ identical points, dashed, constant | 0 → 803 | ambiguous |
| E. 3 identical points, pressure | 402 → 803 | NEW |
| G. invalid and extreme input | 60 of 102 probes identical (round 1: 61) | NEW or unspecified |

Edge probes: OLD times out (> 4 s) on tiny pressure dashes (`[2e-6]`, `[1e-5,1e-5]`, `[0.001,0.001]`) and on far or
infinite points in dashed pressure strokes; NEW returns on all of them. NEW's only timeout is pressure
`[0, 0.001]`, which OLD also has. Context-state checks behave the same on both (only a caller-set shadow or coarse
flatness changes output, on both).

## Residuals (none needs a fix to match OLD)

1. **Anti-aliasing in very dense strokes.** In 17 of 635 modelled cases NEW is slightly further from the union than
   OLD at 4 px/pt (at most 7 pixels more in one case, worst pixel 0.50 coverage, area up to +2.5 %). In 69 cases OLD
   is the worse one, by much more (up to 105 pixels). Rotated view: cases 254, 506, 734, 746, 764, 791, 854, 938, 947,
   a few pixels each.
2. **Speed on some overlapping strokes:** jitter 1.2–1.6× slower, case 946 1.6×, case 520 2.7× (29 ms). Both builds are
   quadratic-looking on heaps; if a still pen can produce hundreds of near-identical points, that is slow in both.
3. **PDF size:** dense and pressure-solid strokes are larger (fuzz classes 1.3–1.6× in total, worst single stroke
   2.5×; all 960 files 8.4 → 10.1 MB). Long page-like strokes are 23–40 % smaller.
4. **Shared, worth a spec note:** the valid dash list `[0, 0.001]` on a short pressure line does not finish in 25 s on
   either build.
5. **Shared, worth a spec note:** `pdftoppm` draws nothing for square-cap dots, while Apple's rasteriser draws the
   45° square. Because of class E, NEW now has this for dashed square dots too (OLD painted them nowhere).
