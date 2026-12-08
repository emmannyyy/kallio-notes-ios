# Black-box verification, round 3: unit `paper`

2026-12-08. OLD = `73091e7`. NEW = `origin/master` (`c0df890`) with `Background/Paper*.swift` and
`PaperSpecTests.swift` from `wt/cleanroom-paper` (`14b61f5`). Spec: `cleanroom/specs/paper.md`.
Debug builds, macOS Core Graphics, no simulator. "Ref" = spec dots drawn one by one (my own code).
"Exact" = true area coverage by supersampling.

## Verdict: MATCH WITHIN TOLERANCE

All three round-2 defects (N1 missing column, N2 partly lost column, N3 pale hairlines) are gone. What is left is
anti-aliasing on dot edges and in thumbnails. A few of these numbers exceed ±3 (section 5); none loses, adds or moves
a dot.

## 1. Tests on NEW

99 run, 96 pass, 3 skipped (`FixtureRenderTests`: no reference renders), 0 failures. `PaperSpecTests` 62,
old `PaperStyleTests` 8, `PageRendererTests` 3, `PdfExportTests` 6, `ThumbnailerPdfTests` 3, `XournalExportTests` 9,
`FixtureRenderTests` 8.

`PaperSpecTests` alone took 386 s in debug (one test 198 s).

## 2. The three round-2 defects

Columns: missing dots / pure-paper pixels inside reference ink / pixels lighter than ref by over half the dot
contrast. Bitmap and PDF → CGPDFDocument, opaque `4040ff` and translucent `4040ff80`.

| Defect, input | px/pt | bitmap | PDF |
|---|---|---|---|
| N1 2400×1800 `isodotted r1=4` | 1, 4 | 0 / 0 / 0 | 0 / 0 / 0 |
| N1 3000×2000 and 1200×1700 `isodotted r1=2` | 1 | 0 / 0 / 0 | 0 / 0 / 0 |
| N1 A4 `isodotted r1=1.5` | 1, 2, 4 | 0 / 0 / 0 | 0 / 0 / 0 |
| N1 A4 `dotted r1=1.4`, `r1=1.51` | 2, 4 | 0 / 0 / 0 | 0 / 0 / 0 |
| N2 A4 `dotted r1=1.3` | 2, 4 | 0 / 0 / 0 | 0 / 0 / 0 |
| N2 A4 `dotted r1=1.2,lw=0.5` | 2 | 0 / 0 / 0 | 0 / 0 / 0 |
| N2 1200×1700 `dotted r1=3`, 1684×2384 `dotted r1=4` | 1 | 0 / 0 / 0 | 0 / 0 / 0 |
| N3 200×220 `dotted r1=14.17,lw=56.68` | 2, 4 | 0 / 0 / 0, max error 0 well inside covered area | same |

Round-2 wider sets, re-run on NEW (bitmap against ref): nothing flagged in any of them.

| Set | Cases | Lost / stray / white / light pixels | Max error in solid interior |
|---|---|---|---|
| A4, 196 pitches 0.55–3.0, both styles (right-most column) | 392 | none; no column missing | – |
| column and row count scan | 2,490 | 0 | 0 |
| pitches × page sizes and thin dots | 348 | 0 | – |
| whiteboard-size pages | 104 | 0 | 0 |
| overlap ratios 1.1–6 (seams), incl. PDF | 408 | 0 | 0 |

## 3. Sweep: A4, 4 px/pt, 144 cases, bitmap and PDF

Pitches 0.55–4 × `lw` default / 1.2× / 2× pitch × both styles × opaque / translucent.

Summary over all 288 NEW outputs:

- **Missing dots: 0. Pure-paper pixels inside reference ink: 0.** Also 0 lost, 0 stray, 0 pixels lighter than ref by
  over half the contrast.
- **Max level error well inside covered areas** (every sample of the pixel at least 0.35 px inside a dot):
  bitmap 0, PDF 2.
- Max level error over **every geometrically fully covered pixel** (includes pixels that touch a curve edge):
  bitmap 55, PDF 56 at default `lw`; 2 / 3 at 1.2×; 0 / 0 at 2×. Ref itself: 56, 27, 3. The large values are curve-edge
  anti-aliasing that the ref has too.
- Ink per dot column, NEW / ref: never below 0.997 (bitmap) or 0.988 (PDF). Up to 1.14 above, where NEW is as close
  to exact coverage as the ref or closer (checked on 7 cases; e.g. `dotted r1=0.55,lw=0.66`: exact 0.952, NEW 0.978, ref 0.902).

Per case. Each NEW cell: **missing dots / white pixels in ref ink / max error, all fully covered pixels / max error,
well inside**. Ref cells: the two max errors. "–" = no such pixel (dots do not cover any whole pixel region).

| style | pitch | `lw` | opaque bitmap | opaque PDF | opaque ref | translucent bitmap | translucent PDF | translucent ref |
|---|---|---|---|---|---|---|---|---|
| dotted | 0.55 | 1.5 (default) | 0 / 0 / 0 / 0 | 0 / 0 / 0 / 0 | 0 / 0 | 0 / 0 / 0 / 0 | 0 / 0 / 0 / 0 | 0 / 0 |
| dotted | 0.55 | 0.66 (1.2×) | 0 / 0 / 0 / 0 | 0 / 0 / 1 / 0 | 21 / 0 | 0 / 0 / 0 / 0 | 0 / 0 / 1 / 0 | 11 / 0 |
| dotted | 0.55 | 1.1 (2×) | 0 / 0 / 0 / 0 | 0 / 0 / 0 / 0 | 1 / 1 | 0 / 0 / 0 / 0 | 0 / 0 / 0 / 0 | 1 / 1 |
| dotted | 0.7 | 1.5 (default) | 0 / 0 / 0 / 0 | 0 / 0 / 0 / 0 | 0 / 0 | 0 / 0 / 0 / 0 | 0 / 0 / 0 / 0 | 1 / 0 |
| dotted | 0.7 | 0.84 (1.2×) | 0 / 0 / 0 / 0 | 0 / 0 / 2 / 0 | 21 / 0 | 0 / 0 / 0 / 0 | 0 / 0 / 1 / 0 | 11 / 0 |
| dotted | 0.7 | 1.4 (2×) | 0 / 0 / 0 / 0 | 0 / 0 / 0 / 0 | 0 / 0 | 0 / 0 / 0 / 0 | 0 / 0 / 0 / 0 | 1 / 0 |
| dotted | 1 | 1.5 (default) | 0 / 0 / 0 / 0 | 0 / 0 / 0 / 0 | 0 / 0 | 0 / 0 / 0 / 0 | 0 / 0 / 0 / 0 | 0 / 0 |
| dotted | 1 | 1.2 (1.2×) | 0 / 0 / 0 / 0 | 0 / 0 / 1 / 0 | 0 / 0 | 0 / 0 / 0 / 0 | 0 / 0 / 1 / 0 | 0 / 0 |
| dotted | 1 | 2 (2×) | 0 / 0 / 0 / 0 | 0 / 0 / 0 / 0 | 0 / 0 | 0 / 0 / 0 / 0 | 0 / 0 / 0 / 0 | 0 / 0 |
| dotted | 1.2 | 1.5 (default) | 0 / 0 / 0 / 0 | 0 / 0 / 2 / 1 | 9 / 0 | 0 / 0 / 0 / 0 | 0 / 0 / 2 / 1 | 5 / 0 |
| dotted | 1.2 | 1.44 (1.2×) | 0 / 0 / 0 / 0 | 0 / 0 / 1 / 1 | 13 / 0 | 0 / 0 / 0 / 0 | 0 / 0 / 1 / 1 | 7 / 1 |
| dotted | 1.2 | 2.4 (2×) | 0 / 0 / 0 / 0 | 0 / 0 / 0 / 0 | 0 / 0 | 0 / 0 / 0 / 0 | 0 / 0 / 0 / 0 | 1 / 0 |
| dotted | 1.3 | 1.5 (default) | 0 / 0 / 1 / 0 | 0 / 0 / 2 / 1 | 20 / 2 | 0 / 0 / 0 / 0 | 0 / 0 / 1 / 1 | 11 / 2 |
| dotted | 1.3 | 1.56 (1.2×) | 0 / 0 / 0 / 0 | 0 / 0 / 1 / 1 | 15 / 0 | 0 / 0 / 0 / 0 | 0 / 0 / 1 / 1 | 8 / 1 |
| dotted | 1.3 | 2.6 (2×) | 0 / 0 / 0 / 0 | 0 / 0 / 0 / 0 | 0 / 0 | 0 / 0 / 0 / 0 | 0 / 0 / 0 / 0 | 0 / 0 |
| dotted | 1.33 | 1.5 (default) | 0 / 0 / 4 / 0 | 0 / 0 / 4 / 1 | 25 / 6 | 0 / 0 / 2 / 0 | 0 / 0 / 2 / 1 | 13 / 3 |
| dotted | 1.33 | 1.596 (1.2×) | 0 / 0 / 2 / 0 | 0 / 0 / 3 / 1 | 17 / 1 | 0 / 0 / 1 / 0 | 0 / 0 / 1 / 1 | 9 / 1 |
| dotted | 1.33 | 2.66 (2×) | 0 / 0 / 0 / 0 | 0 / 0 / 0 / 0 | 0 / 0 | 0 / 0 / 0 / 0 | 0 / 0 / 0 / 0 | 0 / 0 |
| dotted | 1.4 | 1.5 (default) | 0 / 0 / 3 / 0 | 0 / 0 / 3 / 0 | 29 / 0 | 0 / 0 / 1 / 0 | 0 / 0 / 2 / 0 | 15 / 0 |
| dotted | 1.4 | 1.68 (1.2×) | 0 / 0 / 0 / 0 | 0 / 0 / 2 / 2 | 9 / 0 | 0 / 0 / 0 / 0 | 0 / 0 / 1 / 1 | 5 / 1 |
| dotted | 1.4 | 2.8 (2×) | 0 / 0 / 0 / 0 | 0 / 0 / 0 / 0 | 0 / 0 | 0 / 0 / 0 / 0 | 0 / 0 / 0 / 0 | 0 / 0 |
| dotted | 1.5 | 1.5 (default) | 0 / 0 / 0 / 0 | 0 / 0 / 0 / 0 | 0 / 0 | 0 / 0 / 0 / 0 | 0 / 0 / 0 / 0 | 0 / 0 |
| dotted | 1.5 | 1.8 (1.2×) | 0 / 0 / 0 / 0 | 0 / 0 / 1 / 1 | 0 / 0 | 0 / 0 / 0 / 0 | 0 / 0 / 0 / 0 | 0 / 0 |
| dotted | 1.5 | 3 (2×) | 0 / 0 / 0 / 0 | 0 / 0 / 0 / 0 | 0 / 0 | 0 / 0 / 0 / 0 | 0 / 0 / 0 / 0 | 0 / 0 |
| dotted | 1.51 | 1.5 (default) | 0 / 0 / 55 / 0 | 0 / 0 / 56 / 0 | 56 / 0 | 0 / 0 / 28 / 0 | 0 / 0 / 28 / 0 | 29 / 0 |
| dotted | 1.51 | 1.812 (1.2×) | 0 / 0 / 2 / 0 | 0 / 0 / 3 / 2 | 18 / 1 | 0 / 0 / 1 / 0 | 0 / 0 / 2 / 1 | 9 / 1 |
| dotted | 1.51 | 3.02 (2×) | 0 / 0 / 0 / 0 | 0 / 0 / 0 / 0 | 3 / 0 | 0 / 0 / 0 / 0 | 0 / 0 / 0 / 0 | 2 / 0 |
| dotted | 2 | 1.5 (default) | 0 / 0 / 0 / 0 | 0 / 0 / 0 / 0 | 0 / 0 | 0 / 0 / 0 / 0 | 0 / 0 / 0 / 0 | 0 / 0 |
| dotted | 2 | 2.4 (1.2×) | 0 / 0 / 0 / 0 | 0 / 0 / 1 / 1 | 0 / 0 | 0 / 0 / 0 / 0 | 0 / 0 / 1 / 1 | 0 / 0 |
| dotted | 2 | 4 (2×) | 0 / 0 / 0 / 0 | 0 / 0 / 0 / 0 | 0 / 0 | 0 / 0 / 0 / 0 | 0 / 0 / 0 / 0 | 0 / 0 |
| dotted | 3 | 1.5 (default) | 0 / 0 / 0 / 0 | 0 / 0 / 0 / 0 | 0 / 0 | 0 / 0 / 0 / 0 | 0 / 0 / 0 / 0 | 0 / 0 |
| dotted | 3 | 3.6 (1.2×) | 0 / 0 / 0 / 0 | 0 / 0 / 2 / 2 | 0 / 0 | 0 / 0 / 0 / 0 | 0 / 0 / 1 / 1 | 0 / 0 |
| dotted | 3 | 6 (2×) | 0 / 0 / 0 / 0 | 0 / 0 / 0 / 0 | 0 / 0 | 0 / 0 / 0 / 0 | 0 / 0 / 0 / 0 | 0 / 0 |
| dotted | 4 | 1.5 (default) | 0 / 0 / 0 / 0 | 0 / 0 / 0 / 0 | 0 / 0 | 0 / 0 / 0 / 0 | 0 / 0 / 0 / 0 | 0 / 0 |
| dotted | 4 | 4.8 (1.2×) | 0 / 0 / 0 / 0 | 0 / 0 / 2 / 2 | 0 / 0 | 0 / 0 / 0 / 0 | 0 / 0 / 1 / 1 | 0 / 0 |
| dotted | 4 | 8 (2×) | 0 / 0 / 0 / 0 | 0 / 0 / 0 / 0 | 0 / 0 | 0 / 0 / 0 / 0 | 0 / 0 / 0 / 0 | 0 / 0 |
| isodotted | 0.55 | 1.5 (default) | 0 / 0 / 0 / 0 | 0 / 0 / 0 / 0 | 1 / 0 | 0 / 0 / 0 / 0 | 0 / 0 / 0 / 0 | 1 / 0 |
| isodotted | 0.55 | 0.66 (1.2×) | 0 / 0 / 0 / 0 | 0 / 0 / 0 / 0 | 27 / 0 | 0 / 0 / 0 / 0 | 0 / 0 / 0 / 0 | 14 / 0 |
| isodotted | 0.55 | 1.1 (2×) | 0 / 0 / 0 / 0 | 0 / 0 / 0 / 0 | 1 / 0 | 0 / 0 / 0 / 0 | 0 / 0 / 0 / 0 | 1 / 0 |
| isodotted | 0.7 | 1.5 (default) | 0 / 0 / 0 / 0 | 0 / 0 / 0 / 0 | 5 / 0 | 0 / 0 / 0 / 0 | 0 / 0 / 0 / 0 | 3 / 0 |
| isodotted | 0.7 | 0.84 (1.2×) | 0 / 0 / 0 / 0 | 0 / 0 / 0 / 0 | 24 / 0 | 0 / 0 / 0 / 0 | 0 / 0 / 0 / 0 | 12 / 0 |
| isodotted | 0.7 | 1.4 (2×) | 0 / 0 / 0 / 0 | 0 / 0 / 0 / 0 | 2 / 0 | 0 / 0 / 0 / 0 | 0 / 0 / 0 / 0 | 2 / 0 |
| isodotted | 1 | 1.5 (default) | 0 / 0 / 0 / 0 | 0 / 0 / 0 / 0 | 0 / 0 | 0 / 0 / 0 / 0 | 0 / 0 / 0 / 0 | 1 / 0 |
| isodotted | 1 | 1.2 (1.2×) | 0 / 0 / 1 / 0 | 0 / 0 / 1 / 0 | 15 / 0 | 0 / 0 / 0 / 0 | 0 / 0 / 0 / 0 | 8 / 0 |
| isodotted | 1 | 2 (2×) | 0 / 0 / 0 / 0 | 0 / 0 / 0 / 0 | 0 / 0 | 0 / 0 / 0 / 0 | 0 / 0 / 0 / 0 | 0 / 0 |
| isodotted | 1.2 | 1.5 (default) | 0 / 0 / 0 / 0 | 0 / 0 / 0 / 0 | 10 / 4 | 0 / 0 / 0 / 0 | 0 / 0 / 0 / 0 | 5 / 3 |
| isodotted | 1.2 | 1.44 (1.2×) | 0 / 0 / 2 / 0 | 0 / 0 / 2 / 0 | 20 / 1 | 0 / 0 / 1 / 0 | 0 / 0 / 1 / 0 | 11 / 1 |
| isodotted | 1.2 | 2.4 (2×) | 0 / 0 / 0 / 0 | 0 / 0 / 0 / 0 | 0 / 0 | 0 / 0 / 0 / 0 | 0 / 0 / 0 / 0 | 0 / 0 |
| isodotted | 1.3 | 1.5 (default) | 0 / 0 / 7 / 0 | 0 / 0 / 7 / 2 | 30 / 2 | 0 / 0 / 3 / 0 | 0 / 0 / 4 / 2 | 15 / 2 |
| isodotted | 1.3 | 1.56 (1.2×) | 0 / 0 / 0 / 0 | 0 / 0 / 0 / 0 | 12 / 0 | 0 / 0 / 0 / 0 | 0 / 0 / 0 / 0 | 7 / 1 |
| isodotted | 1.3 | 2.6 (2×) | 0 / 0 / 0 / 0 | 0 / 0 / 0 / 0 | 0 / 0 | 0 / 0 / 0 / 0 | 0 / 0 / 0 / 0 | 0 / 0 |
| isodotted | 1.33 | 1.5 (default) | 0 / 0 / 21 / 0 | 0 / 0 / 22 / 2 | 45 / 6 | 0 / 0 / 10 / 0 | 0 / 0 / 11 / 1 | 23 / 3 |
| isodotted | 1.33 | 1.596 (1.2×) | 0 / 0 / 0 / 0 | 0 / 0 / 0 / 0 | 12 / 1 | 0 / 0 / 0 / 0 | 0 / 0 / 0 / 0 | 7 / 1 |
| isodotted | 1.33 | 2.66 (2×) | 0 / 0 / 0 / 0 | 0 / 0 / 0 / 0 | 3 / 0 | 0 / 0 / 0 / 0 | 0 / 0 / 0 / 0 | 2 / 0 |
| isodotted | 1.4 | 1.5 (default) | 0 / 0 / 9 / 0 | 0 / 0 / 9 / 0 | 35 / 0 | 0 / 0 / 4 / 0 | 0 / 0 / 5 / 0 | 18 / 0 |
| isodotted | 1.4 | 1.68 (1.2×) | 0 / 0 / 0 / 0 | 0 / 0 / 0 / 0 | 11 / 0 | 0 / 0 / 0 / 0 | 0 / 0 / 0 / 0 | 6 / 1 |
| isodotted | 1.4 | 2.8 (2×) | 0 / 0 / 0 / 0 | 0 / 0 / 0 / 0 | 0 / 0 | 0 / 0 / 0 / 0 | 0 / 0 / 0 / 0 | 0 / 0 |
| isodotted | 1.5 | 1.5 (default) | 0 / 0 / 23 / 0 | 0 / 0 / 23 / 0 | 24 / 0 | 0 / 0 / 11 / 0 | 0 / 0 / 12 / 0 | 12 / 0 |
| isodotted | 1.5 | 1.8 (1.2×) | 0 / 0 / 0 / 0 | 0 / 0 / 0 / 0 | 9 / 1 | 0 / 0 / 0 / 0 | 0 / 0 / 0 / 0 | 5 / 1 |
| isodotted | 1.5 | 3 (2×) | 0 / 0 / 0 / 0 | 0 / 0 / 0 / 0 | 0 / 0 | 0 / 0 / 0 / 0 | 0 / 0 / 0 / 0 | 0 / 0 |
| isodotted | 1.51 | 1.5 (default) | 0 / 0 / 55 / 0 | 0 / 0 / 56 / 0 | 56 / 0 | 0 / 0 / 27 / 0 | 0 / 0 / 28 / 0 | 29 / 0 |
| isodotted | 1.51 | 1.812 (1.2×) | 0 / 0 / 0 / 0 | 0 / 0 / 0 / 0 | 11 / 1 | 0 / 0 / 0 / 0 | 0 / 0 / 0 / 0 | 6 / 1 |
| isodotted | 1.51 | 3.02 (2×) | 0 / 0 / 0 / 0 | 0 / 0 / 0 / 0 | 3 / 0 | 0 / 0 / 0 / 0 | 0 / 0 / 0 / 0 | 2 / 0 |
| isodotted | 2 | 1.5 (default) | 0 / 0 / 0 / 0 | 0 / 0 / 0 / 0 | 0 / 0 | 0 / 0 / 0 / 0 | 0 / 0 / 0 / 0 | 0 / 0 |
| isodotted | 2 | 2.4 (1.2×) | 0 / 0 / 0 / 0 | 0 / 0 / 0 / 0 | 6 / 0 | 0 / 0 / 0 / 0 | 0 / 0 / 0 / 0 | 4 / 1 |
| isodotted | 2 | 4 (2×) | 0 / 0 / 0 / 0 | 0 / 0 / 0 / 0 | 0 / 0 | 0 / 0 / 0 / 0 | 0 / 0 / 0 / 0 | 0 / 0 |
| isodotted | 3 | 1.5 (default) | 0 / 0 / 0 / 0 | 0 / 0 / 0 / 0 | 0 / 0 | 0 / 0 / 0 / 0 | 0 / 0 / 0 / 0 | 0 / 0 |
| isodotted | 3 | 3.6 (1.2×) | 0 / 0 / 0 / 0 | 0 / 0 / 0 / 0 | 2 / 1 | 0 / 0 / 0 / 0 | 0 / 0 / 0 / 0 | 2 / 1 |
| isodotted | 3 | 6 (2×) | 0 / 0 / 0 / 0 | 0 / 0 / 0 / 0 | 0 / 0 | 0 / 0 / 0 / 0 | 0 / 0 / 0 / 0 | 0 / 0 |
| isodotted | 4 | 1.5 (default) | 0 / 0 / 0 / 0 | 0 / 0 / 0 / 0 | 0 / 0 | 0 / 0 / 0 / 0 | 0 / 0 / 0 / 0 | 0 / 0 |
| isodotted | 4 | 4.8 (1.2×) | 0 / 0 / 0 / 0 | 0 / 0 / 0 / 0 | 0 / 0 | 0 / 0 / 0 / 0 | 0 / 0 / 0 / 0 | 1 / 1 |
| isodotted | 4 | 8 (2×) | 0 / 0 / 0 / 0 | 0 / 0 / 0 / 0 | 0 / 0 | 0 / 0 / 0 / 0 | 0 / 0 / 0 / 0 | 0 / 0 |

## 4. Normal-density grid against OLD (same cases as round 2, pitch ≥ 3 for dots)

| Set | Round | Cases | Identical | Differ ≤ 3 | Differ > 3 | NEW breaks spec | OLD breaks spec |
|---|---|---|---|---|---|---|---|
| grid | 2 | 2080 | 1703 | 87 | 290 | 0 | 40 |
| grid | 3 | 2080 | 1695 | 89 | 296 | 0 | 40 |
| dots | 2 | 666 | 178 | 250 | 238 | 138 | 10 |
| dots | 3 | 666 | 190 | 244 | 232 | **1** (section 5, A) | 9 |

- Line styles (`plain`, `ruled`, `lined`, `graph`, `staves`, `isograph`): per-case numbers unchanged from round 2.
- Dot cases, total pixels differing from OLD:

| Set | > 3 levels r2 → r3 | > 8 levels r2 → r3 | > 32 levels r2 → r3 |
|---|---|---|---|
| grid | 634,740 → 879,593 | 396,218 → 304,965 | 25,416 → 7,214 |
| dots | 841,320 → 731,345 | 504,177 → 366,598 | 78,224 → 26,217 |

- The rise in grid "> 3" is mostly 4–5 level edge pixels at `r1=4,lw=4.5` (6 cases that were identical in round 2).
- Largest difference from OLD is unchanged (189 / 191, the round-1 D2 lattice extent, NEW follows spec).
- PDF set (36 cases, 2 px/pt): NEW PDF vs NEW bitmap at most 1. NEW PDF vs OLD bitmap at most 2 in 33 cases; the other
  3 are D2 as in round 2. Round 1's four D1 colours are still correct.

## 5. Remaining differences (all small)

**A. Thumbnail tint for overlapping dots.** A4 white, `dotted`, `f1=4040ff`, 0.2 px/pt. Red channel (lower = darker),
uniform over the page:

| Config | exact | OLD | ref | NEW |
|---|---|---|---|---|
| `r1=10,lw=11` | 85 | 87 | 87 | **69.5** |
| `r1=10,lw=12` | 73 | 74 | 72 | **64.5** |

Up to 16 levels too dark. Probe of 240 low-scale configs (0.2–1 px/pt, pitches 1.4–14.17, `lw`/pitch 0.5–1.3): these
two are the only ones where NEW is more than 3 further from exact than the ref is. Needs `lw` larger than the pitch.

**B. Edges of overlapping dots, `lw` about 1.1–1.2× pitch.** NEW was within 1–2 of OLD in round 2; now partly covered
pixels differ. Fully covered pixels are unaffected.

| Input (`f1=4040ff`) | pixels > 8 vs OLD | max vs OLD |
|---|---|---|
| A4 `dotted r1=10,lw=12`, 1 px/pt | 37,948 (was 0) | 12 |
| 200×220 `dotted r1=5,lw=6`, 2 px/pt | 13,088 (was 0) | 12 |

18 cases in the dots set (15 of this kind, 3 `isodotted` with `lw` = pitch) and 2 in the grid have more "> 8" pixels
than in round 2; 175 + 6 have fewer.

**C. Single outer-edge pixels, `lw` 4× pitch.** 200×220 `dotted r1=3.3,lw=13.2`, 2 px/pt: along the outer rim some pixels
are up to 55 levels from exact (ref 34, OLD 11); 207 pixels over 32. Fully covered pixels within 1. Counts of pixels
differing from OLD in cases of this kind are lower than in round 2.

**D. Spec test 48 (translucent PDF within 3 of the bitmap, 2 px/pt), missed by one level.** A4 `dotted r1=1.33,
f1=4040ff80`, default `lw` or `lw=1.596`: max 4 on 9 / 8 pixels. 76 of 78 dense cases are within 3. At 4 px/pt:
`isodotted r1=1.4` max 13 opaque (50 px), 7 translucent (20 px); `dotted r1=1.33,lw=1.596` 4.

## 6. Timings on NEW (debug)

A4, seconds, worst of two runs. PDF "export" is the app exporter; "raster" is CGPDFDocument drawing that file at
2 px/pt. `lw` default = 1.5, thin = 0.1.

| Style | r1 | `lw` | bitmap 4× op | tr | PDF export op | tr | raster op | tr | PDF bytes |
|---|---|---|---|---|---|---|---|---|---|
| dotted | 0.25 | def | 0.023 | 0.023 | 0.060 | 0.058 | 0.019 | 0.019 | 548,616 |
| dotted | 0.25 | thin | 0.036 | 0.035 | 0.106 | 0.106 | 0.025 | 0.025 | 969,060 |
| dotted | 0.55 | def | 0.013 | 0.012 | 0.028 | 0.028 | 0.009 | 0.009 | 287,854 |
| dotted | 0.55 | thin | 0.375 | 0.373 | 0.077 | 0.077 | 1.305 | 1.318 | 741,507 |
| dotted | 1 | def | 0.009 | 0.009 | 0.015 | 0.015 | 0.005 | 0.005 | 137,089 |
| dotted | 1 | thin | 0.126 | 0.121 | 0.029 | 0.029 | 0.364 | 0.362 | 273,089 |
| dotted | 2 | def | 0.112 | 0.113 | 0.057 | 0.049 | 0.142 | 0.135 | 459,733 |
| dotted | 2 | thin | 0.034 | 0.035 | 0.050 | 0.050 | 0.102 | 0.104 | 467,701 |
| isodotted | 0.25 | both | 0.003 | 0.003 | 0.000 | 0.000 | 0.001 | 0.001 | 3,728 (plain paper, as spec) |
| isodotted | 0.55 | def | 0.017 | 0.017 | 0.046 | 0.047 | 0.015 | 0.015 | 515,427 |
| isodotted | 0.55 | thin | 0.437 | 0.439 | 0.142 | 0.141 | 1.650 | 1.650 | 1,447,705 |
| isodotted | 1 | def | 0.011 | 0.011 | 0.025 | 0.025 | 0.008 | 0.008 | 256,667 |
| isodotted | 1 | thin | 0.139 | 0.140 | 0.063 | 0.061 | 0.482 | 0.483 | 618,125 |
| isodotted | 2 | def | 0.135 | 0.135 | 0.102 | 0.101 | 0.178 | 0.179 | 1,021,974 |
| isodotted | 2 | thin | 0.041 | 0.040 | 0.105 | 0.105 | 0.137 | 0.136 | 1,041,593 |

- All paints are under 2 s; `dotted r1=1` is under 1 s with room to spare.
- Worst paint seen elsewhere: 0.88 s (A4 `dotted r1=0.55,lw=0.66`, 4 px/pt); 0.92 s (2384×3370 `isodotted r1=2`,
  1 px/pt).
- Slower than round 2 for thin dense dots: viewing the exported PDF now takes up to 1.65 s at 2 px/pt (round 2:
  0.36 s `isodotted`, 0.014 s `dotted`), 2.0 s at 4 px/pt (A4 `dotted r1=0.55,lw=0.66`). That is rasterising, not
  painting, but a PDF viewer will feel it.

## 7. Not covered

No simulator or device, no release-build timings, PDF checked with Core Graphics only. OLD not run below pitch 3.
Round 1's boundary, syntax and extreme sets were not re-run.
