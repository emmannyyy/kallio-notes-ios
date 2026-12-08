# Clean-room record: `stroke-render`

- **Implementer:** Claude Sonnet 5.5 (`claude-sonnet-5-5`)
- **Date:** 2026-12-08

## Statement

I did not open, search or ask about anything on the forbidden list in `CLEANROOM_BRIEF.md`. I read no git
history, no other checkout, no Xournal++ source, no spec drafts, reports or other agents' threads, and I used
no web search or web page. The code was written from `CLEANROOM_SPEC.md`, general geometry and my own
measurements of Core Graphics in this working copy.

For completeness: my agent harness loads the owner's memory index into every session. It has one-line titles
about many projects, some of them Kallio Notes / Xournal. It holds no code and nothing about stroke painting
that I used, and I opened none of the linked notes.

## Everything I read

All inside this working copy; some files only in part.

- `CLEANROOM_BRIEF.md`, `CLEANROOM_SPEC.md`, `AGENTS.md`
- `Packages/XoppKit/Package.swift`
- `Sources/XoppRender/`: `Stroke/StrokePainter.swift` (stub), `Stroke/AppendStroke.swift`,
  `Wet/WetInkRenderer.swift`, `XoppRender.swift`, `Page/BitmapContext.swift`, `Page/PageRenderer.swift`,
  `Export/PdfExporter.swift`
- `Sources/XoppFind/Ink/InkPageRaster.swift`
- `Sources/XoppCore/Model/Elements.swift`, `Sources/XoppCore/Model/Rgba.swift`
- `Tests/XoppRenderTests/`: `PixelCompare.swift`, `PageRendererTests.swift`, `WetInkPlannerTests.swift`
- Directory listings, a search for callers of `StrokePainter`, a search for a few type names, and the names of
  the files marked `CLEAN-ROOM STUB`.
- URLs: none.

## Design

`StrokePainter` classifies the span and handles compositing (pen fill, highlighter multiply, one transparency
layer for a filled highlighter). `StrokeOutline` draws it: constant width is native Core Graphics stroking;
pressure strokes are capsules, cut by `DashPattern`, collected by `CapsuleChain` and filled in one non-zero
operation. Points are read through the index range, never copied.

### How `CapsuleChain` builds the union (rewritten in verification round 1)

Capsules that follow one another are traced as one outline, not overlapped: every segment's rectangle, at each
joint only what sticks out of the two rectangles (the outer sector, widened where the radius steps), and half
discs at true ends. All pieces wind the same way, so a non-zero fill is their union. Collinear dashes whose
round ends overlap are traced as one notched outline.

The only departures from the exact union, in every kind of context: arcs at joints are chords at most one
tolerance inside the circle, and radii that differ by no more than the tolerance are drawn as the larger one.
The tolerance is 0.05 device units and never more than 0.008 pt. (Above a radius of about 400 pt the cap of
256 chords per arc lets the chord error exceed it.)

## Results (after verification round 1)

`StrokeRenderSpecTests`: 53 tests, all pass. Every spec acceptance test 1–45 is covered; the `testExtra…` cases
are mine.

Speed (debug build): see "Verification round 1".

Existing tests, final run of `PageRendererTests|AppendStrokeTests|PdfExportTests`: 13 tests, 11 pass, 2 fail
(5 assertions). I did not edit them. In behaviour terms, both read a page background that is not there
(transparent black, 0, where white paper is expected); `PaperPainter` is still a stub here:

- `PageRendererTests.testGeneratedPageRendersIdenticallyTwice`: the corner of a lined page is not white.
- `PdfExportTests.testHiddenLayerIsLeftOut`: where the hidden stroke would be, there is no white paper. The
  visible blue stroke, painted by this unit, checks out.

First round, `PageRendererTests|AppendStrokeTests|WetInkPlannerTests`: besides the first test above, three
`WetInkPlannerTests` failed because the draft stroke gains no points (`StrokeBuilder` is a stub here).

I attribute these to other units' stubs; I could not run them against finished versions of those units.

## Verification round 1

### Reported (observed outputs only)

1. Spec test 22's area was wrong; now 5442 ±1.5 %.
2. In PDF contexts some dense pressure strokes were 8–10.5 % too large, ink up to 0.09 pt outside the shape.
3. Too slow: a 20 000-point pressure stroke took 0.14–0.19 s (now required: < 0.08 s solid, `[6,3]`, filled),
   and a 178-point stroke, width 19.6, dashes `[0, 7.07, 0]`, took 0.81 s (required: < 0.15 s).
4. Optional: two tip choices at dash boundaries. Left as they were; the spec allows either.

The report also said that constant-width and highlighter strokes are pixel-identical to a reference build. I
saw nothing of that build.

### Causes and changes

- **PDF size:** my merging of tiny segments measured in device units, which in a PDF are whole points, and drew
  a merged run at its largest radius. The record from round one wrongly called this harmless. Merging is gone,
  as are the chords for strokes over 2000 points.
- **Fill time:** Core Graphics was slow on heavily overlapping capsules. The outline construction above replaced
  them.
- **Debug-build time:** path building was then the main cost. The hot loops now use plain `Double`s and `while`
  loops, with no per-joint allocation.
- **Wide dashes:** overlapping dash ends on a straight run are bridged; zero-length dashes already inside a
  neighbouring dash are dropped.
- **Tests:** test 22 updated to 5442, test 45 to the new limits and the filled case. Added: PDF raster at
  32 px/pt against the reference union (the reported stroke and dense random ones), random bitmap strokes
  against the reference union, and a wide-dashed speed case.

### Measured here

| Paint (debug, 1200×1700 at 2 px/pt) | Before | After | Limit |
|---|---|---|---|
| 20 000-point pressure, solid | 0.181 s | 0.037 s | 0.08 s |
| same, `[6,3]` | 0.139 s | 0.056 s | 0.08 s |
| same, filled | not measured | 0.043 s | 0.08 s |
| 178 points, width 19.6, `[0, 7.07, 0]` (my own geometry) | 0.73 s | 0.113 s | 0.15 s |
| 1000 ten-point ranges | about 0.02 s | about 0.01 s | 0.2 s |

The report did not give the geometry of its two slow strokes, so these use mine (the 178 points are random
positions over the page).

The reported PDF stroke now measures 40.00 (in 4 px/pt pixel units) against a union of 40.04.

A one-off stress run (not kept in the test file) compared 1500 random bitmap strokes with the same capsules
filled one by one by Core Graphics: worst difference 0.063 pixel coverage and 0.5 % of area. That run came
before the chord cap, which only acts on very large radii.

### Known limits

- Strokes whose **width jumps at every point** are still slower: 20 000 points with a random width of 0.5–3 pt
  each took 0.19 s solid. Mildly noisy pressure (±0.2 pt) took 0.05 s solid, 0.07 s dashed; dense jittery
  0.3 pt steps took 0.10 s solid.
- Core Graphics itself over-covers when very many edges fall in one pixel: a 4801-point wavy stroke seen at
  0.5 px/pt came out about 7 % heavy (worst pixel 0.2).
- Wide dashed strokes whose dash ends overlap across a bend are not bridged and fill more slowly.

### Reading and exposure in this round

Also read: `PdfExportTests.swift` (the failing test and its rasteriser). One accident to disclose: while my job
waited in the shared build queue, I listed processes to see why, and the output showed another job's working
folder name (under `kallio-qa/wt/`) and some of its test names. I opened nothing there and used none of it, and
I did not repeat the listing. My statement at the top otherwise stands.

## Spec points that were ambiguous or look wrong

1. **Test 22, last sentence** stated an area (6251) that contradicted §3.4. Corrected in the spec to 5442
   during verification round 1; the painter gives 5437.
2. **Test 22, either radius at a boundary on a point.** The test builds two references (smaller and larger
   radius) and accepts an area between them; "fully ink" pixels come from the smaller one. The painter does not
   add a tip for a dash that only touches the end of a segment longer than zero.
3. **Test 41, cap of "test 15's solid line".** Not stated; tested with both round and butt.
4. **Test 39, pentagram line width.** Not stated; 2 used.
5. **A valid but microscopic dash list** (say `[2e-6]`) would mean tens of millions of dashes. A list that would
   lay more than 400 000 entries along one painted span is painted solid.
6. **Huge coordinates.** Points at or beyond ±1e9 are treated like non-finite ones, and widths are clamped to
   1e9 (both are "picture unspecified").
7. **Odd dash lists and constant strokes.** The list is written out twice before being given to Core Graphics.
8. **Dashes on three or more identical points** (zero total length): constant strokes ignore them; pressure
   strokes show discs if the starting phase is inside a dash.
9. **Current path.** It is not part of the graphics state; the painter discards any path the caller left.
