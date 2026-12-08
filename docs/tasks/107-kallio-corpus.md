# 107 — `.kallio` conformance corpus and reference renders

Worktree: `/Volumes/Regular Files/Repos/kallio-qa/wt/ios-f107`, branch `kallio/107-corpus`.
Depends on card 104. Spec: `/Volumes/Regular Files/Repos/kallio-qa/specs/kallio-format.md` §9.
Rules: `docs/tasks/1xx-RULES.md`.

## Goal

A generator test that writes the cross-platform corpus into
`/Volumes/Regular Files/Repos/kallio-qa/specs/kallio-corpus/` (outside this repo): about 22 files, each with an
`expected.json`, and PNG reference renders of every page made by the iPad renderer. Every other platform must pass it.
Model it on `Packages/XoppKit/Tests/XoppCoreTests/FixtureGenerator.swift` (read it: `renderReferences` is the
renderer call to reuse, one pixel per point).

## Files

- `Packages/XoppKit/Tests/XoppKallioTests/KallioCorpusGenerator.swift` (new). It does nothing unless the
  environment variable `KALLIO_CORPUS_OUT` is set to the output folder; then it deletes and rewrites
  `$KALLIO_CORPUS_OUT/valid`, `/invalid`, `/bench` (never anything else).
- `Packages/XoppKit/Tests/XoppKallioTests/KallioCorpusCheckTests.swift` (new): reads the corpus back (skips when the
  folder does not exist) and checks rule 6.

## Behaviour

1. **Deterministic**: a seeded random generator (write a tiny SplitMix64 struct in the test; seed = the file name's
   CRC-32) for every id, etag and point jitter; dates fixed `2026-12-08T00:00:00.000Z`; generator string
   `"Kallio Notes corpus 1"`. Running the generator twice gives byte-identical files (test it). To make ids
   deterministic, build the `XoppDocument` with explicit ids (the `id:` initialiser parameters from card 103) and
   write with `KallioNotebook.create` — if `create` stamps random etags or a new notebook id, give
   `KallioSaveInput`/`create` an optional `seed` hook in `XoppKallio` (small, documented, test-only) and say so in
   the PR body.
2. **valid/** (each `<name>.kallio` + `<name>.expected.json` + `<name>/page-<n>.png`):
   | name | content |
   |---|---|
   | `empty` | 1 blank A4 page, plain white |
   | `papers` | 8 A4 pages: plain, ruled, lined, graph, dotted, staves, isograph, isodotted; one coloured (`#fff8e7ff`) and one with a custom `config` (`r1=14,lw=1.5`) |
   | `sizes` | Letter portrait, A4 landscape, A5, a 300 × 300 square, a 2000 × 400 strip |
   | `pen-styles` | ballpoint strokes in 6 colours and 3 widths; round/butt/square caps; dash, dashdot, dot and a custom dash `[4, 2, 1, 2]` |
   | `pressure` | 10 pressure strokes with varying widths (fountain-like), one 2-point pressure stroke |
   | `highlighter` | highlighter over text and ink, plus a highlighter rectangle with `fill` 128 |
   | `shapes` | line, arrow, double arrow, rectangle, ellipse, polygon, curve, each with its `shape` hint, one filled |
   | `text` | text boxes: left/center/right, wrapped (`wrap` 200), justify, a link with url, sizes 8–36, colours |
   | `unicode` | text in English, Chinese, Arabic, Hindi, emoji, and combining accents; a title with emoji |
   | `latex` | 5 formulas incl. a multi-line `aligned` one (render with `XoppLatex` to get the PNG asset) |
   | `images` | one PNG, one JPEG, one with a rotated matrix, one with a legacy `frame`, the same PNG used twice |
   | `layers` | 3 layers: named, unnamed, hidden "Notes"; a layer named "Tape" |
   | `pdf` | an embedded 4-page generated PDF (CoreGraphics: text + a diagram, A4 and one landscape page) with ink on pages 1 and 3 |
   | `bookmarks` | 6 pages, bookmarks on 1 ("Intro"), 4 ("") and 6 ("Chapter 3 — Végétaux") |
   | `whiteboard` | `whiteboardDocument()` with ink spread over 3,000 × 2,000 pt |
   | `dense` | 1 page, 5,000 strokes × 100 points with pressure (same as `bench-dense`) |
   | `big-500` | 500 pages, 5 strokes each, every page a different etag; bookmarks every 50 pages |
   | `forward-compat` | made with KallioKit directly: manifest keys `"future": {"x": 1}` top level and on a page, background `{"type": "hologram", "power": 9}` on page 2 (drawn plain), an entry `extensions/notes.txt`, a stroke with unknown field 111 = 42, an element with an unknown body (field 14), `minorVersion: 7`, a cache entry `cache/find-ink.json` |
   | `appended` | `pen-styles` after 3 append saves (dead bytes present) |
   | `foreign` | imported from a `.xopp` containing an element `<audio fn="x.mp3"/>` in a layer → kept as `Foreign` |
3. **invalid/** (each `<name>.kallio` + `<name>.expected.json` with `"reaction"`):
   | name | how it is made | reaction |
   |---|---|---|
   | `not-zip` | a PNG renamed | `not-kallio` |
   | `wrong-mimetype` | `mimetype` = `text/plain` | `not-kallio` |
   | `no-eocd` | `empty.kallio` with its last 30 bytes cut | `damaged` (no earlier EOCD exists) |
   | `interrupted-save` | `appended.kallio` + 3,000 bytes of a partial local entry and no EOCD | `recovered` (state = `appended`) |
   | `bad-manifest` | manifest is `{"format":"kallio"` (cut) — and it is the only state | `damaged` |
   | `newer-major` | manifest `version: 2` | `too-new` |
   | `requires-unknown` | `requires: ["holograms"]` | `read-only` |
   | `missing-page` | `papers` with `pages/<id of page 3>.kpage` removed from the directory | `page-damaged` [3] |
   | `bad-page-crc` | `papers` with one byte of page 5's data flipped | `page-damaged` [5] |
   | `page-id-mismatch` | page 2's entry has another `page_id` | `page-damaged` [2] |
   | `duplicate-page-id` | two manifest pages with the same id | `damaged` |
   | `bad-asset-path` | an asset whose `path` is `assets/../x.pdf` | `damaged` |
3b. **bench/**: `bench-500.kallio`, `bench-pdf-300.kallio`, `bench-dense.kallio`, `bench-images.kallio` exactly as
   described in `specs/performance-targets.md` "The benchmark notebooks" (no renders, no expected.json).
3c. **Deterministic PDFs**: CoreGraphics PDF contexts embed dates and random document ids. Build the generated PDFs
   the way `FixtureGenerator` builds its small PDF (read it; it writes PDF bytes by hand or strips them), or pass
   fixed `kCGPDFContextCreationDate`-style info and then check two runs are identical; if they are not, write the
   PDF bytes by hand (a few text and line operators per page are enough).
4. `expected.json` (valid): `{"title":…, "pageCount":…, "pages":[{"id":…, "width":…, "height":…, "background":
   {…}, "bookmark": label-or-null, "layers": n, "elements": n}], "renders": ["page-1.png", …]}` (for `big-500` and
   `dense`, renders only for pages 1 and 2). Invalid: `{"reaction": "...", "pages": [...]}`.
5. Renders: one pixel per point (`FixtureGenerator`'s path), PNG, sRGB, page background included, PDF backdrop
   included; whiteboard rendered at its saved size.
6. `KallioCorpusCheckTests`: for every `valid/` file: `kallio.py check` passes (python3, macOS only); `KallioNotebook`
   opens it, values match `expected.json`; open + load all pages + save to a temp copy → the copy is semantically
   equal (spec §9 rule 2: compare manifests as `KJSON` minus `modified`/`generator`/`cover`/`thumb`, page entries by
   decoded `KPageContent` equality, assets and unknown entries byte for byte); every `invalid/` file gives its
   reaction and its bytes are unchanged afterwards.
7. Also write `kallio-corpus/README.md` from the template at the end of this card (fill in the file list).

## README template (write it to `kallio-corpus/README.md`)

```markdown
# .kallio conformance corpus (v1)

Generated by the iPad app's `KallioCorpusGenerator` (kallio-notes-ios, `Tests/XoppKallioTests`) from spec
`../kallio-format.md` v1.0. Do not edit by hand; regenerate.

## Pass rules (every platform)
1. Every `valid/*.kallio` opens; title, page count, page sizes, backgrounds, bookmarks, and layer/element counts per
   page equal `<name>.expected.json`.
2. Open + save without edits gives a semantically equal file (spec §9 rule 2). `forward-compat` must keep every
   unknown key, field, entry and the unknown background.
3. Render every page at 1 px per pt and compare with `<name>/page-<n>.png`: per-pixel max channel difference ≤ 48
   allowed on at most 1.5 % of pixels, and mean absolute difference ≤ 2.0 (0–255). Text boxes may differ more (fonts
   differ by platform): for `text`, `unicode` and `latex` the limits are 6 % and 4.0. Report the numbers.
4. Every `invalid/*.kallio` gives the `reaction` in its `expected.json`, and the file's bytes are unchanged.
5. Files your app writes pass `python3 ../kallio-tools/kallio.py check`.

## Files
(list)
```

## Commands

```bash
cd "/Volumes/Regular Files/Repos/kallio-qa/wt/ios-f107"
KALLIO_CORPUS_OUT="/Volumes/Regular Files/Repos/kallio-qa/specs/kallio-corpus" "/Volumes/Regular Files/Repos/kallio-qa/bin/kallio-heavy" kallio-107-gen scripts/test.sh --filter KallioCorpusGenerator
"/Volumes/Regular Files/Repos/kallio-qa/bin/kallio-heavy" kallio-107 scripts/test.sh --filter KallioCorpusCheckTests
```

(`scripts/test.sh` passes the environment through; check that the variable reaches the test.)

## Done

The corpus is written, the check test passes, two generator runs give identical bytes; look at every PNG yourself
(open them) and say in the PR body that they look right; PR `Kallio conformance corpus generator (card 107)`.
The corpus files themselves live in kallio-qa (not committed to this repo).

## Do not touch

The app, `KallioKit` (except reporting bugs), licence files.

## Notes from card 104 (merged as #138)

- `KallioNotebook.create(at:from:notebookId:input:)` uses random ids and etags. For deterministic output, build the
  files directly with KallioKit (`KallioZipWriter.writeNew` + `KallioPageCodec` + `KallioManifest`), converting the
  `XoppDocument` pages with the bridge's internal mapping if it is reachable (`@testable import XoppKallio`), or with
  your own small mapping in the test. Do not add a seed hook to production code unless that is impossible.
- Asset types in 1.x are only PDF, PNG and JPEG (spec §7 rule 4).
