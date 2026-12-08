# Spec: solid paper backgrounds (unit `paper`)

Approved by the review gate (Lead E), 2026-12-08. 47 acceptance tests.

## 1. Purpose and scope

Paints the whole of a page whose background is "solid": first a flat paper colour, then the ruling that the page's
`.xopp` `style` and `config` attributes ask for. The same drawing is used for the on-screen canvas (rendered in tiles
through a clip and a transform), thumbnails and PDF export, so it must look the same at every scale and stay vector
(paths and fills, never a bitmap).

## 2. Data

Inputs: page width `W` and height `H` in page points; the paper colour (`Rgba`); the `style` string; the `config`
string; a `CGContext` whose user space is page points with the origin at the top left and y growing downwards.
Output: drawing into that context. The whole page is painted; any clipping to a visible region is done by the context.
The context's graphics state (colours, line width, caps, path) should be as it was afterwards.

## 3. Paper fill

The rectangle `(0, 0, W, H)` is filled with the paper colour at **full opacity**, whatever its alpha component says.
This happens for every style, and nothing else happens for `plain`.

`style` values, matched exactly (case-sensitive): `plain`, `ruled`, `lined`, `graph`, `dotted`, `staves`, `isograph`,
`isodotted`. Anything else (including the empty string) is plain paper.

## 4. The `config` attribute

A comma-separated list of `key=value` items, for example `r1=20,lw=1,f1=ff0000`.

- In an item, the **last** `=` separates key from value. An item with no `=`, or with nothing before it, is ignored.
- Keys are not trimmed (`" r1"` is not `r1`). Unknown keys are ignored. If a key repeats, the last one wins.

| Key | Meaning |
|---|---|
| `lw` | line width, or dot diameter |
| `r1` | spacing: line spacing, square side, dot pitch or triangle side |
| `m1` | margin (position of the margin line on `lined`; border width on `graph`) |
| `f1` / `af1` | ruling colour on light / dark paper |
| `f2` / `af2` | margin-line colour on light / dark paper (`lined` only) |
| `bli` | bold line interval (`graph` only) |
| `blw` | bold line width (`graph` only) |
| `rm` | round the margin up to whole squares (`graph` only) |

### 4.1 Numbers (`lw`, `r1`, `m1`, `bli`, `blw`, `rm`)

- Key absent → the default.
- Value empty or only white space → the number **0** (not the default).
- Otherwise surrounding white space and newlines are removed and the rest is read as Swift's `Double` reads a string
  (so `+5`, `.5`, `5.`, `1e3`, `0x28` are numbers; `1_000`, `1,5`, `12abc` are not).
- Not a number, NaN, or infinite (including overflow such as `1e999`) → the default.

### 4.2 Further rules for particular numbers

- `lw` and `blw`: the number is used only if `0 < n ≤ 256`; otherwise that width's default.
- `bli`: truncated toward zero. Negative, or too large for a Swift `Int` (e.g. `1e30`), means 0 = no bold lines.
- `rm`: any non-zero number turns rounding on. It has an effect only when the margin is positive.
- `r1`: a spacing below **0.25 pt** (including 0 and negatives) means **no ruling** of the kind that uses it (see each
  style); it does not fall back to the default.

### 4.3 Colours (`f1`, `af1`, `f2`, `af2`)

- A value is 6 or 8 hex digits, with or without a leading `#` (`ff0000`, `#ff0000`, `ff000080` = RRGGBBAA). The app's
  `parseColor` reads the `#` form.
- Absent, empty, or anything else (colour names such as `red`, 3-digit forms, a leading space) → the default colour.
- Which key is read depends on the paper colour: `isLight(paper)` is true when r + g + b > 384. Light paper reads
  `f1`/`f2`, dark paper reads `af1`/`af2`. The other pair is ignored.
- **Lines** are always drawn fully opaque; an 8-digit alpha is ignored.
- **Dots** (`dotted`, `isodotted`) do use the alpha. Where translucent dots overlap, the area is painted once.

## 5. Styles

Throughout, "a line at y = c from x = a to x = b" means a stroke of width `lw` (unless stated) centred on that
segment. All lines are solid (no dashes).

### 5.1 `ruled`

Defaults: `lw` 0.5, `r1` (spacing s) 24.
There is a header of 80 pt and a footer of 60 pt.

Horizontal lines at `y = 80 + k·s` for every integer `k ≥ 0` with `y ≤ H − 60` (both ends inclusive). Each runs
across the full width, x = 0 to W, with **butt** caps. If `H < 140` there are none. `m1` is not used.

### 5.2 `lined`

All of `ruled`, plus one vertical margin line:

- x position `m`: `m1`, default 72. If `m1 < 0`, `m = W + m1` (measured from the right edge). `m1` = 0, `-0` or empty
  gives x = 0. A position outside the page simply shows nothing.
- From y = 0 to y = H, width `lw` (the same as the ruling), **butt** caps.
- Colour from `f2`/`af2`. Drawn **on top of** the horizontal lines.
- It does not depend on `r1`: it is drawn even when the spacing allows no horizontal lines.

### 5.3 `graph`

Defaults: `lw` 0.5, `r1` (square side s) 14.17, `m1` 0, `bli` 0, `blw` 1.5, `rm` 0.

Let the **margin** `g = max(m1, 0)` (a negative margin is the same as none).
Let the **widest width** `t` be `blw` if bold lines are on (`bli ≥ 1`), otherwise `lw` (this holds even if
`blw < lw`). Let the **clearance** `c = max(g, t/2)`.

- Vertical lines at `x = i·s` for every integer `i` with `c ≤ x ≤ W − c`.
- Horizontal lines at `y = j·s` for every integer `j` with `c ≤ y ≤ H − c`.
- So the grid is anchored at the page's top-left corner (not at the margin, not centred), and there is never a line
  on the page edge itself.

Extent of each line, when rounding is off: verticals run from `y = g` to `y = H − g`; horizontals from `x = g` to
`x = W − g`. With no margin they therefore cross the whole page.

When rounding is on (`g > 0` and `rm ≠ 0`): verticals run from the **first** horizontal line's y to the **last**
horizontal line's y, and horizontals from the first vertical line's x to the last vertical line's x. The grid then
ends in whole squares. Which lines exist does not change.

A direction whose lines would have zero or negative length is not drawn. Caps are **square** (ink extends half the
width past each end).

Bold lines: when `bli = n ≥ 1`, the lines whose index `i` (or `j`) is a multiple of `n` have width `blw`; all others
have width `lw`. Same colour. Bold lines lie on top.

### 5.4 `dotted`

Defaults: `lw` 1.5, `r1` (pitch s) 14.17. `m1` is not used.

A filled circle of radius `lw/2` centred at every `(i·s, j·s)` (integers i, j) with
`lw/2 ≤ x ≤ W − lw/2` and `lw/2 ≤ y ≤ H − lw/2`. No dot is ever cut by the page edge, and there are none at x = 0 or
y = 0.

### 5.5 `staves` (music paper)

Defaults: `lw` 0.5. `r1` and `m1` are not used. Default colour black on light paper, white on dark.

| Quantity | Value |
|---|---|
| header (top line of first staff) | 80 pt |
| footer | 60 pt |
| side margin, each side | 50 pt |
| lines per staff | 5 |
| gap between the lines of a staff | 5 pt (so a staff is 20 pt tall, top line to bottom line) |
| vertical period from one staff's top line to the next | `60 + 5·lw` pt (62.5 at the default width) |

(The period is 40 pt of stave spacing + 20 pt of staff + 5 line widths. It grows with `lw`; keep this.)

Staff `k ≥ 0` has its top line at `T = 80 + k·period` and exists when `T ≤ H − 60` (only the **top** line is tested;
the rest of the staff may reach into the footer). Each staff consists of:

- five horizontal lines at `y = T, T+5, T+10, T+15, T+20`, from x = 50 to x = W − 50;
- a vertical bar at x = 50 and another at x = W − 50, each from y = T to y = T + 20.

All ends and corners are square: the horizontal lines cover x from `50 − lw/2` to `W − 50 + lw/2`, the bars cover y
from `T − lw/2` to `T + 20 + lw/2`, and all four corners of each staff are completely filled.

If `W < 100` the segments are drawn between those two x positions in whichever order they fall.

### 5.6 `isograph` and `isodotted` (isometric paper)

Defaults: `r1` (triangle side a) 14.17; `lw` 1.0 for `isograph`, 1.5 for `isodotted`. `m1` is not used.

**Lattice.** Column pitch `p = a·√3/2`, half-row pitch `q = a/2`. The lattice has a nominal size of
`N = ⌊(W − 2a)/p⌋` column pitches by `M = ⌊(H − 2a)/q⌋` half-rows (leaving at least `a` on every side). It is centred
on the page: lattice point `(i, j)` is at `x = (W − N·p)/2 + i·p`, `y = (H − M·q)/2 + j·q`.

**Drawn extent.** The whole lattice is drawn: indices `i = 0 … N` and `j = 0 … M`. (Below, `N′` = `N` and `M′` = `M`.)

The grid's vertices are the lattice points with **i + j odd**.

`isograph` draws, clipped to the lattice rectangle `0 ≤ i ≤ N′`, `0 ≤ j ≤ M′`:

- a vertical line at **every** column `i = 0 … N′`, over the full lattice height;
- a horizontal line along the top (`j = 0`) and the bottom (`j = M′`) only, over the full lattice width (no inner
  horizontals);
- both families of 30° diagonals through the vertices: every line `i + j = n` for odd `n`, and every line `i − j = m`
  for odd `m`, wherever it has a segment of non-zero length inside the rectangle.

Caps are **round**.

`isodotted` draws a filled circle of radius `lw/2` at every vertex (i + j odd) with `0 ≤ i ≤ N′` and
`0 ≤ j ≤ 2·⌊M′/2⌋`. (So when `M′` is odd, the last half-row has no dots, although `isograph` of the same size has its
bottom line there.)

Isometric paper needs `p ≥ 0.25` and `q ≥ 0.25`, so in practice `r1 ≥ 0.5`; below that it is plain paper.

## 6. Limits and edge cases

- **Plain paper is the fallback.** Whenever the ruling cannot be drawn, the page still has its paper fill.
- **Cap on the number of lines.** In any one direction, if the last index minus the first index of the positions that
  would be drawn exceeds **20 000** (more than 20 001 positions), that direction draws nothing.
  - `ruled`/`lined`: no horizontal lines (the margin line stays).
  - `graph`: each direction is judged separately.
  - `dotted`: either direction over the cap means no dots at all.
  - `staves`: no staves.
  - isometric: `N > 20 000` or `M > 20 000` means plain paper.
- Index values of a billion or more in magnitude are likewise treated as "nothing in this direction".
- `r1` huge (e.g. `1e30`): `ruled` has the single line at y = 80; `graph` and `dotted` draw nothing.
- `graph` margin so large that no position satisfies the clearance (e.g. margin ≥ half the page, or `1e300`): plain.
- Isometric page too small for the lattice (`N < 1` or `M < 1`): plain paper. (See open question O2.)
- No input (page size, colour, style, config) may crash or hang, including non-finite or negative page sizes.
- Performance: every style with each of `r1=0`, `r1=1e-320`, `r1=0.01`, `bli=1e30`, `lw=1e308`, `r1=`, `lw=nan` on a
  400 × 400 page renders in under 0.1 s. The paper is redrawn for every canvas tile, so default A4 paper must be
  cheap.

## 7. Compatibility numbers

| Item | Value |
|---|---|
| Header / footer (`ruled`, `lined`, `staves`) | 80 / 60 pt |
| `ruled`, `lined`: spacing / width | 24 / 0.5 |
| `lined`: margin x | 72 |
| `graph`: square / width / bold width / margin | 14.17 / 0.5 / 1.5 / 0 |
| `dotted`: pitch / dot diameter | 14.17 / 1.5 |
| `isograph`: side / width | 14.17 / 1.0 |
| `isodotted`: side / dot diameter | 14.17 / 1.5 |
| `staves`: width / side margin / line gap / period | 0.5 / 50 / 5 / 60 + 5·lw |
| Minimum spacing | 0.25 pt |
| Largest accepted `lw`, `blw` | 256 |
| Line cap | butt: `ruled`, `lined`; square: `graph`, `staves`; round: isometric |

Default colours (light paper / dark paper):

| Use | Light | Dark |
|---|---|---|
| `ruled`, `lined` horizontals (`f1`/`af1`) | `dodgerBlue` #40A0FF | `darkSlate` #434343 |
| `lined` margin (`f2`/`af2`) | `deepPink` #FF0080 | `midnightBlue` #220080 |
| `graph`, `dotted`, isometric | `silver` #BDBDBD | `darkSlate` #434343 |
| `staves` | `black` | `white` |

## 8. Acceptance tests

**Conventions.** Render a `W × H` page at `S` pixels per point (S = 4 unless stated) into a bitmap of
`⌈W·S⌉ × ⌈H·S⌉` pixels (`BitmapContext`, through the page renderer). Pixel `(X, Y)` covers `[X/S, (X+1)/S]`.
Paper is white unless stated. "Pixel is C" = each channel within ±3 of C, alpha 255. "Runs in column X" = the maximal
vertical stretches of pixels that differ from the paper colour by more than 2 in some channel; likewise rows. Run end
points have a tolerance of ±1 pixel; run counts are exact. "Dots" = number of 8-connected groups of non-paper pixels.
Ignore a last pixel row/column that the page covers only partly. Expected values were measured on the current app,
except those marked "new requirement" (tests 41, 45's last case and 47).

### Fill, style names, config syntax

1. 200×220, styles `plain`, `""`, `Ruled`, `foo`: every pixel is paper.
2. 20×20 `plain`, paper (255,255,128, alpha 0): pixel (40,40) is (255,255,128).
3. `ruled` 200×220, `r1=40,r1=60`: 2 runs in column 400, at rows 319–320 and 559–560. `r1= 40 ` and `r1=0x28`:
   3 runs (319–320, 479–480, 639–640). `lw=0.5, r1=40` (space before the key): the 4 default runs.

### Ruled and lined

4. `ruled` 200×220: column 400 has runs 319–320, 415–416, 511–512, 607–608. (400,319), (400,320), (0,320), (799,320)
   are #40A0FF; (400,318), (400,321), (288,40) are paper.
5. `ruled`, H = 212: 4 lines; H = 211: 3; H = 140: 1 (rows 319–320); H = 139: none.
6. `ruled` on A4 (595.275591 × 841.889764): 30 lines, the last at y = 776 (rows 3103–3104).
7. `ruled` 200×220: `r1=40` → 3 lines; `r1=1e30` → 1 line (rows 319–320).
8. `ruled`: `r1=0`, `r1=`, `r1=-5`, `r1=0.24`, `r1=0.01`, `r1=1e-320` → no non-paper pixel. `r1=abc`, `r1=nan`,
   `r1=1e999` → identical to the default.
9. `ruled` 200×220: `lw=4` → first run rows 312–327; `lw=256` → column 400 is one run covering rows 0–879; `lw=257`,
   `lw=0`, `lw=-1`, `lw=`, `lw=nan`, `lw=1e308` → identical to the default.
10. `ruled` `r1=0.25`, S = 1: on 10×5140 pixel (5,1000) is not paper; on 10×5141 it is paper.
11. `lined` 200×220: row 40 has one run, columns 287–288, #FF0080; (288,0), (288,879), (288,320) are #FF0080;
    (400,320) is #40A0FF; column 400 has 4 runs.
12. `lined`: `m1=-72` → (512,40) pink, (288,40) paper. `m1=` → row 40's only run is column 0. `m1=abc` → run at
    287–288. `m1=1000` and `m1=-1000` → no run in row 40.
13. `lined`: `r1=0` → row 40 still has the margin run, column 400 has none. `lw=4` → row 40 run 280–295.
14. `lined` on black paper: (400,320) #434343, (288,40) #220080, (100,40) black.
15. `ruled` on paper (128,128,128): line pixel (400,320) #434343. On (129,128,128): #40A0FF.
16. `lined` white, `f1=ff0000,f2=00ff00,af1=0000ff`: (400,320) red, (288,40) green, (288,320) green. `lined` black,
    `f1=ff0000,f2=ff0000,af1=00ff00,af2=0000ff`: (400,320) green, (288,40) blue.
17. `ruled` white: `f1=#ff0000`, `f1=ff000080`, `f1=#ff0000ff` → (400,320) opaque red. `f1=red`, `f1=f00`,
    `f1= ff0000`, `f1=zz`, `f1=` → #40A0FF. `lined` `f2=12345` → margin stays #FF0080.

### Graph

18. `graph` 80×80: column 100 and row 160 each have 5 runs at 55–57, 112–114, 169–171, 225–227, 282–284.
    (56,160), (56,0), (56,319) are #BDBDBD; (0,160) is paper.
19. `graph` `r1=20`: on 100×100 row 40 has 4 runs; on 101×101 it has 5.
20. `graph` 80×80 `bli=2,blw=2`: row 160 runs 55–57, 109–117, 169–171, 222–230, 282–284; (110,160) and (116,160)
    silver; (108,160) and (118,160) paper. `bli=2.9,blw=2` gives the same bitmap.
21. `graph` 80×80: `bli=-2`, `bli=1e30`, `bli=abc` → identical to the default. `bli=1,blw=2` → all 5 runs are
    9 pixels wide.
22. `graph` 200×200 `r1=20,m1=20`: column 120 and row 120 have 9 runs each. (160,40), (160,724), (40,160), (724,160)
    paper; (160,80), (160,720), (80,160) silver.
23. `graph` 200×200 `r1=20,m1=30`: column 200 and row 200 have 7 runs each. (240,140), (140,240), (240,660) silver;
    (240,116), (240,690) paper.
24. Same with `rm=1`: still 7 runs each; (240,140), (140,240), (240,644) paper; (240,160), (160,240), (240,640)
    silver. With `rm=0` or `rm=abc` the result is test 23's.
25. `graph` 200×200 `r1=20`: `rm=1` without margin, and `m1=-20`, are identical to no margin (9 runs per row).
    `m1=120` → no non-paper pixel.
26. `graph` on black paper: (56,160) is #434343.
27. `graph` `r1=1`, S = 8, rendering only the region (0,100,20,20): for a 100×21000 page, column 4 has no runs and
    row 4 has 20; for 100×20000, column 4 has 21 runs (the first and last are part lines at the region's edges)
    and row 4 has 20.

### Dotted

28. `dotted` 60×60: 16 dots. (56,56), (226,226) silver; (28,28), (0,0), (56,0), (0,56) paper.
29. `dotted` 60×60 `r1=20,lw=8`: 4 dots; (80,80), (95,80) silver; (97,80), (92,92) paper.
30. `dotted` `r1=20`: 60×60 → 4 dots; 61×61 → 9. Default `dotted` on 595×842 → 2419 dots. `m1=30` changes nothing.
31. `dotted` `r1=20,lw=8,f1=ff000080`: (80,80) is (255,127,127). On black paper with no `f1`: #434343.
32. `dotted` `r1=0.25,lw=0.1`, S = 40, region (0,100,2,2): on a 10×5000 page dots appear (at least 8 runs in
    column 10); on 10×5002 the region is blank.

### Staves

33. `staves` 200×220: column 400 has 10 runs: rows 319–320, 339–340, 359–360, 379–380, 399–400, 569–570, 589–590,
    609–610, 629–630, 649–650. (400,320) black, (400,410) paper.
34. Same page: (199,320), (600,320), (200,330), (600,330) black; (197,320), (602,320), (400,330), (200,480) paper;
    column 200 has exactly 2 runs, 319–400 and 569–650.
35. `staves` staff count (runs in column 400 ÷ 5): H = 202.5 → 2; H = 202 → 1; H = 140 → 1; H = 139 → 0; A4 → 12.
36. `staves` 200×220 `lw=2`: first run 316–323, sixth run (second staff's top line) 596–603.
37. `staves`: `r1=3,m1=10` is identical to the default; on black paper (400,320) is white.

### Isometric

38. `isodotted` 200×200 `r1=40` (N = 3, M = 6; points at x = 48.04, 82.68, 117.32, 151.96 and y = 40 + 20j): 14 dots.
    (192,240), (330,160), (469,240), (607,160) silver; (192,160), (330,240) paper.
39. `isograph` 200×200 `r1=40`: column 400 has 8 runs, centred at y = 40, 50, 70, 90, 110, 130, 150, 160.
    (192,400), (330,400), (469,400), (607,400), (400,160), (400,640), (400,200) silver; (284,240), (120,400),
    (400,100) paper.
40. 200×220 `r1=40` (M = 7): `isodotted` still has 14 dots and (192,720) is paper; `isograph` has (192,720) and
    (400,720) silver and 9 runs in column 400.
41. Isometric degenerate: `isograph` and `isodotted` on 20×20 (default side) and on 80×80 `r1=40` → no non-paper
    pixel. (New requirement; the current app leaves stray marks.)
42. `isodotted` 200×100 `r1=40` (N = 3, M = 1): exactly 2 dots.
43. Full lattice, rows: `isograph` default (side 14.17) on A4 (595.275591 × 841.889764): M = 114, and the bottom
    horizontal line is at y = (H − 114·7.085)/2 + 114·7.085 ≈ 824.79. Rendering the region (0,790,100,50): the lowest ink
    in column 100 belongs to that line (y ≈ 824.79 ± 0.5 pt plus half the line width); nothing below y = 826.
    `isodotted` default on 595×842: the number of dots equals the number of lattice vertices with i + j odd,
    0 ≤ i ≤ N, 0 ≤ j ≤ 2·⌊M/2⌋ (compute N and M in the test from §5.6).
44. Full lattice, columns: `isograph` 612×792 `r1=40` (N = 15, left column x ≈ 46.19): the right-most vertical line is at
    x ≈ 565.81. Rendering the region (520,380,92,20): ink at x ≈ 565.8 in region row 40; nothing right of x = 567.

45. `r1=0.4`: `isograph` and `isodotted` blank (while `graph` with `r1=0.4` is not). `r1=0.6` draws. `isograph`
    100×200000 `r1=0.6` → blank (that last case is a new requirement).

### Robustness

46. Every style × the seven configs in section 6 on 400×400 (S = 1): under 0.1 s each, every pixel opaque. For these:
    `lw=1e308`, `lw=nan`, `bli=1e30` equal that style's default render; `r1=0`, `r1=`, `r1=0.01`, `r1=1e-320` give
    plain paper for `ruled`, `graph`, `dotted`, `isograph`, `isodotted`, only the margin line for `lined`, and the
    default render for `plain` and `staves`.
47. After painting any style into a context, a following shape drawn without setting colour, width or cap is drawn
    with the same colour, width and cap as before the paint. (New requirement; the current app leaks some of these.)

Run the existing `FixtureRenderTests` once and report the result (do not edit them; they are being replaced).

48. **Dense dots do not hang** (added at the gate, 2026-12-08). `dotted` and `isodotted` with any legal pitch on a page
    up to A4 paint in under 2 s (debug build), opaque or translucent colour, bitmap or PDF; A4 `dotted` `r1=1` in under
    1 s. A translucent-dot page exported to PDF and rasterised with Core Graphics' PDF renderer at 2 px/pt matches the
    bitmap paint within 3 per channel, for any number of dots.

## 9. Out of scope

PDF and image page backgrounds; page strokes, text and images; choosing templates; snapping to the grid; writing
`style`/`config` back to the file; thicker preview lines in template pickers.

## 10. Open questions for the owner

- **O1 (8-digit config colours).** This app reads them as RRGGBBAA. Desktop Xournal++ reads the config value as a
  hex integer with the colour in the low 24 bits (so 8 digits mean AARRGGBB there). The spec keeps the app's current
  behaviour.
- **O2 (tiny or over-cap isometric pages).** The spec asks for plain paper; the current app draws a few stray segments.
- **O3 (dense but legal patterns).** The cap is per direction, so e.g. `dotted` `r1=0.25` on A4 is about 8 million
  dots. The current app draws them; no total cap is specified.
