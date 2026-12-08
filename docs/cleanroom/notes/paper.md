# Clean-room record: unit `paper`

- Implementer: Claude Sonnet 5.5 (`claude-sonnet-5-5`)
- Date: 2026-12-08
- Spec: `CLEANROOM_SPEC.md` (solid paper backgrounds, approved 2026-12-08; tests 45 and 48 added later the same day)

## Design

`PaperPainter.draw` saves the graphics state and current path, fills the paper, parses `config` into `PaperConfig`
and hands a `PaperSheet` to one method per style (`PaperRulings.swift`, `PaperIsometric.swift`). `PaperSteps` turns
"every `origin + k·step` inside a span" into an index range with the cap rules. `PaperInk` emits lines, and dots
(`PaperDots.swift`), skipping what cannot touch the clip and keeping paths short; how dots are drawn is described
under "Verification round 2".

## Files

New or replaced, all in `Packages/XoppKit/`:
- `Sources/XoppRender/Background/`: `PaperPainter.swift`, `PaperConfig.swift`, `PaperSteps.swift`, `PaperInk.swift`,
  `PaperRulings.swift`, `PaperIsometric.swift`, `PaperDots.swift`
- `Tests/XoppRenderTests/PaperSpecTests.swift`

## Everything I read

All inside this working copy:
- `CLEANROOM_BRIEF.md`, `CLEANROOM_SPEC.md`, `AGENTS.md`; directory listings
- `Packages/XoppKit/Package.swift`
- `Sources/XoppRender/Background/PaperPainter.swift` (the stub), `Page/PageRenderer.swift`, `Page/BitmapContext.swift`,
  `Page/PageSnapshot.swift`, `Export/PdfExporter.swift` (lines 40-110)
- `Sources/XoppCore/Model/Rgba.swift`, `Sources/XoppCore/Format/Color.swift`
- `Tests/XoppRenderTests/PageRendererTests.swift`, `FixtureRenderTests.swift`, `PixelCompare.swift`
- Search hits only: the lines containing `CLEAN-ROOM STUB` (which names other units' stub files) and `PaperPainter`
- Fixtures: the `<page>`, `<background>` and `<stroke>` tags of `strokes`, `layers` and `pages`;
  `strokes/ref/p.png`; the render the fixture test wrote to `.diff/`
- Verification round 1: also `Export/PdfExporter.swift` (lines 1-50), the document-building helpers and two failing
  tests in `Tests/XoppRenderTests/PdfExportTests.swift`, and my own benchmark programs (written in a scratch folder
  outside this copy, using only Core Graphics calls)
- Verification round 2: nothing new from the copy. To see the new tests fail on the round 1 drawing code, I reversed my
  own uncommitted changes with `git diff HEAD` and `git apply -R`, ran them, and put the new files back.
- Build and test output of my own runs
- `git status`, and one `git log --oneline` on this copy, which showed only its single initial commit

URLs: none.

The harness loaded the owner's general `CLAUDE.md` files and memory index into my context before I started. The index
has one-line project summaries that name Kallio Notes and Xournal projects; I saw nothing in them about drawing paper
backgrounds or about code for it, and I opened none of the files it links to.

## Statement

I did not open, search or ask about anything on the forbidden list in `CLEANROOM_BRIEF.md`. The structure and names
are my own, written from the spec. One limit I cannot rule out: I am a language model, and I cannot certify what public
source code was in my training data. I did not consult or knowingly reproduce any.

## Test results

(First round. The current figures are under "Verification round 1".)

- `PaperSpecTests`: 51 tests, 0 failures (all 47 spec items, one test each, plus four extra tests).
- `FixtureRenderTests`: 7 tests, 5 passed, 2 failed (3 assertions). Neither failure is about the paper:
  - `testFixturesMatchTheReference`, `strokes` page only (29.7 % mismatch, coverage gap 1.0): our ink inside the
    stroke area is zero because the stroke painter is still a stub. All other pages in that test are within limits.
  - `testHiddenLayerIsNotDrawn`: the visible blue stroke is missing, for the same reason.

Paper observation, for the integrator: the `strokes` page is graph paper (`m1=40,rm=1`). The grid has the same lines
and extent as the reference image. In areas with no strokes, about 0.6 % of pixels still differ from the reference by
9-17 grey levels, where a line's edge reaches a fraction into the neighbouring pixel. That is under the page's 1.54 %
limit by itself but will add to any stroke differences, so rerun this test once the stroke painter exists.

## Spec points that were ambiguous, and how I resolved them

1. **Test 45 (resolved).** It was missing from the spec I was first given. I reported this, the orchestrator said it
   had been dropped by mistake and updated `CLEANROOM_SPEC.md` (nothing else changed). `test45_isometricMinimumSideAndCap`
   now implements it; no source change was needed. My two earlier stand-ins stay as `testExtra_section6Limits` and
   `testExtra_oddPageSizesDoNotCrash`. Test 45 names no page size or scale for its first cases (I used 100 x 100 at
   S = 4), and its 100 x 200000 page is checked through a 100 x 100 window starting at y = 100.
2. **Non-finite, zero or negative page size:** nothing at all is drawn (section 3 asks for a fill of `(0,0,W,H)`,
   section 6 only that nothing crashes).
3. **Graph with `rm` when the other direction is over the cap:** the lines still end at the first and last positions
   that direction would have had, since each direction is judged separately. If the other direction has no position
   at all, or only one, nothing is drawn in this one.
4. **Margin line "outside the page":** skipped when its whole width is outside `0…W`; a line straddling an edge is
   drawn.
5. **No clip to the page rectangle:** as section 2 leaves clipping to the context, wide lines and square or round
   caps can reach past the page edge in a context that is not clipped to the page (e.g. `ruled` with `lw=256`).
6. **Staves colour:** `f1`/`af1` override the black/white default, as for other rulings.
7. **Dense but legal patterns (open question O3):** for dots this is settled by test 48 up to A4 (see below).
   There is still no total cap, and larger pages have no time limit. Only what the clip shows is generated.
8. **Tiles of diagonal rulings:** Core Graphics antialiases a diagonal up to about 5 grey levels differently under a
   shifted transform (the same with my culling switched off), so my extra tile-versus-page test allows 8.

## Verification round 1 (2026-12-08)

A behaviour report from black-box verification (observed outputs only, no code), passed on by the orchestrator, who
also added test 48 to `CLEANROOM_SPEC.md`:

1. Translucent dots, more than about 2 000 of them, came out the wrong colour from an exported PDF in Apple's PDF
   renderer. Cause on my side: those were drawn through nested transparency layers.
2. Dense dots took minutes (`dotted` `r1=0.25` on 200 x 220: 297 s; A4 `r1=1`: 82 s).
3. A colour with trailing white space falls back to the default: correct per the spec, unchanged.

### What changed

(The drawing of dots described here was replaced in round 2, except the opaque pre-mixed colour. The pattern and its
limits now apply only below 0.55 pt.)

- **No transparency at all.** Dots only ever lie on the flat paper fill, so their colour is mixed with the paper
  first and they are drawn opaque. Overlaps are then "painted once" by construction.
- **Fused dots** (radius at least the lattice's covering radius: `pitch/√2` for `dotted`, `side/√3` for
  `isodotted`) are drawn as one shape: the box of centres, the scalloped border outside each side (sampled at most
  0.05 pt apart) and the discs at the corners.
- **Otherwise**, up to 200 000 dots in view are drawn one by one, eight to a path. Core Graphics' time grows far
  faster than the number of shapes in one path, which is what made the old 2 048-dot paths slow.
- **Beyond 200 000**, the inside is a vector `CGPattern` with many dots per cell, and the dots round the border are
  drawn singly.

### Limits of the pattern, for review

- Up to 2 million dots the cell keeps the true period (`.noDistortion`): Core Graphics may place a cell up to one
  device pixel off.
- Above 2 million (pitch under about 0.55 pt, where the page reads as a flat tint) the cell is rounded to whole
  points and drawn with `.constantSpacingMinimalDistortion`. Pitches with a decimal or two (0.25, 0.3, 0.5) fit
  exactly; an awkward one can have its period changed by up to 0.26 % (computed over the pitches that reach this mode
  on A4), which puts a dot at the far side of A4 up to about 2 pt from its exact place. At fractional zoom factors
  Core Graphics also rounds each cell to whole pixels, which can add several pixels. Border dots stay exact, so a
  thin seam is possible along the right and bottom edges. The other ways I measured took too long at this density.
- Where dots overlap without fusing, edges are composited path by path, so an antialiased edge pixel can be a little
  heavier than in a single union. Colour and shape are unaffected.
- Mixing the colour with the paper would differ from real alpha only if a caller set a global alpha or blend mode
  on the context before painting paper. Neither caller does.

### Results (debug build, macOS; no iOS device or simulator run)

- `PaperSpecTests`: 55 tests, 0 failures (items 1-47 one test each, item 48 in two tests, six extra tests).
- Timings, bitmap at 2 and 4 px/pt, PDF through `PdfExporter`, opaque and translucent alike:

  | Case | Before | Bitmap now | PDF now |
  |---|---|---|---|
  | `dotted r1=0.25`, 200 x 220 | 297 s | 0.008 s | 0.019 s |
  | `dotted r1=1`, A4 | 82 s | 0.019-0.023 s | 0.039 s |
  | `dotted r1=0.25`, A4 | not reported | 0.029-0.033 s | 0.065 s |

  Slowest of all the test 48 cases (including `lw` 0.1, 8 and 256): 0.75 to 0.89 s between runs.
- Translucent-dot PDFs rasterised with `CGPDFDocument` at 2 px/pt: no pixel differs from the bitmap paint by more
  than 3, over fourteen cases covering all three ways of drawing.
- `FixtureRenderTests|PageRendererTests|PdfExportTests`: 16 tests, 12 passed, 4 failed (5 assertions). None is about
  the paper; all come from the stroke painter stub:
  - `FixtureRenderTests`: the same two tests and three assertions as in the first round.
  - `PageRendererTests`: 3 of 3 pass.
  - `PdfExportTests.testHiddenLayerIsLeftOut`: the visible stroke is missing.
  - `PdfExportTests.testTextIsSelectableAndHighlighterDoesNotHideIt`: the PDF has no `Multiply` blend, which the
    highlighter stroke would bring.

Same clean-room rules as before: I opened nothing on the forbidden list.

## Verification round 2 (2026-12-08)

A second behaviour report (observed outputs only): at pitches that must be exact (0.55 pt and up) the round 1
drawing (1) lost the right-most column of dots on crowded pages, (2) partly lost a column near the left edge of
`dotted` pages, and (3) showed pale 1 px horizontal lines inside fused dots.

### Causes

1. `PaperSteps.indices(from:through:)` could drop a position lying exactly on a bound, by rounding; the dots round
   the pattern's border were picked with it.
2. A `CGPattern` is placed to the nearest pixel, which cuts or doubles dots at cell joins. It cannot be made exact.
3. The fused outline's pieces overlapped by only 0.05 pt, so their shared edges showed.

### What changed

- **No pattern at 0.55 pt and above.** In a bitmap every dot is drawn, as paths of up to 64 dots stacked in one
  column. Core Graphics fills those far faster than dots side by side.
- **In a PDF** (a context without bitmap data) over 20 000 dots are held as blocks of up to 64 x 64 drawn through a
  `CGLayer`, which the PDF stores once as a vector object. An invisible rectangle in each block stops Core Graphics'
  antialiased clip from shaving the outer dots. Both routes group dots into paths alike.
- **No pale seams:** any pixel the dots cover only between them lies wholly inside one solid shape. Overlapping
  neighbours get a "neck" (a bar along their centres, as wide as their overlap). Fused dots are two rectangles plus
  the rim of each border disc beyond them, and the corner discs. The thin outline pieces are gone.
- The index window now checks the positions themselves.
- Below 0.55 pt, dots that are neither fused nor under 200 000 in view still use the round 1 pattern, with its
  approximations (a pixel or so; more above 2 million, as described in round 1).

### Tests added

`testExact_*` hold full-page renders, bitmap and PDF through `CGPDFDocument`, at 4 px/pt against an oracle written
from the spec's lattice formulas: covered pixels within 3 levels of the dot colour, bare pixels paper, partly covered
ones near their share, ink at every dot centre. Run against the round 1 drawing code they fail (562 failed checks
over four of them), on all three reported defects.

- Normal run: strips of A4 for all twelve pitches, three dot sizes, both styles (bitmap opaque, PDF translucent);
  the large page at three pitches; the reported pages; tiles; and every pixel of 14 A4 pages including dots 40 and
  256 pt wide.
- With `PAPER_FULL_SWEEP=1` (run once, before the last two small changes listed below): all twelve pitches on both
  pages and all four of bitmap/PDF x opaque/translucent. 0 failures in 451 s.
  After it I only added the fallback for a failed `CGLayer` and the whole-page test.

### Results (debug build, macOS; no iOS device or simulator run)

- `PaperSpecTests`: 62 tests, 0 failures (items 1-47 one test each, item 48 in two, seven `testExact_`, six extra).
- Timings for test 48 on A4, opaque and translucent alike:

  | Case | Bitmap, 2 and 4 px/pt | PDF |
  |---|---|---|
  | `dotted r1=1` (limit 1 s) | 0.004-0.009 s | 0.015 s |
  | `dotted r1=0.25` | 0.012-0.026 s | 0.059 s |
  | `dotted r1=0.55,lw=0.66` (1.65 million dots) | 0.89-0.96 s | 0.079 s |
  | `isodotted r1=0.55,lw=0.62` (1.9 million dots, slowest) | 0.99-1.24 s | 0.15 s |

- `FixtureRenderTests|PageRendererTests|PdfExportTests`: 16 tests, 12 passed, 4 failed (5 assertions), the same as in
  round 1, all from the stroke painter stub.

### Limits, for review

- **One PDF pixel can differ by more than 3.** On `isodotted r1=0.7,lw=0.78`, translucent, 1 pixel of 8 million
  differs from the bitmap by 4 levels. It does so also with every dot written inline, so I take it to be Core
  Graphics rounding coordinates as it writes a PDF. `testExact_wholePages` therefore allows 2 such pixels of at most
  6 levels; the test 48 comparison still allows none.
- **Pages larger than A4 have no time limit and are now slower.** Exact bitmap drawing costs about 0.6 µs a dot (my
  estimate from the A4 figures), so a 2400 x 1800 page with 14 million separate dots takes around 8 s at full size.
  Screen tiles draw only what they show.
- At edges, where shapes of one colour overlap, an antialiased pixel can be a little heavier than in a single union.

Same clean-room rules as before: I opened nothing on the forbidden list.
