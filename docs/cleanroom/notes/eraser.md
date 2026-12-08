# Clean-room record: unit `eraser`

- **Implementer:** Claude Sonnet 5.5 (`claude-sonnet-5-5`), as a delegated sub-agent.
- **Date:** 2026-12-08.
- **Source of behaviour:** `CLEANROOM_SPEC.md` (eraser.md, 58 acceptance tests).

## Files delivered
All under `Packages/XoppKit/`:
- `Sources/XoppCore/Ink/Eraser.swift`: the declared API, the counter and the whole-stroke test (replaces the stub).
- `Sources/XoppCore/Ink/EraserSquare.swift` (new): square containment and slab clipping.
- `Sources/XoppCore/Ink/EraserCut.swift` (new): the standard erase (passes, reach rules, pieces).
- `Tests/XoppCoreTests/EraserSpecTests.swift` (new): tests 1–58 (`test01_`…`test58_`) and eight extra checks (`test90_`–`test97_`).

`strokePointBounds` and `PointBounds` are as the stub already had them.

## Design
Each segment is clipped to the outer square with the slab method, and connected clips form passes; each segment
says on its own whether it gives its pass a reason to be removed (goes inside, arrives head-on at a side, or is an
end segment meeting the end rules). The stretches between removed passes become pieces, and for a closed stroke the
tail piece (minus its last point) is put in front of the head piece. Cut positions come from the exact outer square
and are put onto its boundary; membership of the outer square allows only a few units in the last place, the inner
square's edges 1e-9 pt, and stretches of 1e-7 pt or less count as nothing.

## Test results
- `--filter EraserSpecTests`: 66 run, 0 failures.
- `--filter "DocumentEditTests|SquiggleTests|TapeLayerTests"`: 25 run. `SquiggleTests` (8) and `TapeLayerTests` (11)
  pass. `DocumentEditTests` (6) has 4 assertion failures in 3 tests. None of its tests calls the eraser; the failures
  come from XML writing that is still stubbed for other units, and the tests were not edited:
  - `testInsertsAStrokeBetweenElementsAtTheWebChildIndex`: a dashed stroke is written without its `style="dash"`
    attribute (`formatLineStyle` is a stub).
  - `testReplaceTextMatchesTheWebNodeAndUndoRestoresTheXml` (2 assertions): a text element is written without its
    `font`, `size`, `x`, `y`, `color` attributes (the text node writer is a stub).
  - `testInsertElementsAppendsInOrderAndUndoRemovesBoth`: the saved XML differs where an added text element is
    written bare (same stub).
- The app target was not built (no xcodebuild in the brief). The public signatures are unchanged.
- Test 41's save and reopen check passes with the other stubs in place; it checks only point counts and the last
  width, so dashes surviving a save is not covered here.

## Spec points that needed a reading
1. **A reaching pass of zero length** (4.4 rule 3 or 4, with the end point exactly on the outer square's boundary
   and the rest of the stroke outside). Nothing can be removed, so the answer is *untouched*, as 4.7 prefers. This
   also means a second erase at the same place leaves the new pieces alone.
2. **Rounding on boundaries.** "Strictly inside I" means more than 1e-9 pt inside. Touching or overlapping the outer
   square includes 16 units in the last place of its coordinates (about 1e-13 pt on a page). A stroke whose whole
   length is under 1e-7 pt but not zero is judged as one pass.
3. **Rule 2 with repeated points:** the arriving segment is the last one of non-zero length into that position.
4. **h < 0 or width < 0:** the answer is *untouched* / *no*, and the call is counted like any other if it gets past
   the box check (4.2). A negative H is an empty square, which overlaps nothing.
5. **Any non-finite point coordinate** makes the standard erase answer *untouched* for the whole stroke. A stroke
   whose first coordinate is NaN has a NaN cached box, so both functions reject it uncounted, except the whole-stroke
   test with infinite h, which does not ask the box.
6. **Test 51** allows a repeated cut position; the test removes consecutive repeats before comparing.
7. **Test 54** allows two answers; this implementation makes the cut, and the test accepts *untouched* too.

No acceptance test was found impossible or self-contradictory.

## Verification round 1 (2026-12-08)
The orchestrator sent a report of outputs seen in black-box verification (behaviour only, no code).

1. **Reported:** cut ends lay about 1e-9 pt outside the outer square, up to about 1.9e-7 pt from the exact
   intersection. **Cause:** cuts were taken against the square widened by the rounding allowance. **Changed:** cut
   parameters come from the exact square and the cut is put onto its boundary; the outer allowance shrank to a few
   units in the last place, and so did the distance at which a cut is taken to be a stroke point (was 1e-8 pt, which
   could also move a cut). Tests `test93_` (spec 13, 17, 18, 24 and 58 to 1e-12), `test94_` (stroke points near a
   side), `test95_` (random cuts); `test92_` tightened to 1e-12.
2. a. **Reported:** whole-stroke test with infinite h answered *no* for a stroke whose first point had a NaN
   coordinate. **Changed:** with infinite h and a finite centre it answers *yes* if any point is finite, without
   asking the cached box. Test `test96_`.
   b. **Reported:** standard erase with negative h but H > 0 and overlapping boxes was not counted. **Changed:** it is
   counted and still answers *untouched*. By the same reading of 4.2, negative width and the whole-stroke test with a
   negative h that passes its box check are now counted too. Test `test97_`.

Results after the changes: `EraserSpecTests` 66 run, 0 failures; `DocumentEditTests|SquiggleTests|TapeLayerTests` 25
run with the same 4 assertion failures in the same 3 tests as above.

Nothing further was read in this round beyond this working copy's own eraser files and build and test output, and
nothing on the forbidden list was opened.

## Everything read
- `CLEANROOM_BRIEF.md`, `CLEANROOM_SPEC.md`, `AGENTS.md`.
- Under `Packages/XoppKit/`: `Package.swift`; the diff of `Package.resolved` made by the build (then restored);
  `Sources/XoppCore/Ink/Eraser.swift` (stub); `Model/Elements.swift`; `Edit/EraseEdits.swift`;
  `Format/StrokeXml.swift`; `Format/DocumentIO.swift`; parts of `Format/Create.swift`, `Format/ModelParser.swift`,
  `Edit/DocumentEdits.swift`; the first 60 lines of `Tests/XoppCoreTests/TestSupport.swift`.
- Search-result lines only: `Edit/TapeLayer.swift`, `Ink/Squiggle.swift`, `App/Canvas/CanvasTape.swift`; declaration
  lines in `Format/XoppWriter.swift` and `Model/` files; the `CLEAN-ROOM STUB` comment lines in other units' stubs;
  test names in `Tests/XoppCoreTests/DocumentEditTests.swift`; directory listings of the package folders.
- Build and test output of this working copy.
- Git in this working copy only: `git status`, `git config user.name/email`, `git diff` of `Package.resolved`, and
  one `git log --oneline -3`, which showed only the single starting commit of this copy.
- URLs: none. (SwiftPM resolved third-party packages from its shared download cache while building.)

The agent session also loads the owner's general instruction files and memory index automatically. They name other
projects but hold nothing about how the eraser works, and nothing they point to was opened.

## Statement
I did not open, search or ask about anything on the forbidden list: no git history, no other checkout of Kallio Notes
or Xournal, no Xournal++ source, no spec drafts, reports or other agents' threads. The code was written from the spec
and general geometry. As a language model I cannot inspect what was in my training data, which may include public
open-source code; I consulted none and did not set out to reproduce any.
