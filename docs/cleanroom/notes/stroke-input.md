# Clean-room record: unit `stroke-input`

- **Implementer:** Claude Sonnet 5.5 (`claude-sonnet-5-5`), an AI agent run through Claude Code in T3 Code.
- **Date:** 8 December 2026.
- **Source of the behaviour:** `CLEANROOM_SPEC.md` (`stroke-input.md`) only.

## Written

| File | What is new |
|---|---|
| `Packages/XoppKit/Sources/XoppCore/Ink/Stabilizer.swift` | the `Stabilizer` class (spec A2–A4) and the header comment |
| `Packages/XoppKit/Sources/XoppCore/Ink/StrokeBuilder.swift` | `extendStroke`, its two private constants, the private `appendWidthRamp`, and the header comment |
| `Packages/XoppKit/Tests/XoppCoreTests/StrokeInputSpecTests.swift` | all 61 acceptance tests plus 4 edge cases |

The settings types, `stabilizerConfig`, `makeStabilizer`, `stabilizeEnd` and the rest of `StrokeBuilder.swift`
are unchanged.

## Design

The stabiliser keeps a fixed-size array of the newest N entries (position after inertia, raw pressure, time) and
the nib velocity; each push runs inertia, picks how many newest entries count, and averages them. The catch-up
builds the quadratic Bézier directly from the spec's geometry. `extendStroke` validates, applies the minimum
motion rule, lets a private helper store the intermediate points of a width jump, then appends the sample itself.

## Files and URLs read

Opened (wholly or in part):

- `CLEANROOM_BRIEF.md`, `CLEANROOM_SPEC.md`, `AGENTS.md`
- `Packages/XoppKit/Sources/XoppCore/Ink/Stabilizer.swift` and `StrokeBuilder.swift` (the stubs and owner code)
- `Packages/XoppKit/Package.swift`
- `Packages/XoppKit/Sources/XoppCore/Model/Elements.swift` (first 20 lines, for `StrokePoint`)
- `Packages/XoppKit/Sources/XoppCore/Model/Rgba.swift`
- `Packages/XoppKit/Tests/XoppCoreTests/LaserTests.swift` (first 30 lines, for the test style)
- `git status`, and `git diff` of `Packages/XoppKit/Package.resolved` (uncommitted changes only)
- Output of my own builds and test runs

Seen as single matching lines from a text search for the API names (the files were not opened):
`Sources/XoppRender/Wet/WetInkPlanner.swift`, `Tests/XoppRenderTests/WetInkPlannerTests.swift`,
`Tests/XoppCoreTests/TestSupport.swift`, `Tests/Fixtures/public/line-styles-web/SOURCE.md` (its lines name the
functions a fixture script calls; no implementation), and files under `App/` (settings, toolbar and canvas code that
calls these functions). Directory listings of `XoppCore/`, `XoppCore/Ink/` and `Tests/XoppCoreTests/`.

Context the harness loaded by itself before the task: the owner's workspace `CLAUDE.md` files and a memory index of
one-line project notes. They contain no source code or algorithm for this unit, and I opened none of the linked notes.

URLs: none. No web search.

## Spec points that needed a decision

1. **Non-finite raw position (section 5 leaves it free).** `push` ignores it: returns `nil` and changes no state.
   Letting it through would leave a strong stabiliser's inertia velocity non-finite for the rest of the stroke.
2. **Tests 48, 49, 53–55 ("a freshly created light stabiliser").** Input kind and first sample are not stated. I used
   a mouse stabiliser from `(0,0,–)`; the expected results do not depend on the choice.
3. **Test 32.** "with A absent" could cover only some of the cases, so each case runs with A absent and present.
4. **Test 61.** The release sample and the pattern of the mixed spacing are not stated. I used release
   `(131.25, 44.5, 0)` and blocks of nine samples alternating between 4.17 ms and 16.7 ms.
5. **Width jump, last point.** The k = n point is the sample itself, with exactly w₁, instead of P plus a rounded
   fraction. The finishing step compares positions exactly, so rounding there would add a near-duplicate point.
6. **Unreachable cases.** A non-finite point A in the catch-up counts as "no direction". A distance in Part B that
   overflows to infinity stores the sample alone, so nothing non-finite is stored.

No spec test was impossible or self-contradictory.

## Test results

- `StrokeInputSpecTests`: 65 passed, 0 failed.
- `WetInkPlannerTests` (existing, not edited): 7 passed, 0 failed.

The build rewrote `Packages/XoppKit/Package.resolved`; I restored it and did not commit that change.

## Statement

I did not open, search or ask about anything on the forbidden list in `CLEANROOM_BRIEF.md`: no git history, no other
checkout or build cache of Kallio Notes or Xournal, no Xournal++ source, no draft specs or reports, and no other
agent's thread or notes.
