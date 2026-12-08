# Black-box verification, round 2: unit `paper`

2026-12-08. OLD = `73091e7`. NEW = `origin/master` (`c0df890`) with `Background/Paper*.swift` and
`PaperSpecTests.swift` from `wt/cleanroom-paper` (`4ea5744`). Spec: `cleanroom/specs/paper.md` (tests 1–48).
Debug builds, macOS Core Graphics, no simulator.

## Verdict: DIFFERS

Round 1's defect (D1, translucent dot colour in PDF) is fixed, and dense dots no longer hang. The new dot drawing
brings three differences in NEW's output that round 1 did not have:

| | What you see | Where | Severity |
|---|---|---|---|
| **N1** | A whole column of dots (the right-most) is missing | pages with very many dots (seen from about 200,000), some pitches; seen from pitch 1.33 up to 4 | defect, fix before merge |
| **N2** | One column near the left edge is drawn with pieces missing | large dot counts, pitch 1.2 to 4 | defect, small |
| **N3** | Pale horizontal hairlines inside areas that dots should cover completely | `lw` ≥ about 1.42 × `r1` (`dotted`), ≥ 1.16 × `r1` (`isodotted`) | defect, cosmetic |

Normal paper (default pitch, A4 / Letter and the whole round-1 grid) shows none of them.

## 1. Tests on NEW

92 run, 89 pass, 3 skipped, 0 failures: `PaperSpecTests` 55, old `PaperStyleTests` 8, `PageRendererTests` 3,
`PdfExportTests` 6, `ThumbnailerPdfTests` 3, `XournalExportTests` 9, `FixtureRenderTests` 8 (3 skipped: no reference
renders). The tests do not catch N1–N3.

## 2. New differences

"Spec" below means dots I drew one by one at the positions in spec §5.4 / §5.6.

### N1. Right-most column of dots missing

Default `lw`, bitmap and PDF alike, opaque and translucent.

| Input | Result |
|---|---|
| 2400×1800, `isodotted`, `r1=4`, 1 px/pt | last column (x = 2395.1) has about 15 % of its ink. **OLD draws it in full**, equal to spec |
| 3000×2000 and 1200×1700, `isodotted`, `r1=2` | last column missing |
| A4, `isodotted`, `r1=1.5` | column x = 593.2 missing over the whole height except the two end dots (1, 2 and 4 px/pt, and PDF) |
| A4, `dotted`, `r1=1.51` or `r1=1.4` | right-most column missing |

- A4, 196 pitches from 0.55 to 3.0, 2 px/pt: right-most column missing at `dotted` r1 = 1.33, 1.35, 1.4, 1.43, 1.51 and
  `isodotted` r1 = 1.35, 1.43, 1.46, 1.49, 1.5, 1.64, 1.66.
- It needs many dots: 30 pt high strips with the same column counts, pitches 1.4 / 3 / 5 / 14.17, show nothing.
- Pitch ≥ 3 on large (whiteboard-sized) pages is affected, so this is not only a dense-paper problem.
- OLD cannot be run below pitch 3 (too slow), so those rows are compared with spec.

Shots: `r2-last-column-board.{old,new}.png`, `r2-last-column-a4.{spec,new}.png`.

### N2. One column near the left edge partly lost

The column at roughly x = 25–31 pt loses some of its pixels; its neighbours are exact.

| Input | Result |
|---|---|
| A4, `dotted`, `r1=1.3`, 4 px/pt | 32 pure white pixels inside solid ink, all at pixel column 108, one every 104 rows |
| A4, `dotted`, `r1=1.2,lw=0.5`, 2 px/pt | 279 pixels ≥ 100 levels too light, one column |
| 1200×1700, `dotted`, `r1=3`, 1 px/pt | column x = 27 has 3 % less ink than its neighbours |
| 1684×2384, `dotted`, `r1=4`, 1 px/pt | column x = 28 has 4 % less ink |

- Also at `dotted` r1 = 1.32, 1.45, 1.48, 1.55, 1.56, 1.58 on A4, and `r1=2` on pages from 1200×1700 up.
- Seen only for `dotted`.

Shot: `r2-pinhole-column.{spec,new}.png`.

### N3. Hairlines inside fully covered areas

Where dots overlap so much that they cover the plane between them, NEW leaves 1 px pale horizontal lines inside the
solid area. OLD does not. Positions and outer edges are right.

| Colour | Should be | NEW along the lines |
|---|---|---|
| `4040ff` | (64,64,255) | up to (107,107,255) |
| `4040ff80` | (159,159,255) | up to (180,180,255) |

- Starts at `lw`/`r1` between 1.40 and 1.42 (`dotted`) and between 1.10 and 1.16 (`isodotted`); every ratio above, up
  to 6, at pitches 3, 5 and 14.17, at 1, 2, 3 px/pt and in PDF (1 px/pt missed it in a few cases).
- Reproduced with large `lw`. With the default dot size, A4 at pitches 0.55–1.0 showed none, although the dots
  overlap by more than these ratios there.
- Differential set: 137 of 666 cases. Example: 200×220, `dotted`, `r1=14.17,lw=56.68,f1=4040ff`, 2 px/pt: 6,177
  interior pixels wrong, up to 38 levels; OLD matches spec.

Shot: `r2-hairlines-fused.{old,new}.png`.

## 3. Differential render against OLD (pitch ≥ 3 for dots)

| Set | Cases | Identical | Differ ≤ 3 | Differ > 3 | NEW breaks spec | OLD breaks spec |
|---|---|---|---|---|---|---|
| grid: 8 styles × 13 configs × 4 papers × 5 sizes, 2 px/pt | 2080 | 1703 | 87 | 290 | **0** | 40 |
| dots: overlap sizes, colours, scales 0.2–8, tiles | 666 | 178 | 250 | 238 | 138 | 10 |

The random configs are new ones, not round 1's. Dot pages in the grid were kept to at most about 30,000 dots (for
OLD's speed), which is why the grid does not show N1 / N2.

| Class | Grid | Dots set | Judgement |
|---|---|---|---|
| D2 isometric lattice extent (round 1) | 40 (`isodotted` 24, `isograph` 16) | 10 (one is also in the 0.2× row below) | NEW follows spec |
| D8 anti-aliasing only (round 1) | 250 (`isograph` 152, `graph` 42, `staves` 40, `dotted` 10, `lined` 4, `ruled` 2) | 91 (`dotted` 38, `isodotted` 53) | within tolerance |
| **N3** hairlines | 0 | 137 | NEW worse |
| 0.2× thumbnail, max 4 levels, both sides off | 0 | 1 | within tolerance |

(The dots set's 238 = 9 pure D2 + 91 + 137 + 1.)

Anti-aliasing, largest values: `isograph` 174 levels on single edge pixels, up to 20 % of a dense page's pixels more
than 8 apart (NEW is the closer of the two to spec there); `dotted` / `isodotted` up to 50 levels on dot edges;
`staves` 64, `graph` 55.

Not re-run: round 1's boundary, syntax, extreme and PDF-path sets, so D3–D7 were not re-checked here.

## 4. PDF export (app exporter, rasterised with CGPDFDocument, 2 px/pt)

Largest channel difference, **NEW PDF vs NEW bitmap** (limit 3):

| Style | `f1` | A4 default / 5 / 10 | Letter default / 5 / 10 |
|---|---|---|---|
| `dotted` | `4040ff` | 1 / 0 / 0 | 1 / 0 / 0 |
| `dotted` | `4040ff80` | 1 / 0 / 0 | 1 / 0 / 0 |
| `dotted` | `ff000033` | 1 / 0 / 0 | 1 / 0 / 0 |
| `isodotted` | `4040ff` | 1 / 1 / 1 | 1 / 1 / 1 |
| `isodotted` | `4040ff80` | 1 / 1 / 1 | 1 / 1 / 1 |
| `isodotted` | `ff000033` | 1 / 1 / 0 | 1 / 1 / 1 |

**NEW PDF vs OLD bitmap**: at most 2 levels in 33 of the 36 cases. The other 3 are `isodotted` A4 default (all three
colours; up to 191 / 96 / 51 levels on 484–558 pixels): the extra lattice dots of D2.

Round 1's four D1 inputs:

| Input | NEW bitmap | NEW PDF | OLD PDF |
|---|---|---|---|
| A4 `dotted` `f1=0000ff60,lw=3` | (159,159,255) | (159,159,255) | (159,159,255) |
| A4 `dotted` `f1=ff000080,lw=3` | (255,127,127) | (255,127,127) | (255,127,127) |
| 300×300 `isodotted` `r1=4,lw=6,f1=0000ff60` | (159,159,255) | (159,159,255) | (159,159,255) |
| 600×600 black, `dotted` `r1=10,lw=2,af1=00ff0080` | (0,113,0) | (0,113,0) | (0,114,0) |

In the third, NEW differs from OLD by up to 26 levels on 1,548 pixels (N3); NEW PDF equals NEW bitmap within 1.
D1 is fixed.

## 5. Dense dots on NEW

A4, seconds, worst of two runs, opaque and translucent (the two agree within 0.006 s). All under 2 s;
`dotted r1=1` takes at most 0.039 s (limit 1 s).

| Style | r1 | `lw` | bitmap 2× | bitmap 4× | PDF export | CG raster of that PDF |
|---|---|---|---|---|---|---|
| `dotted` | 0.25 | 1.5 | 0.034 | 0.033 | 0.068 | 0.012 |
| `dotted` | 0.25 | 0.1 | 0.014 | 0.035 | 0.106 | 0.025 |
| `dotted` | 0.3 | 1.5 | 0.024 | 0.029 | 0.052 | 0.010 |
| `dotted` | 0.3 | 0.1 | 0.011 | 0.030 | 0.067 | 0.018 |
| `dotted` | 0.55 | 1.5 | 0.020 | 0.025 | 0.043 | 0.008 |
| `dotted` | 0.55 | 0.1 | 0.010 | 0.028 | 0.047 | 0.014 |
| `dotted` | 1 | 1.5 | 0.018 | 0.023 | 0.039 | 0.008 |
| `dotted` | 1 | 0.1 | 0.008 | 0.026 | 0.018 | 0.009 |
| `dotted` | 2 | 1.5 | 0.091 | 0.177 | 0.607 | 0.167 |
| `dotted` | 2 | 0.1 | 0.039 | 0.059 | 0.606 | 0.113 |
| `isodotted` | 0.25, 0.3 | both | 0.001 | 0.003 | 0.000 | 0.001 (plain paper, as spec) |
| `isodotted` | 0.55 | 1.5 | 0.025 | 0.029 | 0.050 | 0.008 |
| `isodotted` | 0.55 | 0.1 | 0.356 | 0.677 | 0.064 | 0.360 |
| `isodotted` | 1 | 1.5 | 0.024 | 0.028 | 0.047 | 0.009 |
| `isodotted` | 1 | 0.1 | 0.111 | 0.215 | 0.023 | 0.113 |
| `isodotted` | 2 | 1.5 | 0.110 | 0.214 | 0.744 | 0.217 |
| `isodotted` | 2 | 0.1 | 0.047 | 0.077 | 0.750 | 0.152 |

Larger than A4: worst seen 1.23 s (`isodotted r1=2`, 3000×2000, 1 px/pt). OLD takes 52.5 s for 2400×1800
`isodotted r1=4`; NEW 0.23 s.

### Positions, pitch ≥ 0.55 (4 px/pt, A4)

Pitches 0.55, 0.7, 1, 1.3, 2 × `lw` 1.5, 0.4·r1, 0.1 × opaque / translucent, bitmap and PDF: no dot lost or stray
beyond 1 px, ink bounding boxes identical to spec. Pixel values differ on edges (up to 94 levels for separate dots;
sub-pixel dots can be noticeably darker than spec at the same position).
`dotted r1=1.3,lw=1.5` also has the 32 white pixels of N2 (max 191). **Other pitches fail this check: see N1.**

### Tint below 0.55 pt

With dots that cover the page (`lw=1.5`), the colour is exact: (64,64,255) opaque, (159,159,255) translucent, bitmap
and PDF, `dotted` 0.25–0.549 and `isodotted` 0.5–0.54.

Thin dots, red channel (smaller = darker), opaque `4040ff`, 200×220, expected = area average:

| Style, r1, `lw` | expected | bitmap 1× | 2× | 4× | PDF 2× |
|---|---|---|---|---|---|
| `dotted` 0.25, 0.1 | 231 | 245 | 242 | 234 | 242 |
| `dotted` 0.25, 0.2 | 159 | 203 | 182 | 179 | 182 |
| `dotted` 0.25, 0.3 | 73 | 129 | 121 | 110 | 121 |
| `dotted` 0.3, 0.3 | 105 | 153 | 145 | 121 | 145 |
| `dotted` 0.5, 0.2 | 231 | 239 | 234 | 234 | 234 |
| `isodotted` 0.5, 0.3 | 193 | 205 | 203 | 194 | 203 |

NEW is lighter than the area average by up to 56 levels, mostly because Core Graphics anti-aliasing is: against
exact dots drawn one by one, NEW is within 12 (1×), 7 (2×) and 8 (4×) levels.

## 6. Not covered

No simulator or device. Debug timings. PDF checked with Core Graphics only this round. OLD not run below pitch 3.
