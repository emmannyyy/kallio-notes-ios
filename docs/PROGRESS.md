# Progress

One milestone per session. Update this file at the end of each milestone: what landed, test counts, and gaps.

| Milestone | Status | Notes |
| --- | --- | --- |
| M0 Scaffolding | blocked | Package tests and app build passed. UI smoke test not run: `df -g` shows 2 GB free. |
| M1a Core types and stroke builder | done | `scripts/test.sh`: 43 tests, 0 failures after the review fixes. Goldens in `Fixtures/goldens/m1a.json`. |
| M1b Stroke painter and wet-ink planner | not started | |
| M1c Canvas shell | not started | |
| M1d Wet ink and input pipeline | not started | |
| M1e Pen feel and latency numbers | not started | |
| M2a Read .xopp | not started | |
| M2b Write .xopp and round trip | not started | |
| M2c Document session and local library | not started | |
| M2d Draw text, images, formulas, paper | not started | |
| M3a PDF backgrounds | not started | |
| M3b PDF export, print, covers | not started | |
| M4a Eraser, squiggle, Pencil double-tap | not started | |
| M4b Toolbar, presets, prefs, keyboard | not started | |
| M4c Hold-to-snap and shapes | not started | |
| M4d Ruler | not started | |
| M4e Select | not started | |
| M4f Multi-finger commands, clipboard, images | not started | |
| M4g Text tool | not started | |
| M4h LaTeX | not started | |
| M4i Layers and page actions | not started | |
| M4j Page sidebar and paper templates | not started | |
| M5a Sync rules | not started | |
| M5b Supabase, sign-in, access | not started | |
| M5c Library screen | not started | |
| M5d Open, save, sync | not started | |
| M6a Speed and memory | not started | |
| M6b Look and small touches | not started | |
| M6c Release prep | not started | |
| M7 Optional extras | not started | Only if asked. |

## M0 — Scaffolding

Empty iPad app, XoppKit package (four libraries, four test targets), machine-safe scripts, 12 public fixtures copied. Not committed: the smoke UI test has not passed.

- `scripts/test.sh`: 4 tests, 0 failures (XoppCore, XoppRender, XoppLatex, XoppSync). Ran twice on macOS.
- `scripts/build-app.sh`: succeeded. Simulator binary at `Debug-iphonesimulator/Xournal.app` (arm64 + x86_64). Boots nothing.
- `scripts/uitest.sh`: not run. `df -g /System/Volumes/Data` shows 2 GB available (about 2.56 GiB). Section 7 forbids booting a simulator under 3 GB.
- iPad check: none

Gaps: SwiftMath is not linked yet (M4h adds it with the LaTeX renderer). `supabase-swift` is not linked yet (M5b adds it). `scripts/gen-goldens.sh` writes stroke and stabiliser vectors; `expected.xml` is still M2b. No development team, so the project uses an ad-hoc simulator identity (`CODE_SIGN_IDENTITY = -`).

## M1a — Core types and the stroke builder

Models, number formatting, stroke XML nodes, the stroke builder, the stabiliser, and undo for an inserted stroke. Pure Swift (Foundation only). `scripts/test.sh`: 35 tests, 0 failures (4 existing module smoke tests + 31 new). No simulator.

- Stroke builder: 13 tests, the cases in `ink/strokeInput.test.ts` (pressure, width jumps, dot, highlighter, fountain curve, ball pen, `sampleTime`, `formatXoppNumber`).
- Stabiliser: 11 tests, the cases in `ink/stabilizer.test.ts` except the scratch-out that calls `isSquiggle`.
- History: append a stroke after a text element, undo, redo; insert into a PDF page; create a layer on an empty page. The two eraser cases in `edit/history.test.ts` are not ported.
- Goldens: `scripts/gen-goldens.sh` runs `scripts/goldens/m1a.ts` with xournal-web's `tsx` and writes `Packages/XoppKit/Tests/Fixtures/goldens/m1a.json`. Vectors: a pressured stroke with width jumps, a dot, a zero-pressure tail, light and strong stabiliser runs with timestamps, and the six `formatXoppNumber` strings (0, −0, 1e-5, 12345678.9, 0.1+0.2, 595.275591). Swift matches the points within 1e-9 and the width strings exactly. A plain stroke node's attributes are `tool, color, width, capStyle`.

Not ported, on purpose:

- XML parser and serializer, `parseStroke`, and `scanDoubles` (M2a / M2b). Stroke tests check the node the parser would read instead of parsing it back.
- `eraseAt`, `insertElements`, `replaceElement` (need the eraser and element XML).
- The stabiliser test that needs `isSquiggle` (M4a).
- `documentFromPdf` is included early, built as nodes, because the history stroke case uses a PDF page. Plan section 4.3 lists it again under M3a for the PDF-page factory's lookup behaviour.

Behaviour that is not a straight copy of the web file:

- New documents use `creator="xournal-ios"` (plan 4.3). The web writes `xournal-web`.
- `applyEdit` / `revertEdit` bump `page.revision` (plan 4.2). The web's `applyEdit` does not.
- `formatXoppNumber` follows `format/numberFormat.ts`. Apple's `%e` prints `E`, so the exponent marker is rewritten to `e` before the same zero-stripping and two-digit padding. `String(format: "%.8g")` does not match those strings (`1e-05`, `12345679`, `595.27559`).
- Golden JSON lives in `Fixtures/goldens/`, which is the path this milestone was given. Plan section 3.5 says `Fixtures/vectors/`.

Review fixes, same milestone, still no simulator. `scripts/test.sh`: 43 tests, 0 failures.

- `formatXoppNumber` is one C `vsnprintf("%.8g")`. `110.222815` is `110.22281`, `100.015625` is `100.01562`, and `99999999.6` is `1e+08` (C wins the exact ties; the web goldens leave those out). The golden file now has 206 number cases, the node point text and `color`, a highlighter, a ball pen, a no-pressure stroke, light and strong finger stabiliser runs, and one pen run without times.
- `sampleTime` falls back to `ProcessInfo.processInfo.systemUptime` (milliseconds), the same clock as `UITouch.timestamp`. Non-finite samples are dropped before a width step can trap. A stroke's point box is computed once. History exposes `undoIsStructural` and `redoIsStructural`. A PDF page stores the size rounded to 5 decimal places, the same numbers written into the node.
