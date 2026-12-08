# Black-box verification: unit `paper`

2026-12-08. OLD = commit `73091e7`. NEW = `73091e7` with the `Background/Paper*` files and `PaperSpecTests.swift`
copied from `wt/cleanroom-paper` (HEAD `4237e83`); `PixmapBackground.swift` unchanged.
Spec: `cleanroom/specs/paper.md`.

## Verdict: DIFFERS

- **One difference is a NEW defect (D1):** wrong colour in PDF export for translucent dots on pages with more than
  2,048 dots. Fix this before merging.
- One is a user-visible change that follows the spec but was in no spec test (D4, colours with trailing white space).
- All other differences are spec-required changes, floating-point ties, degenerate sizes or anti-aliasing.

## 1. Old tests

Filter `PaperStyleTests|FixtureRenderTests|PageRendererTests|ElementXmlTests|StrokeStyleTests|RoundTripTests|
DocumentEditTests|WhiteboardTests|M2aReviewTests|M2bReviewTests|XournalExportTests|PdfExportTests`:
**OLD 96 / 96 pass, NEW 96 / 96 pass.** No test passes in OLD and fails in NEW.

## 2. New spec tests on OLD

`PaperSpecTests` (51 test methods): NEW 51 pass. OLD 46 pass, 5 fail:

| Test | OLD observed | Expected |
|---|---|---|
| 41 degenerate isometric | `isograph` draws ink on 20×20 and on 80×80 `r1=40` (`isodotted` blank) | plain paper |
| 43 full lattice, rows | lowest ink edge y = 818.25; `isodotted` 2655 dots | 825.29 ± 0.5; 2702 dots |
| 44 full lattice, columns | right-most vertical at x = 531.1 | 565.81 |
| 47 graphics state | fails for all 8 styles and an unknown style | state unchanged |
| extra, section 6 limits | `isograph` 200×10100 and 17400×200 at `r1=1` draw ink | plain paper |

Test 47 detail, probed one attribute at a time: OLD changes the caller's **fill colour** and **current path** for
every style, and also **stroke colour, line width and cap** for `ruled` and `lined`. NEW keeps all five for every
style.

**Weak test:** the last case of test 45 (`isograph` 100×200000 `r1=0.6`, new requirement) **passes on OLD**,
although OLD does not meet it. OLD's stray ink is a line at y = 0…1, and the test only looks at y = 100…200.

## 3. Differential render (11,759 bitmaps per side)

| Set | Contents | Cases | Differ at all | max channel diff > 8 | > 32 |
|---|---|---|---|---|---|
| grid | 8 styles × (default + 12 random configs per style) × 4 papers × 5 sizes, 2 px/pt | 2080 | 224 | 188 | 110 |
| boundary | page sizes built to land lines exactly on, or ±1e-12 / 1e-9 / 0.01 from, the limits | 4900 | 481 | 445 | 339 |
| syntax | odd config strings, numbers and colours (200×220) | 2695 | 52 | 40 | 26 |
| extreme | tiny, huge and over-cap pages, tiles, thumbnails, alpha, style names, lightness limit | 2020 | 317 | 197 | 138 |
| PDF path | paper painted into a PDF context, then rastered | 64 | 12 | 11 | 9 |

Identical in the grid: all `plain`, `ruled`, `lined`, `dotted` cases.

To decide which side the spec supports, I wrote a separate pixel checker from the spec text only (no ink away from
a required shape, right colour well inside a shape, every shape leaves ink; it skips the outermost pixel of the
page). Cases that violate it:

| Set | OLD | NEW |
|---|---|---|
| grid | 48 | 0 |
| boundary | 289 | 0 |
| syntax | 23 | 1 (`isograph` `lw=1e-320`, same pixels in OLD: checker artefact) |
| extreme | 71 | 4 (3 low-scale checker artefacts also present in OLD; 1 is D7) |

## 4. Difference classes

### D1. PDF export: translucent dot colour is wrong above 2,048 dots. Spec supports OLD

`dotted` and `isodotted` with an 8-digit colour whose alpha is below `ff`, exported with the app's PDF exporter.
On screen (bitmap) NEW is correct. In the exported PDF, rendered by Core Graphics, NEW's colour shifts:

| Input | Screen (both) and OLD PDF | NEW PDF |
|---|---|---|
| A4, `dotted`, `f1=0000ff60,lw=3` (default pitch) | (159,159,255) | (161,178,255) |
| A4, `dotted`, `f1=ff000080,lw=3` | (255,127,127) | (255,146,128) |
| 300×300, `isodotted`, `r1=4,lw=6,f1=0000ff60` | (159,159,255) | (161,178,255) |
| 600×600, black paper, `dotted`, `r1=10,lw=2,af1=00ff0080` | (0,114,0) | (1,111,0) |

- Threshold: 2,040 dots are correct, 2,050 are wrong. Default-pitch A4 (2,419 dotted, 2,702 isodotted) is over it.
- Opaque dots and all line styles are unaffected.
- `pdftoppm` (poppler) renders NEW's PDF with the correct colour, so this shows in Apple viewers (Core Graphics),
  which is what users of this app have.
- PDF-path set: 4 of the 12 differing cases (about 98–99 % of the page's pixels differ by more than 8, max 38).
- Neither side puts bitmap images in the PDF; file sizes are within 6 %.

Shots: `a4-translucent-pdf.{old,new}.png`.

### D2. Isometric lattice extent. Spec supports NEW (required change)

OLD leaves out the last column and/or the last half-row (at most one of each) at some sizes; the centring is the
same. Every `isograph` / `isodotted` case with N ≥ 2 and M ≥ 2 in the grid and boundary sets is explained by this.

- Grid: 48 cases (`isograph` 12, `isodotted` 36). Boundary: 83 cases.
- A4 default: OLD's bottom is at y ≈ 818, NEW's at 824.8 (one half-row more).
- 612×792 `r1=40`: OLD's right-most vertical x ≈ 531, NEW's 565.8 (one column more).

Shots: `isograph-a4-bottom`, `isodotted-a4-bottom`, `isograph-letter-right`, `isodotted-a4-right-column`.

### D3. Isometric degenerate and over-cap pages. Spec supports NEW (required change)

N < 1, M < 1, N > 20,000 or M > 20,000: NEW is plain paper, OLD draws stray segments or dots, sometimes outside the
page rectangle.

- Boundary: 120 cases (`isograph` 66, `isodotted` 54). Syntax: 6. Extreme: 52 flagged by the checker, plus 5
  over-cap cases where OLD's stray line is in the outermost pixel column.
- Examples: 200×220 `r1=72`; 40×300 default `isodotted` (OLD: a column of dots); 6000×10 default `isograph`.

Shot: `isograph-degenerate`.

### D4. Colour value with trailing white space. Spec supports NEW; no spec test covers it

| `f1` value | OLD | NEW |
|---|---|---|
| `ff0000 `, `ff0000  `, `ff0000<tab>`, `ff0000<newline>`, `#ff0000 `, `ff000080 ` | the given colour | default colour |

Same for `f2`, `af1`, `af2`. Syntax set: 16 cases (all 7 ruled styles). Both sides give the default for a leading
space, `ff0000x`, 7 or 9 characters, and full-width letters. Spec §4.3 ("anything else → default") supports NEW,
but a file that has such a value changes colour. Owner may want to confirm.

Shot: `colour-trailing-space`.

### D5. Page side above 1e9 pt. Spec supports NEW

OLD draws nothing at all when a page side is above 1e9 pt (1e9 draws, 1.1e9 does not), including the direction with
only a few lines and the `lined` margin. NEW draws them. Extreme set: 85 cases (1e12 × 200 and 200 × 1e12). Not
reachable in practice.

### D6. Exact floating-point ties. No practical effect

90 boundary cases (`ruled` 47, `lined` 28, `graph` 10, `dotted` 5), all on page sizes built to put a line on its
inclusion limit. None occurred on the real sizes in the grid.

- `ruled` / `lined`: NEW draws one more line. Example: 120 × 225.01999999999998, `r1=14.17` (line at y = 165.02).
- `graph` / `dotted`: goes both ways. Example: 127 × 139.7, `r1=12.7,m1=12.7`: OLD draws y = 127, NEW does not
  (in double arithmetic 127.0 > 139.7 − 12.7; on paper it is on the limit, so the text favours OLD there).

NEW agrees with evaluating the spec's inequalities directly in `Double`. Shot: `ruled-exact-tie`.

### D7. `staves` on a page exactly 100 pt wide. Neither side fully follows the spec

The horizontal lines have zero length. Both sides draw pointed shapes outside x = 50 ± lw/2 (at `lw=20`: x 35.75 to
64.25, spec 40 to 60). NEW also adds a point below the staff (`lw=20`: ink to y = 114.25, OLD and spec 110;
`lw=0.5`: 163.0 against 162.75). 85 boundary cases and 1 extreme case differ. Widths 99.9 and 100.1 are not
affected. Shot: `staves-width100-lw20`.

### D8. Anti-aliasing only. Within tolerance

Both sides pass the checker.

| Grid style | Cases | max channel diff | most pixels > 8 | most pixels > 32 |
|---|---|---|---|---|
| `graph` | 44 | 55 | 0.009 % | 0.006 % |
| `staves` | 32 | 64 | 0.0003 % | 0.0002 % |
| `isograph` | 100 | 158 (single stair-step pixels on diagonal edges) | 2.0 % | 0.59 % |

The other sets show the same kind of seam and corner differences.

## 5. Speed (best times, 2 px/pt, debug build)

Default A4 pages and 128 pt tiles: NEW is equal or faster (dotted tile 0.45 → 0.10 ms, isograph page 13.8 → 8.6 ms).

| Input | OLD | NEW |
|---|---|---|
| A4 `dotted` `r1=3` | 4.3 s | 0.75 s |
| A4 `isodotted` `r1=3` | 2.0 s | 0.038 s |
| A4 `isograph` `r1=3` | 1.9 s | 0.015 s |
| 150×150 `dotted` `r1=1` | 1.35 s | 0.46 s |
| 200×220 `dotted` `r1=0.25` | more than 26 min (stopped) | **297 s** |
| A4 `dotted` `r1=1` | not run | **82 s** |
| 200×220 `isodotted` `r1=0.5` | not run | 0.4 s |

Across the grid the largest slow-down of any single case is 33 ms (`isodotted` 2000×1500, 15 → 48 ms).

**For the owner (spec O3):** dense but legal `dotted` paper still takes minutes in NEW. It is much better than OLD,
but spec §6 says no input may hang, and a file with a small `r1` would freeze the app.

## 6. Not covered

No simulator or device run. Core Graphics on macOS only. Debug build timings. PDF viewers checked: Core Graphics
and poppler.

Shots are in `cleanroom/verify/paper-shots/` (`<name>.old.png` / `<name>.new.png`).
