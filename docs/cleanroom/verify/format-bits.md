# Black-box verification: unit `format-bits`

2026-12-08. OLD = commit `73091e7`. NEW = `73091e7` with `Format/StrokeXml.swift`, `Format/ElementXml.swift` and
`FormatBitsSpecTests.swift` copied from `wt/cleanroom-format-bits` (HEAD `111bc93`).
Spec: `cleanroom/specs/format-bits.md`.

## Verdict: MATCH

No difference found on any input.

## 1. Old tests

Filter `PaperStyleTests|FixtureRenderTests|PageRendererTests|ElementXmlTests|StrokeStyleTests|RoundTripTests|
DocumentEditTests|WhiteboardTests|M2aReviewTests|M2bReviewTests|XournalExportTests|PdfExportTests`:
OLD 96 / 96 pass, NEW 96 / 96 pass. (That NEW tree also had the new `paper` files.)

## 2. New spec tests on OLD

`FormatBitsSpecTests`: OLD 54 / 54 pass, NEW 54 / 54 pass.

## 3. Differential (fixed seed, same inputs both sides, exact string equality)

The two output files are byte-identical (SHA-1 `e8a399e0d6572af359dd76b06a5df885bbe5c0b5`).

| Kind | Inputs | Mismatches |
|---|---|---|
| dash pattern → `style` value | 8,000 | 0 |
| matrix classifications (both) | 12,000 | 0 |
| matrix formatting | 12,000 | 0 |
| text node (direct, and through the element writer) | 8,000 × 2 | 0 |
| link node (both whole files were replaced, so checked too) | 2,000 | 0 |
| image / teximage node (direct, and through the element writer) | 14,000 × 2 | 0 |
| image parsed from XML, then written (source-backed payload flags) | 1,500 | 0 |
| whole stroke node, stroke XML string, width string, pressure flag | 6,000 | 0 |
| colour formatting with explicit alpha | 3,000 | 0 |
| dash values under a `de_DE` C locale | 4 | 0 |

For the image cases the comparison also included child order, whether any child object is shared with the input
(never) and whether the input text was left unchanged.

Coverage:

- Dash results: custom 6,432; none 521; `dash` 372; `dashdot` 365; `dot` 310.
- Matrices: identity, uniform and per-axis scale, rotation, quarter and half turns, mirror, shear, values at 0.5 to
  2 times the 1e-8 tolerance, zero and signed zero, NaN and infinity, arbitrary. Text: 6,169 with a `matrix`
  attribute, 1,831 without.
- Text: random wrap (including absent, negative, non-finite), align, justify, `fn`, `ts`, url, strings with XML
  specials, control characters and emoji.
- Images: 9,295 `image`, 4,705 `teximage`. Geometry written: frame + matrix 5,426; frame with natural size 3,474;
  matrix only 3,284; nothing 1,200; frame without natural size 616. Stored natural sizes absent, partial, 0,
  negative, NaN, infinite; PNG and JPEG header payloads (including truncated and out-of-range sizes), split and
  empty payload nodes, attachments, latex.

## 4. Against the spec

Dash values (8,000) and matrix classifications (12,000) were also recomputed independently from the spec text:
0 mismatches on both sides. The other rules are covered by the 54 spec tests.

One observation, the same on both sides and consistent with §4 as written: a matrix such as
`[1e-300 0 0 -1e-300 …]` passes "uniform positive scale" but fails "positive per-axis scale", because the uniform
check only tests the sign of `xx`.

## 5. Difference classes

None.
