# Progress

One milestone per session. Update this file at the end of each milestone: what landed, test counts, and gaps.

| Milestone | Status | Notes |
| --- | --- | --- |
| M0 Scaffolding | blocked | Package tests and app build passed. UI smoke test not run: `df -g` shows 2 GB free. |
| M1a Core types and stroke builder | done | `scripts/test.sh`: 43 tests, 0 failures after the review fixes. Goldens in `Fixtures/goldens/m1a.json`. |
| M1b Stroke painter and wet-ink planner | done | `scripts/test.sh`: 68 tests, 0 failures after the review fixes. Reference PNG `Tests/XoppRenderTests/Reference/m1b-plain.png`. |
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
- `formatXoppNumber` was first ported from `format/numberFormat.ts`. The review fix below replaced that with one C `vsnprintf("%.8g")`, which is what Xournal++ writes.
- Golden JSON lives in `Fixtures/goldens/`, which is the path this milestone was given. Plan section 3.5 says `Fixtures/vectors/`.

Review fixes, same milestone, still no simulator. `scripts/test.sh`: 43 tests, 0 failures.

- `formatXoppNumber` is one C `vsnprintf("%.8g")`. `110.222815` is `110.22281`, `100.015625` is `100.01562`, and `99999999.6` is `1e+08` (C wins the exact ties; the web goldens leave those out). The golden file now has 206 number cases, the node point text and `color`, a highlighter, a ball pen, a no-pressure stroke, light and strong finger stabiliser runs, and one pen run without times.
- `sampleTime` falls back to `ProcessInfo.processInfo.systemUptime` (milliseconds), the same clock as `UITouch.timestamp`. Non-finite samples are dropped before a width step can trap. A stroke's point box is computed once. History exposes `undoIsStructural` and `redoIsStructural`. A PDF page stores the size rounded to 5 decimal places, the same numbers written into the node.

## M1b — Stroke painter and wet-ink planner

Core Graphics on macOS. `scripts/test.sh`: 66 tests, 0 failures (43 from M1a after the review fixes, 23 new). No simulator, no app build.

`StrokePainter.draw(_:in:)` is the one painter. `StrokeContour` is the Xournal++ outline. `WetInkPlanner` picks the dirty rectangle, the tail and any older run that crosses it. `WetInkRenderer` draws that plan. `TileGrid` is the 512 px tile maths. `canAppendStroke` is the "this stroke would be painted last" check.

Tolerances, any channel:

| Check | Threshold | Limit |
| --- | --- | --- |
| Incremental frames vs one draw of the same points, inside the stroke box | 12 | < 0.5% |
| Stroke drawn on top of a page vs drawn last in one pass | 0 | < 0.1% (measured 0) |
| Xournal++ 1.2.7, 72 dpi, whole 180×100 page (`m1b-plain.png`) | 8 | < 0.5% (measured about 0.28%) |
| Same reference | 16 | 0% |

Also: a 2 pt line at scale 2 is 4 px tall; yellow highlighter on rgb(128, 128, 128) is (128, 128, 68) ± 2; butt / square / round caps and a 6-on 3-off dash match the covered lengths within 2–8 px.

Deviations from the plan:

- The planner does not keep a `Stroke` that shares `draft.points`. A retained copy would duplicate the whole point list on the next sample. Predicted points are extended on a copy of the tail only.
- A wet highlighter is painted opaque, then multiplied at 0.47 once. Multiplying every partial frame darkens the joins, so the equality test uses that overlay composite. The view that applies the multiply is still M1d.
- Core Graphics' arc `clockwise` flag is inverted by the y-down flip, so canvas clockwise arcs pass `clockwise: false`.
- `WetInkPlanner.reset()` counts one full redraw. The 600-frame loop does not add another.
- Tiles are 512 px, from plan section 2.5. The web app has no tile module to port.
- The append test's "page" is white plus strokes. Paper, text and PDF painters are later milestones. The Xournal++ PNG is one synthetic page (pen, dashed butt, pressure outline, highlighter), not the public fixtures.

Review fixes, still no simulator. `scripts/test.sh`: 68 tests, 0 failures.

- A dash pattern that does not advance (`cust: 0 0`, a negative length, NaN) is painted solid. The contour walker no longer loops on a zero sum.
- `peekRegion` does not move `baked` or `stale`. `frame(predicted:mustCover:)` unions the draw rect before it chooses crossing runs. Two peeks and then one frame match one frame. `WetInkRenderer` also draws into a plain `CGContext`.
- A filled highlighter is an opaque transparency layer multiplied once, including in a PDF context. `formatXoppNumber` uses `vsnprintf_l` with a nil locale. `StrokeBounds.maxWidth` is the widest ink, for tile culling.

Open:

- Filled highlighter boxes are checked for the multiply colour, not against Xournal++.
- Public-fixture page compares wait until the parser and the other painters exist (M2d).
- No iPad check.
- Swift's Darwin overlay does not import `vsnprintf_l`, so the call is a `@_silgen_name` declaration of that C function. The locale argument is nil.
