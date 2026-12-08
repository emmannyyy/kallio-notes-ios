# Clean-room record: unit `format-bits`

- **Implementer:** Claude Sonnet 5.5 (`claude-sonnet-5-5`), as a delegated sub-agent.
- **Date:** 2026-12-08.

## What was written

- `Packages/XoppKit/Sources/XoppCore/Format/StrokeXml.swift`: `formatLineStyle(_:)`.
- `Packages/XoppKit/Sources/XoppCore/Format/ElementXml.swift`: `isHomogeneousScaling(_:)`, `isPositiveScaling(_:)`,
  `textToNode(_:)`, `imageToNode(_:)`, and new private helpers `matrixTolerance`, `nearlyEqual`, `imageGeometryAttrs`.
- `Packages/XoppKit/Tests/XoppCoreTests/FormatBitsSpecTests.swift`: spec tests 1–51 (numbered in the names) and
  3 extras (process locale, NaN in each scale entry, link boxes reaching the link writer).

## Design

Dash patterns are a `switch` on exact array equality, with `%.2f` (no locale) for everything else. The text and image
writers append attributes in the spec's order; image geometry is one private function that returns early for "no
matrix" and "upright scale with a stored size", then handles the general matrix case. The existing `formatMatrix`,
`naturalSize`, `boxAttrs`, `payloadNodes`, `imagePixelSize`, `apply` and `aabbOf` are reused unchanged.

## Everything read

In this working copy only:

- `CLEANROOM_BRIEF.md`, `CLEANROOM_SPEC.md`, `AGENTS.md`
- `Packages/XoppKit/Package.swift`
- `Sources/XoppCore/Format/StrokeXml.swift`, `ElementXml.swift`, `NumberFormat.swift`, `Numbers.swift`,
  `ModelParser.swift` (parts: document, element, text, image, matrix and align parsing)
- `Sources/XoppCore/Xml/XmlNode.swift`, `XmlSerializer.swift`, `XmlParser.swift` (first part)
- `Sources/XoppCore/Model/Elements.swift`, `Matrix.swift`, `Rgba.swift`, `Layer.swift` (first part)
- `Sources/XoppCore/Geometry/ElementBox.swift`
- `Tests/XoppCoreTests/TestSupport.swift`
- Directory listings, `grep` results for parser entry points, and my own build and test logs.

No URLs and no web searches.

The agent harness preloaded the owner's global and workspace `CLAUDE.md` files and a memory index into the session
before the task started. The index has one-line project notes, some naming the Kallio Notes / Xournal apps, with no
source code and nothing about this writer. I did not open any memory file.

## Spec points that were ambiguous or in tension

1. **§6.2 "do not read the payload into a `String`" against §6.1 case B.** Case B asks for `imagePixelSize(box)`, and
   that existing helper reads `payload.text` (a temporary, uncached `String`) when there is no stored size. I called
   it as the spec says. The nodes stay source-backed (test 50 covers this path), but a large payload is copied once in
   memory there. Changing `imagePixelSize` is outside this unit.
2. **§4 uniform scale tests the sign of `xx` only.** With values below ε, e.g. `xx = 1e-9`, `yy = -1e-9`, the uniform
   check is true while the per-axis check is false. Implemented as written.
3. **§4 with `xx = yy = +∞`.** `∞ − ∞` is NaN, so "strictly less than ε" fails: not uniform, but per-axis. Implemented
   as written.
4. Tests 21, 22 and 37 give only some attributes or describe the output in part. The test file compares the full XML
   that §5 and §6 imply.

No spec test was impossible or self-contradictory.

## Results

- `FormatBitsSpecTests`: 54 run, 0 failures.
- `RoundTripTests|DocumentEditTests|WhiteboardTests`: 27 run, 0 failures.

## Statement

I did not open, search or ask about anything on the forbidden list in `CLEANROOM_BRIEF.md`: no git history, no other
checkout or worktree, no spec drafts or reports, no Xournal++ source, no other agent's thread. As a language model I
cannot inspect my training data, so I cannot say what public code it contained; the code here was written from the
spec and the files listed above.
