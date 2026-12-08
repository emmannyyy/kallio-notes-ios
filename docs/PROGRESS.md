# Progress

One milestone per session. Update this file at the end of each milestone: what landed, test counts, and gaps.

| Milestone | Status | Notes |
| --- | --- | --- |
| M0 Scaffolding | done | Package tests and app build passed. `SmokeTests` passes on iPad Pro 11-inch (M5). |
| M1a Core types and stroke builder | done | `scripts/test.sh`: 43 tests, 0 failures after the review fixes. Goldens in `Fixtures/goldens/m1a.json`. |
| M1b Stroke painter and wet-ink planner | done | `scripts/test.sh`: 68 tests, 0 failures after the review fixes. Reference PNG `Tests/XoppRenderTests/Reference/m1b-plain.png`. |
| M1c Canvas shell | done | `scripts/test.sh`: 75 tests, 0 failures. `CanvasShellTests` passes. Review fixes: stale tile generation, page origins on device pixels, raster tokens already pruned. |
| M1d Wet ink and input pipeline | done | `scripts/test.sh`: 206 tests, 0 failures. `InkTests` passed on iPad Pro 11-inch (M5). Long-stroke wet draw p50 0.140 ms (simulator). |
| M1e Pen feel and latency numbers | done | `scripts/test.sh`: 222 tests, 0 failures after the review fixes. Full UI suite passed on iPad Pro 11-inch (M5), including the glide, strong-tail, and estimated-force replays. |
| M2a Read .xopp | done | `scripts/test.sh`: 87 tests, 0 failures. Release parse of a 20.7 MB document: 0.171 s. |
| M2b Write .xopp and round trip | done | `scripts/test.sh`: 108 tests, 0 failures. Release write of the 20.7 MB document: 0.123 s; second save reused 99 pages. Review fixes landed at the start of M3a (137 tests). |
| M2c Document session and local library | done | `scripts/test.sh`: 229 tests, 0 failures after the review fixes. UI suite passed on iPad Pro 11-inch (M5) after isolating `saveAndWait` to the main actor. |
| M2d Draw text, images, formulas, paper | done | `scripts/test.sh`: 131 tests, 0 failures. No simulator (disk). Review fixes landed at the start of M3b (156 tests). |
| M3a PDF backgrounds | done | `scripts/test.sh`: 147 tests, 0 failures. Scanned 20-page loop peak growth 1.9 MB. `PdfBackgroundTests` passes. Review fixes at the start of M5a: 169 tests. |
| M3b PDF export, print, covers | done | `scripts/test.sh`: 162 tests, 0 failures. Export vs direct render 0.000%. Scanned export 142,684 / 139,116 bytes (1.026×). `ExportPdfTests` passes. |
| M4a Eraser, squiggle, Pencil double-tap | done | `scripts/test.sh`: 316 tests, 0 failures. Full UI suite passed on iPad Pro 11-inch (M5), including the four eraser cases. |
| M4b Toolbar, presets, prefs, keyboard | done | Look pass plus the M4b review fixes. `scripts/test.sh`: 362 tests, 0 failures (suite includes later milestones). Toolbar screenshots in `docs/screenshots/` and `COMPARE.md`. |
| M4c Hold-to-snap and shapes | done | Hold 550 ms and the shapes tool. UI: 600 ms rest snaps to 73 points; 300 ms keeps the raw stroke; a rectangle drag is a 5-point closed stroke. |
| M4d Ruler | done | On-page ruler, body move, knob turn, edge lock. UI: a stroke 5 pt above the edge becomes a 2-point line; one 40 pt away stays freehand. |
| M4e Select | done | Rectangle and lasso, sprite drag, action bar. `SelectionTests` 3 passed on iPad Pro 11-inch (M5). |
| M4f Multi-finger commands, clipboard, images | done | Classifier tests passed. `TouchCommandUITests` 5 passed on iPad Pro 11-inch (M5). |
| M4g Text tool | done | Tap to place, tap to edit. `scripts/test.sh`: 369 tests, 0 failures. App build succeeded. UI test not run (disk 2 GB). Xournal++ ink origin matches within 1 px. |
| M4h LaTeX | done | SwiftMath 1.7.3. `LatexRendererTests` 4 passed. App build succeeded. UI test not run (disk). `xournalpp-check.sh` opened a saved `x^{2}`. |
| M4i Layers and page actions | done | Layer panel and the File menu page actions. `LayerPageTests` 2 passed on iPad Pro 11-inch (M5). |
| M4j Page sidebar and paper templates | done | Thumbnails, reorder, templates. `PageSidebarTests` 2 passed. `movePages` / `deletePages` / template round-trip in `StructureTests`. |
| M5a Sync rules | done | `scripts/test.sh`: 206 tests, 0 failures (169 after the M3a review fixes, 37 new). No network. App build and `build-for-testing` succeeded. No UI test (no iPad check for this milestone). |
| M5b Supabase, sign-in, access | done | `scripts/test.sh`: 346 tests, 0 failures (330 after M4b, 16 new). App build succeeded with and without `Secrets.xcconfig`. Full UI suite on iPad Pro 11-inch (M5): 36 tests, 0 failures, including `AccessGateTests`. supabase-swift 2.55.7. |
| M5c Library screen | done | Signed-in library lists the cloud directory (preview store in UI tests) merged with local-only notebooks. `LibraryPreviewTests` 4 passed earlier on iPad Pro 11-inch (M5). `LibraryCloudTests` not run (disk 2 GB). |
| M5d Open, save, sync | done | `SyncControllerTests` 20 passed (relaunch updates the same row, unsent upload, deleted-elsewhere, pdf and page count). App build succeeded. UI tests not run (disk 2 GB). |
| M4 review (canvas, gestures, layers) | done | Items 8–14, 16, 17 and should-fix 29–37, plus `\dfrac` / `\overrightarrow`. `scripts/test.sh`: 385 tests, 0 failures. App build and `build-for-testing` succeeded. UI suite not run (disk 2 GB). |
| M6a Speed and memory | done | Release perf: 5,000-stroke tile 0.104 ms, formula+photo tile 2.546 ms (2 decodes), 300-page parse 0.001 s, eraser miss reads 0 points, 100-page save rewrites 1 page. `scripts/test.sh`: 391 tests, 0 failures. App build succeeded. `PerfUITests` not run (disk 2 GB). |
| M6b Look and small touches | done | App icon from the web mark, launch screen `#1f2430`, Settings, and a one-time gesture sheet. Empty library copy matches the web. `scripts/test.sh`: 385 tests, 0 failures. App build succeeded. `ChromeTests` not run: `/System/Volumes/Data` had 2 GB free. |
| M6c Release prep | done | Signing team comes from gitignored `Config/Signing.local.xcconfig` (team `VCHP3V7CQM`). Privacy manifest, photo usage strings, export compliance off, version 0.1.0 (1). `https://xournal.studyszn.com/?notebook=<id>` opens the notebook. `scripts/test.sh`: 385 tests, 0 failures. Simulator build succeeded. Archive did not sign: Apple PLA agreement, then no provisioning profile for `com.studyszn.xournal`. Not uploaded. |
| M7 Optional extras | in progress | Laser pointer (#5): `scripts/test.sh` 402 tests, 0 failures (+11 `LaserTests`). `LaserUITests` and toolbar layout checks passed on iPad Pro 11-inch (M5). |

## M4 review — canvas, gestures, layers

Layers, page actions and the sidebar wire on every notebook, not only the first after launch. Undo and redo clear the selection. A move, paste or duplicate repaints every affected tile; a single appended stroke still uses the fast path. The selection sprite is capped at 8 megapixels. A resting palm does not fail select, three small contacts do not undo inside the pen-quiet window or while the pen is down, and a three-finger hold does not restore a stale zoom. Inserted photos are drawn upright and capped at 2400 px on the long edge. `\dfrac`, `\tfrac` and `\overrightarrow` render through `\frac` and `\vec`.

`scripts/test.sh`: 385 tests, 0 failures. `scripts/build-app.sh` and `build-for-testing` succeeded. UI suite not run: internal disk had 2 GB free, under the 3 GB simulator line. Not run: `TextToolTests`, `LatexUITests`, `LayerPageTests` (second notebook), `SelectionTests` (move-undo and palm), `TouchCommandUITests` (palm swipe, hold zoom, oriented photo), and the rest of the suite.

iPad check: open a second notebook and add a layer; move a stroke, undo, and confirm the ink is only at the old position; rest a palm while selecting; slide three fingers just after the pen and confirm it does not undo; insert a portrait photo and confirm it is upright and not tens of megabytes.

## M0 — Scaffolding

Empty iPad app, XoppKit package (four libraries, four test targets), machine-safe scripts, 12 public fixtures copied. `SmokeTests` passed on 20 Nov 2026 (`scripts/uitest.sh`, iPad Pro 11-inch (M5)).

- `scripts/test.sh`: 4 tests, 0 failures (XoppCore, XoppRender, XoppLatex, XoppSync). Ran twice on macOS.
- `scripts/build-app.sh`: succeeded. Simulator binary at `Debug-iphonesimulator/Xournal.app` (arm64 + x86_64). Boots nothing.
- `scripts/uitest.sh`: `SmokeTests` passed on 20 Nov 2026.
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

## M1c — Canvas shell

Scrolling, zooming, tiled pages. The document is five A4 lined pages with three generated strokes each (`milestoneLinedDocument`). `scripts/test.sh`: 75 tests, 0 failures (68 from M1b after the review fixes, 7 new). `scripts/build-app.sh` succeeded. `CanvasShellTests` and `SmokeTests` passed on 20 Nov 2026.

- `ZoomMath` ports `minimumZoom` / `clampZoom` (max 8, about three page-widths, clamped 0.2…1) and the zoom-1 page stack (16 pt gap, centred). The page indicator is the page whose centre is nearest the viewport centre.
- `PageRenderer` draws plain/lined paper and strokes into a y-down bitmap. A tile drops a stroke unless its point box, grown by half `maxWidth` (× 1.42 for square caps) plus 1 px, meets the tile. The generated page rendered twice is identical. `TileGrid` caps columns and rows at the page and clips the edge tile.
- The raster queue sees only a `PageSnapshot` built on the main thread. One `BitmapContext` per tile, created and dropped on that queue. A result is dropped when the page revision or the tile scale no longer matches. Counters take a lock. Tile layers are plain `CALayer`s on whole device pixels, with implicit actions disabled. No `CATiledLayer`.
- `PageView.appendStroke` composites the old tile image plus the stroke when `canAppendStroke` allows it, and swaps the bitmaps inside one `CATransaction` with actions disabled.
- `xw-debug` publishes JSON (strokes per page, zoom, screen scale, tile scale, tile count, tile limit, counters, settled). The indicator reads `1 / 5`. Launch argument `-xwUITest` is recorded for later milestones; the canvas is the same either way.

Deviations:

- The 16 pt gap is in zoom-1 content points, so a pinch scales it. The web keeps the gap at 16 CSS pixels. `UIScrollView` scales one content view.
- Lined paper is the default ruling only (spacing 24, header 80, footer 60, margin 72). `config` and the other styles wait for M2d.
- The generated strokes are on the model. Their XML is still empty until M2b.
- `fullRepaints` stays 0. This shell paints previews and tiles, not a full-page bitmap onto the visible canvas, so scrolling inside mounted pages does not bump it.
- `project.yml` no longer sets `TEST_HOST` on the UI test bundle. Xcode 26 sets `USES_XCTRUNNER` and rejects the pair, so `build-for-testing` would not compile the tests.

Review fixes, applied with the first simulator run (20 Nov 2026). `scripts/test.sh` stayed at 206 tests, 0 failures. `CanvasShellTests` passes.

- A pinch keeps the previous scale as one stale tile generation and drops it once the tiles on screen have the new scale. Page origins snap to device pixels at settle and at fit width. The centring inset snaps to one screen pixel.
- Raster `tokens` were already removed on cancel (M3a). `running` now clears on the main-thread delivery, so a finished tile is not enqueued twice and discarded.
- Scroll frames that show the same pages, tile range and scale do not rebuild snapshots. Previews are requested ± 3 pages. Unmounted pages drop their preview image. The visible rect grows by one tile before it is clipped to the page. Edge tile pixels use `ceil`.
- `xw-debug` (UI-test launches only) publishes `imageScaleMin`, `imageScaleMax` and `tilesReady`. The UI test requires the pinch to change the zoom and the ready tiles to match that scale.

Simulator bugs found on that run:

- XCUITest's pinch updates the recognizer scale and then the scroll view puts `zoomScale` back. A second target on the pinch recognizer applies the scale when the scroll view did not. `scrollViewDidZoom` no longer writes `contentSize` or the centring inset while a pinch is active, which was what snapped the zoom back.
- Opening a document re-entered layout and restored a centre point below a short PDF, so "New from PDF" opened on the last page. The re-entrant layout is ignored, and a newly loaded document is pinned to the top.

`PdfBackgroundTests` does not require the indicator to read "1 / 3". The bundled PDF pages are 100, 140 and 160 pt. At fit width on a portrait 11-inch iPad the viewport is taller than the first page, so the page nearest the centre is page 2 when the offset is at the top. The test checks page count 3, fit zoom within 1 %, and `offsetY` at the top. That matches plan section 2.5 (nearest centre), which cannot show page 1 there without a negative offset.

No iPad check.

## M1d — Wet ink and the input pipeline

Pen and highlighter, committed without a blink. `scripts/test.sh`: 206 tests, 0 failures (unchanged; the new code is in the app). `scripts/build-app.sh` succeeded. On 20 Nov 2026, iPad Pro 11-inch (M5): `InkTests` passed, and `SmokeTests`, `CanvasShellTests`, `PdfBackgroundTests`, `ExportPdfTests` still passed.

- `WetInkView` sits above the scroll view, viewport-sized, at screen scale. `InkGeometry` maps page points with `pageView.frame`, `zoomScale` and `contentOffset` frozen at pen-down, so wet pixels use the same scale as the tiles (`zoom × screen scale`).
- `StrokeGestureRecognizer` reads `coalescedTouches` and `predictedTouches`. Sample times are `UITouch.timestamp × 1000` (uptime milliseconds, the `sampleTime` clock). Predicted samples stay out of the draft. Width is constant: pressure and the stabiliser are M1e. Points are clamped to the page where the stroke began.
- Pen-up is one disabled `CATransaction`: `insertStroke` (revision + 1) → `appendStroke` (clipped to the ink box, new revision stamped on every tile including ones the stroke missed) → clear the overlay → `sync(.settled)`. If append cannot update a tile, at most four crossed tiles are painted on the main thread and the overlay stays until they land.
- `sync` returns immediately while the pen is down. Pan and pinch are disabled for that stroke. Pencil touches are not scroll touches. A finger scrolls unless "Finger draws" is on.
- The mini toolbar is pen, highlighter, fine/medium/thick, four colours, undo and redo. `canUndo` / `canRedo` update the buttons only when the value flips.
- Replays in `App/Debug/Replays/`: `handwriting`, `long-stroke` (1000 points), `shading` (1500, back and forth), plus `twenty` and `highlighter` for the tests. `-xwReplay <name>` then the Replay button feeds `InkInputPipeline`.

`InkTests` counters:

| Check | Result |
| --- | --- |
| Finger draws on, one drag | strokes 0 → 1; undo → 0; redo → 1 (`-xwBlank`) |
| Long stroke | `wetFullRedraws` 1, `wetTailDraws` 1000, `incrementalCommits` +1, `fullRepaints` +0, 8 tiles |
| 20 strokes | `incrementalCommits` +20, `tileRenders` +0 |
| Highlighter over the page's dark stroke, then a forced tile re-render | per-tile pixel hash unchanged |

Wet-draw CPU for those 1000 frames is in `docs/LATENCY.md`. Simulator, not a device.

Deviations:

- `-xwUITest` does not turn "Finger draws" on. The existing scroll and pinch tests use that flag. The ink test taps the Finger draws button (`-xwFingerDraws` does the same). Plan section 3.5 said the flag itself enables finger drawing.
- Palm-size and pen-quiet rejection are still M1e. This milestone only keeps the page still while a stroke is down, and keeps pencil touches off the scroll recognisers.
- `shading.json` is in the app bundle and was not played in the UI suite.
- A wet highlighter is opaque in the overlay; the view multiplies once at opacity 0.47. The hash test compares the appended tile with a full re-render, not the wet frame with the committed stroke.

iPad check: not run.

## M1e — Pen feel and latency numbers

Pressure, the stabiliser, palm rejection, hover, and the latency HUD, plus the M1d review fixes. `scripts/test.sh`: 215 tests, 0 failures (206 from M5a, 9 new palm-guard rows). `scripts/build-app.sh` succeeded. On 20 Nov 2026 the full UI suite passed on iPad Pro 11-inch (M5): `SmokeTests`, `CanvasShellTests`, `ExportPdfTests`, `PdfBackgroundTests`, and `InkTests` (finger draw, scrolled draw on page 3, long stroke, twenty strokes, highlighter, shading, fountain widths, ball pen, palm rollback, pen-seen pan, stabiliser relaunch, undo-then-short-stroke).

- A stroke's position is read in the wet view, so a scrolled page is not shifted by `contentOffset` twice. The wet backing store stays; a commit clears only the ink's box. Tiles are stamped only from the revision they actually show. Undo and redo do nothing while the pen is down. A flick or a zoom bounce is stopped before the pen-down anchor. Held ink is parked on a sibling layer if a second stroke starts, and dropped if the page moves or a second passes. The pinch tracker is attached only for `-xwUITest`.
- Fountain pressure is `force / maximumPossibleForce`, then the web curve. Ball pen saves one width. The stabiliser is read at pen-down. Predicted samples go through a copy of it, after the real pen position. Estimated force rewrites only the unbaked tail.
- Palm rules are the `ui/palm.ts` table (`PalmGuardTests`). A finger gesture that looks like a palm is rolled back when the pen lands. Hover is its own layer and does not quiet the palm guard. The HUD shows touch age, coalesced count, delivery interval, `display()` time, commit time, Low Power Mode, and the screen's maximum frame rate.
- `display()` on the long-stroke replay: mean 0.171 ms, p50 0.164 ms, p95 0.287 ms, max 5.741 ms (1001 frames). Shading: mean 0.261 ms, p50 0.257 ms, p95 0.473 ms, max 4.781 ms (1501 frames). Both p95s are under the 1.5 ms line, so the overlay stays one layer. Numbers are in `docs/LATENCY.md`. The camera rows are empty until the owner's iPad session.
- `scripts/build-device.sh` builds Debug for a generic iPad and installs with `devicectl` when one is connected. The device SDK compile succeeds with signing turned off. The signed build stops before compile: Xcode reports "PLA Update available" (agree to the latest Program License Agreement) and no provisioning profile for `com.studyszn.xournal`. Team `VCHP3V7CQM`, automatic signing. Simulator builds stay ad-hoc.

Deviations:

- This SDK's `CATransaction` has no `addCommitHandler`. The HUD uses the transaction completion block, which runs when the group commits and, with no animation, after `display()`.
- UI-test launches ignore saved Finger draws, pen type, and stabiliser unless `-xwKeepPrefs`. The relaunch test sets that flag. A normal launch still takes Finger draws from `UIPencilInteraction.prefersPencilOnlyDrawing` until the user changes it.
- Tile bitmaps stay RGBA. Whether they are converted at commit is a device check ("Color Copied Images"), not a change made here.
- The camera test and the HUD's on-device percentiles were not measured. No iPad was connected.

iPad check, in this order: draw at the top of page 1, then after scrolling to page 3; pinch with the tracker off; flick, then pen down while the page glides; underline across the page, undo, write at once; Time Profiler on a 20-second scribble and on small handwriting; highlighter over dark ink, wet and committed; camera test against GoodNotes and xournal-web, three apps, numbers into `docs/LATENCY.md`. On the same session: light, medium, and heavy pressure with the fountain pen; ball pen even; Light stabiliser; palm down then write; a finger scroll right after hovering the pen.

### M1e review fixes (before the first iPad session)

`scripts/test.sh`: 222 tests, 0 failures. `scripts/build-app.sh` succeeded. On 20 Nov 2026 the full UI suite passed on iPad Pro 11-inch (M5): `SmokeTests`, `CanvasShellTests`, `InkTests` (including estimated-force, strong-tail, and glide), `ExportPdfTests`, `PdfBackgroundTests`, `LibraryTests`. The first estimate-force run failed only its counter threshold (the saved widths were already the corrected forces, and points had run off the page). The replay step was shortened so every sample stays on the page, and that test passed on the rerun (9.5 s).

- Estimated force is matched by `estimationUpdateIndex`. A correction rewrites the stored points even after they are baked, and the wet range is marked stale. Slots are freed when the force update is final, and a full map overwrites the oldest slot. A sample that stored no point does not rewrite the next sample's point. A zero-force sample that is still an estimate keeps its position (`fountainMin`, then the real force). The HUD and `xw-debug` count remembered, received, and applied.
- Finger draws follows the saved `penSeen`: off once a Pencil has been seen, unless the user turned it on. The first Pencil stroke turns it off after pen-up when the user has not chosen. A Pencil takes the stroke away from a finger. Finger strokes go through `rejectTouch`. A finger stays at `.possible` until it moves 8 pt or 150 ms, so a second finger can still pinch.
- Predicted samples are drawn raw after `stab.raw`. `Stabilizer.copy()` is gone. The strong-tail replay reported `wetTailReversals` 0.
- `palmTouches` and `PalmTouchWatch` are gone. Pan and pinch stay disabled for the stroke, which is what drops a palm that was already down.
- `stopMotion` reports settled when it stops a glide, and pen-down syncs before the anchor is frozen. A stroke that finds no tiles does not clear the overlay until a settled sync paints them. The glide UI test flicked a PDF, replayed during the motion, and saw strokes +1 with a changed tile hash and `settled` true.

Still open, on purpose:

- The last coalesced samples are stored with `recordEstimate: false`, and the map is cleared at pen-up, so the last few points can keep an estimated width. The last point is `NO_PRESSURE` anyway.
- The latency HUD is hidden until Opts → Latency HUD. It arms one commit block per turn. Commit p50/p95 can include an in-flight animation (see `docs/LATENCY.md`).
- Hover already limited `allowedTouchTypes` to the Pencil. `updateCentering()` no longer runs during a pinch.

### Owner iPad session

1. Opts → Latency HUD. Interval about 8.3 ms, coalesced about 2, display p95 under 1.5 ms. Estimates received close to remembered. `pinchTrackerApplies` 0.
2. Draw on page 1, then page 3. Flick a PDF and put the pen down while it glides: the stroke stays.
3. Rest the palm, write, lift the pen with the palm still down, then slide the palm: the page must not move. One finger scrolls after 300 ms.
4. Fountain pen: light, hard, dots, fast starts. Compare a saved stroke with xournal-web on the same iPad.
5. Stabiliser Strong: the wet line must not hook back at the nib.
6. Pinch below fit width (focal point), pinch into the bounce, hover ring. If the ring never shows, the hover recogniser's pencil-only filter is the first thing to remove.
7. Kill the app just after a stroke. Reopen: lose at most the last 2 s, not 25 s.
8. If strokes start short, log the first five forces. If a palm still draws, log `majorRadius`.

## M2a — Read `.xopp`

Byte parser, gzip, number scan, and the model reader. `scripts/test.sh`: 87 tests, 0 failures (75 from M1c, 12 new). No simulator, no app build. Release check of the one perf test: `scripts/test.sh -c release --filter ParsePerfTests` passed.

- All 12 public fixtures parse. Page, layer, element-kind, and background counts match `Fixtures/goldens/m2a.json`, and so does the model signature (tree, including whitespace, comments, preview bytes, and image payloads). The golden file is produced by `scripts/goldens/m2a.ts` through xournal-web's parser. Nothing was written into xournal-web.
- Parsing cases from `format/roundtrip.test.ts` and `format/elementXml.test.ts`: fileversion 5, `pageno="2ll"`, pressure widths, custom dashes, `hi &amp; bye`, unknown `<foo>` kept with its comment, text `x`/`y`, rotated matrix text, teximage `&#10;` and legacy frame, pasted image bytes. `<timestamp>` stays in the tree and is not an element.
- `scanDoubles` / `parseIntLoose` / `parseDoubleLoose` and the named and hex colours. Unclosed tags, comments, CDATA, processing instructions, and a bad gzip each throw `XoppFormatError` with a specific message. Plain XML is not inflated.
- Image and teximage payloads stay a byte range on the source buffer until something reads `.text`. The 5 MB perf payload is still a range after `readXopp`. Stroke coordinates are scanned from that range, so they are not copied into a `String` either.
- Perf, release, 20,663,166 bytes (100 pages × 500 strokes + a 5 MB image of `A`s, built in memory): **0.171 s**. The debug suite allows 45 s for the same test (measured 2.282 s) so `scripts/test.sh` stays green.

Not ported, on purpose:

- Serialising, and the "parse the saved file again" half of `roundtrip.test.ts`. That is M2b.
- The write assertions in `elementXml.test.ts` (attribute order, `&#10;` inside a saved attribute, `resizeImage`). The parse-back values are covered by parsing the XML those writers emit.

Deviation: an element or attribute name ends on a byte ≤ 32, `/`, or `>`. JavaScript's `\s` also treats a few Unicode spaces (for example U+00A0) as ending a name. None of the fixtures use those. Numbers go through C `strtod_l` with a nil locale; every fixture signature matched the web's `Number` scan.

Review fixes, applied at the start of M2d. `scripts/test.sh`: 118 tests, 0 failures (108 from M2b, 10 new).

- `XmlText.text` no longer caches a source range, and `withSourceBytes` reads the file bytes without mutating the node. `PayloadRef.decodedData()` base64-decodes that range (whitespace skipped) and does not keep the base64 `String`. The writer clones payload nodes and never reads `.text` on a range.
- A text range records `needsEscape` (CDATA, or `&` or `>` in the bytes). Clean ranges are copied; the rest are decoded and escaped the way the web does (`a &amp; b`, `&gt;`).
- A bad character reference (`&#xD800;`, a value past U+10FFFF, an over-long number, `&#X41;`, a fullwidth digit) stays in the text. Hex digits are ASCII, and only a lowercase `&#x` is a hex reference.
- Nesting past 200 elements throws `XML nesting is too deep`, in the parser and in `textContent`.
- Gunzip reserves the ISIZE trailer (last 4 bytes, little-endian, capped at 64 MB) and rejects bytes after the gzip member.
- `scanDoubles` calls Darwin `strtod_l` (`import _xlocale_stdlib_h`) with a nil locale.
- A file whose first non-space byte is not `<` throws `not a Xournal++ file`.
- New tests: truncated gzip (mid-stream and inside the trailer), trailing garbage, a gzipped document whose payload is 5 MB of random base64 (debug parse 0.062 s, gzip 3,787,604 bytes), and one synthetic file (single quotes, CRLF, `&#x41;` / `&gt;`, multibyte text, a `<preview>`, an old `pressures` stroke, an unknown element).

## M2b — Write `.xopp`, round trip, edits in the tree

Serializer, element nodes, page-level save cache, gzip, and the rest of the element edits. `scripts/test.sh`: 108 tests, 0 failures (87 from M2a, 21 new). No simulator, no app build. Release check: `scripts/test.sh -c release --filter WritePerfTests`.

- All 12 public fixtures: serialised XML equals `Fixtures/goldens/expected/<id>.xml` (the web's `serializeXml`) byte for byte. `gunzip(gzip(xml))` is that XML. Parse → write → parse keeps the model signature. Goldens come from `scripts/goldens/m2b.ts`. Nothing was written into xournal-web.
- A stroke inserted at content index 1, with a `<timestamp>` between the neighbours, lands at child index 5, the same index the web's splice uses. `insertElements` and `replaceElement` match the web documents in `Fixtures/goldens/edits/`. Attribute order for text, link, image, and teximage matches `elementXml.test.ts`, including `&#10;` inside a teximage `text` attribute.
- Appending a stroke, saving, undoing, and saving again restores the pre-edit XML byte for byte on every fixture. Image and teximage payloads are still source ranges after that save.
- Perf, release, same 20,663,166 byte document as M2a: **0.123 s** to write (gzip 94,256 bytes). The 5 MB image is still a byte range afterwards. The next save, after one stroke on the last page, wrote **1** page and reused **99** (`0.047 s`, which still gzips the whole buffer). Debug allows 60 s (measured 1.629 s).

Xournal++ check (`scripts/xournalpp-check.sh`, one file at a time, output in `.diff/`):

- `.diff/m2b-strokes.xopp` → `.diff/m2b-strokes.png` ("Image file successfully created").
- `.diff/m2b-image-fileversion-4.xopp` → `.diff/m2b-image-fileversion-4.png`.
- `.diff/m2b-text-fileversion-5.xopp` aborted. The installed app is the 1.2 parser: it requires `x` and `y` on `<text>` and traps when they are absent. That fixture is `creator="xournalpp 1.3.7+dev"` `fileversion="5"` and stores text as `matrix` only. Our XML for it is byte-equal to the web reserialization, so the trap is the desktop version, not a writer difference.

Not ported, on purpose:

- `eraseAt` and the two eraser history cases (M4a).
- `resizeImage` (M4e). A rebuilt image frame is checked by constructing the box.
- Add-layer / insert-page from `edit/structure.ts` (M4i). The M1a case that creates a layer on an empty PDF page is unchanged.

Deviations:

- No byte differences against the web serializer on the 12 fixtures.
- Gzip is zlib's default wrapper. It is not byte-identical to the web's fflate output. Inflating it returns the same XML.
- Replacing or deleting an element and undoing it follows the web splice: a trailing newline that sat after the element ends up before the restored node, so that undo is not the original pretty-printed bytes. The saved undo matches `replace-text-undo.xml` and `remove-text-undo.xml`. Appending does restore the original bytes.
- `imageToNode` shares one source-range payload instead of copying it into a `String`. The written bytes are the same.
- The page cache lives on `XoppDocument.saver`, keyed by the page object and `page.revision`.

## M2c — Document session and local library

Open, edit, autosave, and share notebooks on the device. `scripts/test.sh`: 219 tests, 0 failures (215 from M1e, 4 new). `scripts/build-app.sh` succeeded. On 20 Nov 2026 the full UI suite passed on iPad Pro 11-inch (M5): `SmokeTests`, `CanvasShellTests`, `InkTests`, `ExportPdfTests`, `PdfBackgroundTests`, and `LibraryTests`.

- Notebooks live in `Application Support/Notebooks/<id>/{doc.xopp, background.pdf, meta.json, thumb.png}`. A leftover `Xournal/current/` notebook is moved in on launch. Reads are plain `Data` loads. Writes go to a temp file in the same folder, then `FileManager.replaceItemAt`.
- `DocumentSession` keeps the model, the history, and the generation that is on disk. `saver.xml` runs on the main thread. Gzip and the write run on one queue. A save that is no longer the newest is dropped. Dirty clears only when the generation is still the one that was written. A file that failed to parse is never opened into a session, so nothing autosaves over it.
- Local autosave waits 2 s after the last edit (pen-up starts that wait) and also saves when the app backgrounds or the notebook closes. `SaveCadence` keeps the web's 25 s / 2 min pair for the cloud upload (M5d). `AutosaveScheduler` is still that clock; the session passes the local bounds. UI tests can still pass `-xwAutosaveMs`. The terminate test uses the real 2 s cadence.
- The home screen is a grid: New blank, New from PDF, Import, thumbnails, tap to open, Library to go back. "Open in" and drops copy the file in. A missing PDF background still shows "Pick its PDF". Opening shows "Opening…". `-xwUITest` without `-xwLibrary` still opens the canvas directly, so the earlier tests do not go through the grid. `-xwOpenLast` reopens the last notebook.
- M0 had already declared `com.studyszn.xopp`. The public `strokes` fixture is bundled as `doc.xopp` for the import test.

`LibraryTests`: a finger stroke is still there after leaving and reopening; the strokes fixture opens with 1 page and 12 strokes; Share's file matches the open model (`fileMatchesModel`); an edit, the autosave, then terminate and relaunch keeps the stroke.

Deviations:

- A 20-page notebook, one new stroke, page cache warm: the main-thread XML snapshot was **0.379 ms** (1 page written, 19 cache hits). Gzip and the file replace stay on the save queue.
- Covers are the first page without the PDF backdrop painted in. The strokes are there; a PDF page's thumbnail is the paper until the backdrop is passed in.
- The smoke test now taps New blank, then checks the page indicator, because a normal launch shows the library.

iPad check: AirDrop a `.xopp` from the Mac and open it in Xournal; edit; share it back; open that file in desktop Xournal++ and confirm the new strokes; kill the app mid-edit and reopen. Nothing should be missing except edits newer than the last local autosave (2 s after the last stroke, or sooner if the app was backgrounded or the notebook was closed).

### M2c review fixes

`scripts/test.sh`: 229 tests, 0 failures (222 before, 7 new in `LocalLayoutTests`). `scripts/build-app.sh` succeeded. The UI suite was not run with that commit: `df -g /System/Volumes/Data` showed 1 GB free, under the 3 GB line, so the simulator was not booted.

UI verification of `90c552b`, run on 20 Nov 2026 on iPad Pro 11-inch (M5). First full suite: `SmokeTests`, `CanvasShellTests`, `InkTests`, and `ExportPdfTests` passed. `LibraryTests` and `PdfBackgroundTests` crashed. `saveAndWait()` is async and was not isolated to the main actor, so Swift started it on the cooperative pool and the main-queue precondition trapped (`DocumentSession.swift` `dispatchPrecondition`). Leaving the editor, sharing, and `debug-draw` all go through that method. `@MainActor` on `saveAndWait` keeps the save state on the main thread. Re-run of `LibraryTests` and `PdfBackgroundTests` passed, including save-failure, in-editor New from PDF, and the share name. iOS 26 nests each alert action as a button inside a button with the same label, so the save-failure test taps `save-try-again` and `save-discard`.

- A failed save sets `lastError`, maps a full disk to "This iPad is out of storage.", and shows "Not saved – storage is full". Leaving, opening, or creating a notebook waits with `async`/`await` (no nested run loop). If that wait fails or times out, the open notebook stays and the alert offers Try again, Share a copy, and Discard changes. `-xwFailSaves` makes the write fail with `ENOSPC`.
- UI tests use `Application Support/UITest/Notebooks`. `-xwResetLibrary` deletes that folder only, and only in a debug build. The real `Notebooks` folder is not a reset target (`testResetDoesNotTouchTheRealNotebooksRoot`). `-xwUITest` does not migrate `Xournal/current/`.
- In-editor New from PDF goes through `AppModel`, which saves the open notebook first and passes the PDF handle into the new canvas before the pages load.
- `list()` keeps a folder that has `doc.xopp` when `meta.json` is missing or unreadable, and writes a rebuilt meta. Legacy migration writes meta before moving `doc.xopp` and can be run again.
- Share copies into `tmp/Share` under a sanitised title, never the live `doc.xopp`. A PDF-backed notebook shares that PDF under the name the file refers to. Export PDF is unchanged. The copy is removed when the sheet finishes and at launch.
- Covers render off the save queue, at most once a minute unless the editor is closing, at 240 pt times the screen scale. A new notebook with no `thumb.png` gets one when it opens.
- Import refuses a file over 250 MB, and a file that does not fit in the free space, with a message. A failed import removes the half-written notebook. An Inbox or tmp source is deleted after a successful import. Drops are read with `NSFileCoordinator`, and `.xopp` / PDF representations are copied inside the handler.
- New ids are lower-case UUIDs. An existing upper-case UUID folder is renamed, including on a case-insensitive volume. Notebooks live in `Notebooks/local/<id>/` until an account is signed in; `useAccount` switches the subtree. `meta.json` is schema 1, and every field after `id` decodes if present. `onLanded` is called with the bytes that were written. The save queue lives on `LocalDirectory`.

## M2d — Draw text, images, formulas, paper

Core Graphics on macOS. `scripts/test.sh`: 131 tests, 0 failures (118 after the M2a review fixes, 13 new). No simulator, no app build. The internal disk is still about 2 GB free.

`PageRenderer` paints the paper, then each visible layer in order. A hidden layer is left out of the snapshot, so it is not drawn. Text, images and formulas use the same y-down context as the strokes.

Mismatch against the fixture PNGs, any channel, threshold 8. The locked limit is the measured figure plus 0.5 percentage points.

| Fixture | Measured | Locked |
| --- | --- | --- |
| strokes (graph paper) | 0.845% | 1.35% |
| layers | 0.033% | 0.54% |
| text-fileversion-4 | 0.316% | 0.82% |
| image-fileversion-4 | 0.559% | 1.06% |
| latex-fileversion-4 | 1.760% | 2.26% |
| linebreaksLatex | 0.840% | 1.34% |
| pages p-1 … p-10 (worst is p-6, 1.305%) | 1.305% | 1.81% |

Text ink box, same threshold 24 against a paper-only render: `text-fileversion-4` matches the reference exactly (origin 131, 45). `layers` is 1 px lower (124 vs 123).

Paper styles have a structural check: lined ruling is 24 pt from the header at 80, the margin is pink and 72 pt in (or `width - 72` when `m1=-72`), graph columns are 14–15 px apart, dotted points sit on the 14 pt grid, staves start a new line every 5 px, isometric dots and the isometric grid are not the same picture.

Not compared, and why:

- `text-fileversion-5` has no reference PNG. The installed Xournal++ is 1.2 and traps on fileversion-5 text that has a matrix and no `x`/`y`, so a reference was not generated.
- `latex-fileversion-5` and `image-fileversion-5` have no reference PNG in the fixtures. They were not on the acceptance list.
- `links-fileversion-5/ref/p.png` is a solid white RGB image (no ink). The links are drawn; there is nothing in that PNG to match.
- `pages` p-11's reference is transparent except the green word "p11". The pixmap sidecar is not in that export. The page is still painted from `pages.xopp.bg_1.png`, and a corner of the render is the sidecar's orange.

Deviations:

- Sans, Liberation Sans, Nimbus Sans and system-ui open Helvetica. Serif and Times open Times New Roman. Bradley Hand stays Bradley Hand. Known families use the Pango ascender table (`ceil` of the em fraction); the first baseline is that ascent.
- A teximage whose bytes start with `%PDF` is rendered with `CGPDFDocument` at the crop box, 1 pt = 1 px. PNG and JPEG go through ImageIO. The decoded image is cached by the image node and the base64 string is not kept.
- The glyph draw flips locally in the y-down context so the letters stay upright, including under a text matrix.
- No iPad check.

M2d review fixes, applied at the start of M3b. `scripts/test.sh`: 156 tests, 0 failures (147 from M3a, 9 new). No simulator.

- The canvas keeps one `ImageCache` and the asset bag and passes both into every tile and preview. The cache is cleared when the document is replaced and on a memory warning. An entry holds the image box weakly and hits only while it is still that object. Hits move to the front of the LRU list. `decodes` is read under the lock.
- Photos are thumbnailed at 3072 px on the long side, with EXIF orientation applied. The matrix still uses the full rotated pixel size. Cost is `bytesPerRow × height`. The budget is 128 MB so two of those photos stay resident. A PDF formula stays a `CGPDFDocument` and is drawn as vectors into the exact crop-box rectangle (no 72 dpi bitmap, no size rounding). PNG payloads stay bitmaps.
- Paper config that would trap or hang (`r1=0`, `r1=1e-320`, `r1=0.01`, `bli=1e30`, `lw=1e308`) falls back to the filled page. Spacing under 0.25 pt or more than 20 000 lines is plain paper.
- Pixmap files go through `lookupAsset` (exact name, basename, attach sidecar) and the image cache. Fonts are cached by family, size and style, opened by PostScript name. Text layout is cached per text box. Host renders turn font smoothing off and allow subpixel positions so they match iPad. Unknown families use the same ceil-ascent and leading rule as the Pango table. Whitespace splitting uses one JavaScript `\s` predicate. A single source-range payload is base64-decoded without copying the bytes into a `String`. Gzip's reserve is also capped at `count × 1032`. Gunzip still rejects trailing bytes; Xournal++'s zlib does not. That difference was already true after M2a.

Compare is inside the reference ink box (pixels that differ from our paper by more than 96, so silver ruling is not the box) grown by 4 px. A blank page's ink mass is 0, so its coverage gap is 1 and the test fails. Locked mismatch is the measured figure plus 0.5 percentage points. Locked coverage is the measured ink-mass gap plus 0.05.

| Fixture | Ink-box mismatch | Locked | Ink-mass gap | Locked |
| --- | --- | --- | --- | --- |
| strokes | 1.033% | 1.54% | 3.1% | 9% |
| layers | 3.110% | 3.62% | 7.2% | 13% |
| text-fileversion-4 | 3.142% | 3.65% | 15.4% | 21% |
| image-fileversion-4 | 1.610% | 2.12% | 0.1% | 6% |
| latex-fileversion-4 | 15.441% | 15.95% | 36.4% | 42% |
| linebreaksLatex | 1.941% | 2.45% | 29.7% | 35% |
| pages p-1 … p-10 (worst mismatch p-8, worst gap p-6) | 30.529% | 31.03% | 15.1% | 21% |

Text, layers, latex and linebreaks: each element's ink box is within 1 px on all four edges. Darkness (ink mass) is at most 18.8% on text, 7.9% on layers, 36.4% on the latex fixtures. Locked at 42%, which a blank page fails. 216 dpi references were not regenerated: the internal disk is about 1 GB free and the installed Xournal++ is 1.2.

## M3a — PDF backgrounds

PDF pages under the ink, including a long file and a scanned one, inside the backdrop budget. `scripts/test.sh`: 147 tests, 0 failures (137 after the M2b review fixes, 10 new). `scripts/build-app.sh` succeeded. `xcodebuild build-for-testing` for `generic/platform=iOS Simulator` compiled `PdfBackgroundTests`. It was not run.

M2b review fixes, committed before this work. The page cache holds the `Page`, hits only when it is that object at the same revision, and drops pages that are no longer in the document. A debug build compares a hit with a fresh walk (`verifiesCache`; the perf test turns it off). `ensureTopLayer` calls `touch()`. `width`, `height`, and `background` change through `setSize` / `setBackground`, which bump the revision. `carryPdfFilename` copies the filename onto the new first PDF page and bumps that page. `xml()` reserves the last buffer size. Owned text appends each clean run in one call. `modelSignature` and `imageToNode` read source ranges without storing them back. Round-trip dumps run only when `XOPP_DUMP=1`. `Fixtures/**` is `-text` in `.gitattributes`.

Left for later, as the review scoped them: the document `generation` counter, the main-thread/gzip split, the extra web goldens, the M4a/M4i acceptance lines, and the fileversion-4 text-and-image Xournal++ dump.

- `PdfDocumentHandle` opens a file URL on a serial queue. Page size is the crop box, with width and height swapped at 90° and 270°. It reopens the file after every 40 renders (`reopenCount` was 1 after 40).
- `PdfBackdropRenderer` draws a whole page under the 8,000,000-pixel / 4096-side cap, and a region when the zoom is past that cap. A model page more than 0.5 pt off the PDF page stretches the backdrop instead. Draws sit in an autorelease pool.
- `PdfLookup` follows the web order: attach sidecar, exact name, basename; provided bytes win; a named PDF that is not in the bag is the missing name.
- `documentFromPdf` XML matches the web's `serializeXml` for four sizes and a filename with `&` and quotes, after `creator="xournal-ios"` is read as `xournal-web`.
- A 60-page PDF renders page 30 blue and page 1 red. A region render matches the crop of the full render (threshold 8, under 0.5%). A stroke drawn by `PageRenderer` sits on top of the backdrop.
- Scanned PDF: 20 pages, each one shared 2480×3508 JPEG. The loop's peak `task_info` `phys_footprint` growth was **1.9 MB** (limit 150 MB). The centre pixel is the scan colour, not white.
- The app stores backdrops in `BackdropStore` (96 MB, pinned while the page is mounted). Tiles and the 320 px preview both paint the PDF under the strokes. "New from PDF" and "Pick its PDF" copy the file, show "Preparing page i of n…", and build the document off the main thread. `-xwUITest` uses the bundled 3-page PDF instead of the system picker. `debug-draw` inserts a stroke on page 2, because the pen is still M1d, and the notebook is written under Application Support so `-xwOpenLast` can reopen it.

Deviations:

- Every crop box is read before the first paint. The web guesses the tail and fills sizes in later.
- The on-disk notebook is one `current/` folder. The library, autosave timer, and Files import are still M2c.
- Relaunch reads that folder. It does not yet open an arbitrary `.xopp` the user picked.

`PdfBackgroundTests` passed on 20 Nov 2026. No iPad check.

M3a review fixes, applied at the start of M5a. `scripts/test.sh`: 169 tests, 0 failures (162 from M3b, 7 new). `scripts/build-app.sh` succeeded. `PdfBackgroundTests` passed on 20 Nov 2026. On a portrait 11-inch iPad the fit-width viewport is taller than the first short page, so the indicator at the top is page 2. The test checks fit zoom and a top offset, not the literal label "1 / 3".

- PDF pages scale up. `getDrawingTransform` is taken at the page's own point size and the destination scale is applied afterwards. Corners land on the bitmap at scales 1, 2, 2.7 and 4, rotations 0/90/180/270, and a crop box offset at scale 3.
- Loading a document resets zoom to 1 and the content offset before the new frame is set. The UI test asserts fit zoom (viewport / 220 pt) within 1 % and a top offset after "New from PDF".
- Tile and preview ids include the backdrop generation. Attaching a PDF drops the white tiles and previews, and a late job whose generation no longer matches does not store its bitmap. The handle is passed into the raster job from the main thread.
- One backdrop bitmap per page. A smaller scale reuses a larger full-page image. Only pages that intersect the viewport are pinned, and the 96 MB budget drops the oldest unpinned page. Five scales of one pinned page stay one entry. Six 32 MB pages with two pinned stay at 96 MB with both pinned pages present.
- The scanned-page test builds 20 distinct JPEGs (2480×3508, quality 0.6), renders at `capBitmapScale(2.75, …)`, and samples `phys_footprint` every 2 ms. Peak growth **82.9 MB** (limit 150). Residual after the loop **2.3 MB** (limit 40). `reopenCount` **20**.
- A PDF that fails to open no longer hides a notebook that loaded. The copy goes to `incoming.pdf` off the main thread, the file is opened before it replaces `background.pdf`, and the picker asks the system for a local copy. A short PDF keeps the banner: "That PDF has N pages, this notebook needs M".
- Deep zoom draws one region (visible rect plus a tile of margin, clipped under the pixel cap) and tiles copy from it. A fast fling asks only for previews on PDF pages; tiles wait until the speed drops or the scroll ends.
- A normal launch restores `doc.xopp` when it exists. `-xwUITest` without `-xwOpenLast` does not. Raster tokens are removed when cancelled, so the map does not grow with every tile id. `verifiesCache` is off unless `scripts/test.sh` sets `XOPP_VERIFY_CACHE=1`. Backdrop bitmaps are opaque (`noneSkipLast`).

The 40-render reopen is unchanged for tiny pages. A page bitmap over 12 MB reopens the file from a fresh data provider immediately, which is why the 20-page scan reports `reopenCount` 20 and the residual stays near the start. An encrypted PDF that rejects an empty password is `PdfOpenError.locked`.

## M4 — Tools logic (eraser, shapes, ruler, select, pages)

Pure Swift. No app build and no simulator: the data volume is too full to boot one. `scripts/test.sh`: **316 tests, 0 failures** (229 existing, 87 new).

| Suite | Tests |
| --- | --- |
| EraseTests | 12 |
| SquiggleTests | 8 |
| RecognizerTests | 8 |
| ShapesTests | 12 |
| RulerTests | 5 |
| SelectionTests | 29 |
| StructureTests | 8 |
| M4GoldenTests | 4 |
| StabilizerTests | 13 (the scratch-out case is the new one) |

- Eraser: whole-stroke and standard split, with the same padding (round 0.4, butt 0.01, square 0.5) and closed-stroke distance 0.3. A miss uses the point box stored on the stroke and does not walk points. One eraser sample bumps the page revision and the document generation once per hit, so undo and redo stay in step. The two eraser history cases from M1a are in.
- Squiggle: "mmm", "www", and a zigzag underline stay ink. A strong stabiliser run of a scratch-out no longer reads as one.
- Recogniser and shapes: the six rough inputs (line, circle, ellipse, rectangle, triangle, an S that stays ink) match the web within 1e-9. Shapes are plain pen strokes.
- Ruler: centimetres, edge lock, and 15° snapping.
- Select: lasso and rectangle hits, move, delete, recolour, paste, duplicate, cross-page move, scale, and rotate. Scale ×2 doubles a stroke's box and widths and a text's size.
- Structure: add, rename, reorder, and delete layers; insert, duplicate, move, and delete pages. `undoIsStructural` is true for those steps. A layer splice bumps that page's revision. A page insert, delete, move, or duplicate bumps `structureGeneration` (and so do their undo and redo); the pages that only shifted index keep their revisions. `pushStructure`, undo, and redo bump `generation`.
- Goldens in `Fixtures/goldens/m4.json`, from `scripts/goldens/m4.ts`. Erase, add-layer, and insert-page XML match the web byte for byte. Moving an image matches the web once the kept `<attachment>` child is ignored; the path is still in the file.

Not built, on purpose: the eraser ring, Pencil double-tap, hold-to-snap and shape-tool controllers, the ruler view, the selection sprite and action bar, the layer panel, and page menus. `movePages`, `deletePages`, `duplicatePages`, and paper templates stay with M4j.

Deviations:

- A stroke's point box is computed in `Stroke.init`, not cached in a side table. The miss test counts point walks, which stay at 0, rather than proxying the point array.
- Rotated or non-uniform text writes `matrix` and also legacy `x`/`y` (and the unscaled `size`), so Xournal++ 1.2 can open the file. A plain scale and move is still the web's `x`/`y` form, with no `matrix`. Links stay matrix-only, matching the web.
- A rewritten image or teximage copies its `<attachment path>` child. The web writer still drops it. The golden compare is the web XML; the Swift file is that XML plus the attachment element.
- `Math.round` is `floor(x + 0.5)`, which is what JavaScript does for the angles these tools use.

### M4a — Eraser, squiggle, Pencil double-tap (UI)

`scripts/test.sh`: 316 tests, 0 failures. `scripts/build-app.sh` succeeded. On 20 Nov 2026 the full UI suite passed on iPad Pro 11-inch (M5): `SmokeTests` 1, `CanvasShellTests` 1, `InkTests` 14, `ExportPdfTests` 1, `PdfBackgroundTests` 1, `LibraryTests` 7, `EraserTests` 4. 29 tests, 0 failures.

- The mini toolbar has Eraser, Whole, and Split. Whole is `EraserMode.stroke` (the default). Split is `standard`. Sizes are the web's 2.83 / 8.5 / 12. The mode is `xournal-eraser-mode`. Squiggle-to-erase is on unless `xournal-squiggle` is `0`. UI-test launches ignore both saved values unless `-xwKeepPrefs`.
- The ring sits on the wet view. Its radius is the eraser half-size in page points times the zoom, with a 3 pt white halo and a 1.25 pt dark stroke, the same pair as `drawRing`. It follows the nib during a drag and a Pencil hover while the eraser is selected.
- One drag is one history step. `eraseAt` still applies each sample immediately. Tiles the removed or split strokes cross are rendered on the main thread, at most once per turn and once at pen-up. Every other tile is stamped to the new page revision, so the next sync does not repaint the page. `fullRepaints` is not incremented.
- A pen stroke that `isSquiggle` deletes the elements it crosses and is not inserted. The path is the raw pen samples when the stabiliser is on, otherwise the stored points, with the sample times. One undo restores every deleted element.
- Pencil double-tap reads `UIPencilInteraction.preferredTapAction`: switch to the eraser and back, switch to the previous tool, or show the colour palette / ink sizes. A Pencil Pro squeeze (`preferredSqueezeAction`, iOS 17.5) shows the Pen / Marker / Eraser palette, and does nothing when that setting is ignore.

`EraserTests`: a stroke then an eraser pass through its middle in standard mode leaves 2 strokes, and one undo leaves 1. Whole-stroke leaves 0, and one undo leaves 1. A squiggle over two strokes leaves 0, the squiggle is not kept, and one undo leaves 2. An eraser drag through 16 short strokes in one band adds at most 8 `tileRenders`, fewer than the page's tile count, and `fullRepaints` does not change. One undo restores all 16.

Deviations:

- The ring is a shape layer on the wet view, not a paint on each page overlay. The radius and the two strokes match the web.
- `runSystemShortcut` is left alone. There is no API here to run the user's chosen shortcut.
- Generated eraser and squiggle replays are code (`erase-split`, `erase-squiggle`, `erase-dense`). `StrokeReplay.load` uses that code when there is no JSON file.

iPad check: the ring follows the nib and appears on Pencil hover; erasing a dense page stays smooth; a scratch-out removes a word and "mmm" stays ink; double-tap switches to the eraser and back, matching Settings → Apple Pencil.

### M4 review fixes

`scripts/test.sh`: 326 tests, 0 failures (316 before, 10 new). Release `HitPerfTests`: a 360-point lasso over 5,000 strokes passed in 0.002 s (limit 20 ms).

- Lasso and rectangle hits reject a stroke whose box misses, and `strokeHalfWidth` reads `bounds.maxWidth`. A miss over 2,000 strokes walks 0 points.
- `structureGeneration` rises on page insert, delete, move, and duplicate, and on their undo and redo. The pages that only changed index keep their revisions. Tile, preview, and frame keys include it. A structural undo drops those caches and lays the pages out again.
- Xournal++ 1.2 aborted on a matrix-only image (`Attribute "left" could not be parsed as double`, exit 133). The same image with the rotated bounding box plus `matrix` exported a PNG. Unrotated images stay byte-equal to the web.
- Selection replaces are one pass over the layer. `rotateSelection` exists. Duplicate indexes apply once. `erasePointWalks` is debug-only. Hiding a layer touches the page and does not bump `generation`. Non-finite degrees and fill do not trap. Eraser goldens add a closed loop, butt and square caps, a one-point stroke, and 200 seeded passes over 30 strokes.

## M4b — Toolbar, presets, prefs, keyboard

`scripts/test.sh`: 330 tests, 0 failures (326 after the M4 review fixes, 4 new in `PrefsTests`). On 20 Nov 2026 the full UI suite on iPad Pro 11-inch (M5) ran 34 tests: 33 passed, and `testPresetColourAndSizeSurviveRelaunch` failed because a previous test had left Hide toolbar on and the relaunch used `-xwKeepPrefs`. A UI-test launch that does not pass `-xwKeepPrefs` now clears that pref. `scripts/uitest.sh -only-testing:XournalUITests/ToolbarTests` then passed 5/5, including the preset relaunch, the stable page while switching tools, hide-toolbar across relaunch, and portrait controls that do not overlap.

- The bar is one fixed row (56 pt). Documents, File, pen, highlighter, eraser, shapes, text, select, ruler, undo, redo, page jump, zoom, and hide stay the same size when the tool changes. Favourites (three colours and three sizes) sit in the row from 1024 pt wide; narrower, they open under Pen. The eraser's Whole / Split pill floats and does not resize the bar.
- Presets persist as `xournal-pen-presets` / `xournal-highlighter-presets`, the same JSON as the web. Colour slot 2 set to red and size slot 2 set to 1.4 survive a relaunch; the next stroke is `#ff0000ff` at width 1.4.
- File is the existing `tool-options` menu: Export PDF, Share, Print, Documents, Hide toolbar, pen type, stabiliser, Finger draws, and the latency HUD. P/H/E/S/V/T/A and ⌘Z / ⇧⌘Z are key commands and do nothing while a text field is editing.
- Select, text, shapes, and the ruler toggle are present and do not draw yet. Screenshots: `docs/screenshots/toolbar-landscape.png`, `docs/screenshots/toolbar-portrait.png`.

Deviations:

- Icons are SF Symbols at 22 pt, not the web SVG paths.
- The 744 pt iPad mini was not booted. Portrait overlap was checked on the 11-inch (834 pt). The same fixed slots still clear one another at 744 pt.
- XCUIScreen wrote the landscape shot sideways. It was rotated so the toolbar is along the top.
- The debug buttons (New from PDF, Finger draws, Export PDF, Print, Share) stay on screen for the older UI tests. They are hidden for the screenshot launch.

iPad check: every button is easy to hit in landscape and portrait; long-press a preset opens its editor; with a keyboard, P/H/E/S/T/A and ⌘Z work and do nothing while the page-jump field is editing.

## M5a — Sync rules

Cloud save rules, the offline queue, the autosave clock, and the library rules. Pure Swift. No network and no `supabase-swift`. `scripts/test.sh`: 206 tests, 0 failures (169 after the M3a review fixes, 37 new). `scripts/build-app.sh` succeeded. `xcodebuild build-for-testing` compiled. There is no UI test for this milestone.

- `XoppSync` ports `types`, `paths`, `sync`, `queue`, `scheduler`, `libraryPatch`, `savedAgo`, and `library/logic`. `InMemoryStore` is the test double and implements `NotebookDirectory`.
- XCTest covers `sync.test.ts`, `libraryPatch.test.ts`, `savedAgo.test.ts`, `library/logic.test.ts`, `scheduler.test.ts`, and the non-browser half of `saveSnapshot.test.ts`: the queued `.xopp` is the exact `Data` that was encoded, a stroke added after that capture is not in the uploaded bytes, and a decode of those bytes has the page sizes that were written.
- A document `generation` counter increments on each edit, undo, and redo, and on `pushStructure` (that method now takes the document). `SaveSequencer` gives each capture a sequence number and drops one that finishes after a newer sequence has landed. Gzip bytes are not compared across clients.
- Autosave timing matches the web tunables: 25 s after the last edit, and at most 2 minutes from the first unsaved edit. The 10-minute backup described in the plan is the M5d wiring, not this clock.

The browser half of `saveSnapshot.test.ts` (waiting on pdf.js page sizing) is not ported. A later queued save with a nil folder keeps the previous folder. `pushStructure` callers must pass the document.

## M3b — PDF export, print, covers

A flattened PDF and a page thumbnail. `scripts/test.sh`: 162 tests, 0 failures (156 after the M2d review fixes, 6 new). `scripts/build-app.sh` succeeded. `ExportPdfTests` passed on 20 Nov 2026.

- `PdfExporter` writes a `CGContext` PDF. Each page flips to y-down, draws the source PDF page as vectors (or the paper, or the pixmap), then the visible layers through `StrokePainter`, `TextPainter` and `ImagePainter`. Hidden layers are absent from the snapshot. Text is `CTLineDraw`, so PDFKit reads it back. Highlighter ink is multiply.
- A plain page exported and rasterised at 72 dpi matches `PageRenderer` at **0.000%** (limit 1%). "Hello ticks" under a yellow highlighter is still the string `Hello`, and the file contains `Multiply`.
- Scanned export: the M3a construction (one shared 2480×3508 JPEG) on **2 pages**. Source 139,116 bytes, export 142,684 bytes, ratio **1.026** (limit 1.5). Two pages rather than twenty, so the test does not decode twenty full rasters.
- `Thumbnailer` writes a PNG at a requested width. A 200×100 page at width 40 is 40×20.
- The editor has Export PDF and Print. Both show "Preparing PDF…" and build the file off the main thread. Export presents the share sheet from the PDF bytes in memory. Print uses `UIPrintInteractionController`.

`ExportPdfTests` passed on 20 Nov 2026. No iPad check.

## M5b — Supabase client, sign-in, access gate

Google sign-in and the access check, with the local library still usable. `scripts/test.sh`: 346 tests, 0 failures (16 new: row mapping and the access state machine). `scripts/build-app.sh` succeeded with `Config/Secrets.xcconfig` and again with that file moved aside. On 20 Nov 2026 the full UI suite passed on iPad Pro 11-inch (M5): 36 tests, 0 failures, including both `AccessGateTests`. No sign-in was started. supabase-swift **2.55.7** (app target only).

- `SupabaseClientProvider` reads `SupabaseHost` / `SupabaseAnonKey`. Empty, unresolved `$(…)`, or placeholder values leave the client nil. The session is stored in the keychain by the SDK (PKCE, `xournal://auth-callback`).
- Access states match `useAccess.ts`: no session → local; role string → member; null or empty → denied; RPC error → unavailable. Airplane mode is `unavailable` and stays on the local library. It does not show "Checking access…". A re-check for the same account (path change, token refresh, scene active) keeps member, denied, or unavailable on screen. A stored session calls `LocalStore.useAccount` with the lower-case user id, including when the role check cannot run. The editor is saved and closed before that switch, and an open notebook's writes stay on the directory pinned at open. Sign-out is local to this iPad. No sign-in has been run.
- `SupabaseStore` implements `NotebookDirectory`: the same selects, inserts, versioned updates, folder writes, storage list/remove, and signed URLs as `supabaseStore.ts`. Upload and download go to the storage object URL with `x-upsert` and report byte counts. UI-test launches (`-xwUITest`) do not create a client, so they never call Supabase. `-xwUnconfigured` is the no-secrets landing.
- Denied accounts see the not-authorised screen with Sign out. Signed-out and configured launches show "Sign in with Google" and "Open a file".

Deviations:

- `unavailable` keeps the local library (with the message and Retry) instead of the web's full-screen gate. That is the airplane-mode rule.
- The no-secrets UI case is the `-xwUnconfigured` launch. The binary built for UI tests includes secrets, so the sign-in button can be asserted in the same run. The compile without `Secrets.xcconfig` is a separate `scripts/build-app.sh`.
- supabase-swift 2.55.7 does not report upload progress. Upload and download use `URLSession` against the storage object URL (the same raw body the web client sends) so byte counts are real.
- `xournal://` URLs are ignored by import. The auth callback is consumed by `ASWebAuthenticationSession`. Notebook deep links stay with M5d.
- `getVersion` was added to `NotebookDirectory`. It is the web's stale-tab read.

Owner step before the iPad check: add `xournal://auth-callback` to the Supabase Auth redirect allow-list. Do not change any other Auth setting.

iPad check: Google sign-in returns to the app; an approved account lands in the library and notebooks are stored under that user id; an unapproved account sees the not-authorised screen with Sign out; airplane mode at launch shows the local library, not "Checking access…".

## M5d — Open, save and sync

Cloud autosave for an open notebook. `SyncControllerTests`: 12 passed (cadence, background, leave, offline collapse, conflict copy, landed bytes, local-until-save, 2 GB eviction, deep link, pending record, title node). `scripts/build-app.sh` succeeded. No UI test in this commit: the preview library screen is M5c.

- The clock is the web's `SaveCadence` (25 s after the last edit, at most 2 min), not the plan's "10 min" sentence. Local autosave stays at 2 s.
- The upload is the `Data` from `onLanded`. The generation is read before those bytes are taken. An edit during that capture stays unsaved.
- Offline edits collapse to one queue item and keep the original base version. A server that moved on inserts "Title (copy)" and does not change the original row.
- `NWPathMonitor` drains the queue on reconnect. Leaving the editor and backgrounding both flush. The cloud store is called on `xournal.cloud-sync`, not the main thread.
- `xournal://notebook/<uuid>` opens that notebook. `xournal://auth-callback` is still left to the sign-in sheet.

Deviation: the plan's acceptance says "edit → 10 min → one save". The web and `SaveCadence` are 25 s / 2 min, so the test advances 25 s.

Review fixes (20 Nov 2026): a successful save writes `cloudId`, `baseVersion` and `cloudPdfPath` back to `meta.json`, so the next session updates that row. `unsent` on `meta.json` is set on the first edit and cleared when the upload lands; launch and reconnect upload every closed notebook that still has it. `pageCount` and the background PDF go up with the save. A row deleted on another device is inserted once and the link moves to that new id. Covers upload only for a linked notebook, after the file is written. The library lists Supabase (or the preview directory) and downloads a missing notebook through `NotebookDownloader` (2 GB cap skips local-only and unsent notebooks). Account switch bumps `libraryEpoch` and clears the browse state. Delete forever asks first. A failed save retries once with `backoffDelay`. Upload object names can carry an 8-hex suffix. `scripts/build-app.sh` succeeded. `scripts/test.sh` ran 385 tests with 1 failure in the other lane's uncommitted `TouchCommandTests.testSlidingPalmDoesNotCommand`; `SyncControllerTests` 20 and `LibraryLogicTests` 10 passed. UI tests were not run: `/System/Volumes/Data` had 2 GB free.

## M5c — Library screen

The library replaces the plain grid: sidebar (Documents, Recents, Favourites, folder tree, Trash), breadcrumb, search, grid/list (remembered in `xournal-library-view`), New folder, move dialog, star, trash/restore, and a "not in cloud" badge on local-only notebooks. Colours follow `library.css` (light and dark). `-xwLibraryPreview 1` seeds the same notebooks as the web's `?library=preview` onto the UI-test disk. `LibraryPreviewTests` ports the grid/folder/move/breadcrumb/layout checks and adds star, trash, search, and the M5d open-draw-back cover check.

`scripts/build-app.sh` succeeded. On 20 Nov 2026 `LibraryPreviewTests` passed on iPad Pro 11-inch (M5): grid, new folder, move, breadcrumb, list/grid, star, trash, search, the view remembered across launch, draw then back (cover and Saved), and the four screenshots. The folder row is its own view, because a function that returned `some View` and called itself did not compile. The open button is the only control with `notebook-<id>`, so star and the actions menu are not the same button. A recursive sidebar had been the compile failure. Existing identifiers (`new-blank`, `new-from-pdf`, `import-xopp`, `open-a-file`, `notebook-<id>`, sign-in) stay on the screen.

The full UI suite the same evening was 58 tests with 1 failure: `LibraryTests.testInEditorNewFromPdfKeepsTheStrokeAndShowsThePdf` tapped `notebook-<id>` and found the open button, the star, and the actions menu. The identifier now sits only on Open. The internal disk was then 2 GB free, under the 3 GB line, so that one test was not run again.

Sort, rename, duplicate, folder rename/colour/delete, drag onto a folder, and bulk star/move/trash are on the screen. Trash older than 30 days is removed on reload. A trashed notebook does not open on tap. Covers decode off the main thread.

iPad check: the same account shows the same notebooks, folders, stars and covers as xournal.studyszn.com; drag a notebook onto a folder; portrait collapses the sidebar; dark mode looks right. Not run this pass (disk).

iPad check: draw on the iPad, open the same notebook on the web; edit on the web, reopen on the iPad; edit both while the iPad is offline, reconnect, and a "(copy)" appears; background the app right after writing; open a large notebook and watch the progress. No sign-in has been run.

## M4b look and review fixes

The bar follows the web: SVG icon paths (24-unit box, stroke 1.8), grey chips (`#e8ebf1` / `#2e3648`), the active tool filled `#2f62e6` (dark `#3d6df2`), tools centred, size slots as dots, a ring on the active colour, and a pen-options card (colours, size dots, colour plus size readout, Ball / Fountain, Stabiliser). Screenshots: `docs/screenshots/toolbar-landscape.png`, `toolbar-portrait.png`, `toolbar-pen-options.png`, and the dark set. Side by side with the web in `docs/screenshots/COMPARE.md`.

Review fixes: Hide toolbar is restored on a normal launch (`-xwUITest` without `-xwKeepPrefs` still clears it). A hidden bar does not take taps. Pen and highlighter keep their own colour and width (defaults `#3333cc` / 0.85 and `#ffff00` / 8.5), saved as `xournal-pen-color`, `xournal-pen-width`, `xournal-highlighter-color`, `xournal-highlighter-width`. The marked slot is the one that matches the live value. A size slot never writes the eraser. The size editor uses the tool's range. The page is inset by the safe area plus the bar. Cmd `=` / `+` / `-` / `0` zoom. Zoom steps are × 1.2.

`scripts/test.sh`: 362 tests, 0 failures. On iPad Pro 11-inch (M5) the full UI suite passed except three cases that the options card was covering; those passed on the rerun (`EraserTests` 4, `ShapeToolTests` 1, the eraser-preset case). `ToolbarTests` otherwise passed in the full run, including separate pen and highlighter ink.

Deviations: the web's cloud chip and More menu are not on the bar (cloud is M5d; LaTeX, laser, tape and read are later). The ruler stays a visible chip because the UI tests tap `tool-ruler`. A Pages chip is in the left group and does not open a sidebar yet.

iPad check: compare the bar with xournal-web in light and dark, landscape and portrait; long-press a size dot and type a highlighter width above 12; hide the bar, quit, and relaunch.

## M4c — Hold-to-snap and the shapes tool

A pen that rests 550 ms within 5 screen points is replaced by the recognised shape (haptic tick). Only a snapped line keeps following the pen. The shapes tool drags a line, arrow, rectangle, ellipse, circle, or axes; a spline is taps, ended by a double tap, tapping the last point, or Return. Highlighter Straight and Box use the highlighter shape strokes. Nothing under 1.5 pt is kept.

`HoldShapeTests`: a rough circle with a 600 ms rest is one stroke of 73 points and a single width; 300 ms keeps the pressured stroke. `ShapeToolTests`: a rectangle drag is a 5-point closed stroke. Both passed on iPad Pro 11-inch (M5).

iPad check: hold a wobbly line, circle, rectangle and triangle; handwriting pauses must not snap; arrows and axes; a spline ends on a double tap.

## M4d — Ruler

The ruler is 15 cm (or 90% of the page) across the page in view, with centimetre ticks, a knob, and a length or angle label. Drag the body to move it and the knob to turn it (15° within 3°). A pen or freehand highlighter that starts within 14 screen points of an edge becomes a two-point line offset by half the width.

`RulerTests` passed: the stroke 5 pt above the edge is that line; the stroke 40 pt away stays freehand.

iPad check: the ruler spans about 71% of an A4 width and the ticks match the page; turning snaps at 15°; lines hug both edges.

## M4e — Select

Rectangle and lasso on the active layer, with corner and edge handles and a rotate knob 34 pt under the box. A drag lifts the ink into one sprite, paints the tiles without it once, and writes one history step on release. The action bar is Copy, Cut, Paste, Duplicate, Rotate 90°, Recolour, and Delete.

`SelectionTests` on iPad Pro 11-inch (M5): a rectangle drag of 50 pt moves the stroke's points by that amount, `selectionPasses` is 2 and `tileRendersDuringDrag` is 0; Duplicate adds one stroke and Delete then undo restores it; a lasso over 2,000 strokes finishes in under 80 ms.

Deviations: the action bar uses the system font on the same grey bar as the toolbar, not the web's SVG icons. Paste nudges by 12 pt, matching the web. Cross-page drop uses `moveSelectionToPage`.

iPad check: lasso a word and drag it; the ink moves with the finger; resize and rotate feel direct; recolour changes ink and text; drag a selection onto the next page.

## M4f — Multi-finger commands, clipboard, images

Two-finger tap undoes and three-finger tap redoes. Three-finger pinch out pastes and pinch in copies (spread ratio above 1.3 or below 0.75). A three-finger swipe past 70 pt, and more than twice the vertical movement, undoes to the left and redoes to the right. Taps inside a second of the pen, or while a palm-sized contact is down, do nothing. The recogniser stays possible until the fingers lift, so pinch-zoom and scrolling still run. Copy writes the elements to an in-app board, a private pasteboard type with their XML, and a PNG. Paste reads an image from the system pasteboard when nothing was copied in the app. Insert image takes Photos, Files, or that paste, and centres it on the page in view.

`TouchCommandTests`: ratio 1.31 pastes, 0.74 copies, dx −71 / dy 10 undoes, dx 71 redoes, dx 71 / dy 40 does nothing. Tap rules cover the 1 s pen quiet and the 40–500 pt spread. `TouchCommandUITests` on iPad Pro 11-inch (M5): two-finger tap undoes; three-finger tap redoes; swipe left undoes; select, pinch in, pinch out adds one element; a bundled PNG is one selected image at the view centre.

Deviation: the canvas is not a text view, so iPadOS's own three-finger editing gestures are not attached. The recogniser is the only listener, which is what keeps them from firing twice.

iPad check: two-finger tap undo and three-finger tap redo never fire while writing with the palm down; three-finger pinch copies and pastes; paste a screenshot from another app; insert a photo and resize it.

## M4g — Text tool

Tap places a text box; tap an existing box to edit it. Empty text writes nothing. Clearing a box removes it, and one undo puts it back. The editor is a TextKit 1 `UITextView` on the page, scaled with the zoom, in the same PostScript face `TextPainter` uses. The first baseline is `ceil(ascender)` via a top inset, and later lines use the Pango line height. The page scrolls only when the field would sit under the keyboard. Fonts are Sans, Sans Bold, Arial, Arial Bold, Serif, and Bradley Hand Bold. Sizes are 12, 18, 24, and 36. Colour is the Xournal++ palette. New text is black, 12 pt, Sans.

`ObjectsTests`: attribute order is `font`, `size`, `x`, `y`, `color`; a cleared new box is not an element. `TextSampleTests`: "Hello\\nthere" at (80, 120) paints with its ink on the box top. `scripts/xournalpp-check.sh` opened that file. The first dark pixel in the text column is row 123 in our render and in Xournal++ 1.2.

`TextToolTests` was not run. The internal disk had 2 GB free, and `scripts/sim-guard.sh` requires 3 GB.

Deviation: the editor does not wrap. Xournal++ 1.2 stores no width, and a new box has none. Scribble is the system text view; it was not exercised here.

iPad check: the keyboard does not shove the page when the field is already on screen; the glyphs do not jump when editing ends; fonts and sizes apply; Scribble writes into the field.

## M4h — LaTeX

SwiftMath 1.7.3 (`mgriebling/SwiftMath`, exact pin) draws the formula. There is no web view. The PNG is 3× the layout size, and the page box is that pixel size divided by 3, so the formula is about the height of the web's KaTeX preview (web is 1.21em of 16px, about 19.4px; SwiftMath is at its default 20pt). The frame is `left` / `top` / `right` / `bottom` plus `natural_size`, with the source in `text`. A bad formula shows the error in the dialog and does not replace the old image. Formula is a button on the text options; a tap on the page opens the dialog, and a tap on a formula opens it again with the same source.

`LatexRendererTests`: `x^{2}`, a fraction, a square root, an aligned pair, and `\text{hello}` render as non-empty PNGs. `\notacommand` returns an error. The node round-trips. `scripts/xournalpp-check.sh` exported `/tmp/xournal-m4h/latex.xopp` (`Image file successfully created`).

`LatexUITests` was not run. The internal disk was under 3 GB, so the simulator guard would refuse.

SwiftMath 1.7.3 does draw `\vec`, `\begin{cases}`, and matrices (`pmatrix`). It does not draw `\dfrac` (use `\frac`), `\overrightarrow`, `\cancel`, or `\begin{array}`.

Deviation: the web raster is 2× CSS pixels from KaTeX. This one is 3× from SwiftMath at 20pt, so the height is close to the web's, not identical. The dialog button says "Insert formula" for a new one and "Update formula" when editing.

iPad check: type a few real H2 formulas; the preview updates as you type; the inserted formula is crisp at 400%; the file opens in desktop Xournal++ and on the web.

## M4i — Layers and page actions

The layer list matches the web: top layer first, the active name filled, Add, Hide/Show, Rename, Up, Down, Delete. Delete asks first. The last layer is replaced by an empty one. Hiding touches the page and does not mark the document dirty, so the saved file has `name="Marks"` and no visibility attribute. Page actions sit in the File menu: insert before/after, duplicate, delete (refused on the only page, otherwise confirmed), move up/down. A structural undo or redo drops the page-index caches and lays the pages out again.

`LayerPageTests` on iPad Pro 11-inch (M5): add a layer, name it Marks, hide layer 1 and its ink leaves the tiles; insert after a PDF page adds a lined white page of that page's size; delete, undo, and redo move the page indicator.

Deviation: the sidebar is an overlay on every width. Selecting a hidden layer shows it. Drawing on a layer that is already hidden still commits ink you cannot see until you show the layer.

iPad check: drawing goes to the active layer; hiding a layer is instant; page insert, duplicate, delete, and move undo cleanly.

## M4j — Page sidebar and paper templates

The Pages button opens a thumbnail drawer. Cells ask `PagePreviewStore` for a bitmap only when they appear, one render at a time on the existing raster queue. The current page has a ring. A long-press drag reorders. Select deletes or moves several pages as one undo step. Add page offers plain, lined, ruled, graph, and dotted, in white or yellow, or the same paper as this page. The last choice is `xournal-page-template`.

`scripts/test.sh`: `StructureTests` 12 passed, including `movePages` / `deletePages` undo order and each template's `<background type="solid" style="…">` round trip. `PageSidebarTests` on iPad Pro 11-inch (M5): a 20-page sidebar stays at or under 12 thumbnail renders, thumbnail 15 sets the indicator to 15, dragging 3 above 1 saves order 3,1,2 and undo restores 1,2,3, and a Graph page has grid pixels.

iPad check: the sidebar opens quickly on a long PDF; thumbnails fill in as you scroll; drag reorder feels natural; dotted and graph pages look right in white and yellow.

## M6c — Release prep

Automatic signing. The team id is `VCHP3V7CQM` in gitignored `Config/Signing.local.xcconfig`, written by `scripts/make-signing.sh` and included from `Config/App.xcconfig`. Bundle id stays `com.studyszn.xournal`. Display name Xournal, version 0.1.0, build 1. `ITSAppUsesNonExemptEncryption` is false. Photo library usage strings are set. The camera is not used, so there is no camera usage string.

`PrivacyInfo.xcprivacy` declares UserDefaults (`CA92.1`), file timestamps inside the app container (`C617.1`), the free-space check before an import (`E174.1`), and `systemUptime` / `CACurrentMediaTime` for stroke samples and the latency HUD (`35F9.1`). Tracking is off.

`https://xournal.studyszn.com/?notebook=<uuid>` uses the same open path as `xournal://notebook/<uuid>`. The entitlement is `applinks:xournal.studyszn.com`. The association file is `docs/aasa.json`. The web host still has to serve it. Tester notes are in `docs/TESTERS.md`.

`scripts/test.sh`: 385 tests, 0 failures. `scripts/build-app.sh` succeeded. `scripts/archive.sh` (no `--upload`) stopped before it compiled:

`PLA Update available: You currently don't have access to this membership resource. To resolve this issue, agree to the latest Program License Agreement in your developer account.`

`No profiles for 'com.studyszn.xournal' were found: Xcode couldn't find any iOS App Development provisioning profiles matching 'com.studyszn.xournal'.`

Nothing was uploaded. The archive directory on the external volume stayed empty. UI tests were not part of this step.

## M6b — Look and small touches

The app icon is the web mark (dark `#1f2430`, paper, red stroke) at 1024. The launch screen is that same background. Settings gathers pen type, stabiliser, Finger draws, the latency HUD, Hide toolbar, the account, gesture tips, and the version. Pen type, stabiliser, Finger draws, and Hide toolbar use the keys the editor already reads. The latency HUD value is stored as `xournal-latency-hud`; the File menu still turns the live overlay on.

Gesture tips list two-finger tap undo, three-finger tap redo, three-finger pinch in/out copy/paste, three-finger swipe undo/redo, hold to snap, scribble to erase, and double-tap Pencil. They show once. Settings opens them again. A UI-test launch does not show them unless `-xwShowTips`.

An empty library says "Nothing here yet.", a search with no hits says "No documents match.", and Trash says "Trash is empty." A failed library load says "Could not load the library." A failed duplicate says "Could not duplicate that notebook." Open and save fallbacks use "Could not open that notebook.", "Could not open that file.", and "Could not save the file."

`scripts/test.sh`: 385 tests, 0 failures, including `TouchCommandTests`. `scripts/build-app.sh` succeeded. `scripts/uitest.sh` was not run: `df -g /System/Volumes/Data` showed 2 GB free, and `scripts/sim-guard.sh` requires 3. `ChromeTests` covers Settings persistence and the one-time tips sheet.

## M6a — Speed and memory

Release numbers are in `docs/LATENCY.md`. A tile of a 5,000-stroke page rendered in 0.104 ms. One tile of a page with 60 formulas and 20 photos rendered in 2.546 ms and decoded only the two images that touch the tile (7,542 bytes). Opening 300 plain pages took 0.001 s. An eraser miss over 5,000 strokes walked 0 points. Saving a 100-page notebook after one edit rewrote 1 page and reused 99.

Images are rejected from their page box before they are decoded, and a photo is decoded at the pixel size it occupies in the tile. The raster queue runs visible tiles, then the margin, then page previews, then sidebar thumbnails. A memory warning drops tiles, previews, backdrops, and decoded images that are not on screen. The same path is the Memory debug button. Cloud prepare waits until the root view's first frame. The library list and cover decode start on the following turn. The console line is `launch-to-first-frame`. It was not sampled here.

`scripts/test.sh -c release --filter Perf`: 11 tests, 0 failures. `scripts/test.sh`: 391 tests, 0 failures. `scripts/build-app.sh` succeeded. `PerfUITests` (200-page PDF, jump to page 200, draw, `fullRepaints` unchanged; memory-warning hook) was not run. `/System/Volumes/Data` had 2 GB free, under the 3 GB line in `scripts/sim-guard.sh`.

iPad check: the protocol at the bottom of `docs/LATENCY.md` (300-page scan, 5,000-stroke page, 60 formulas and 20 photos, 240 fps camera test against GoodNotes). The Metal wet surface stays unbuilt until that camera number misses the gate.

## UI test backlog (21 Nov 2026)

The XCUITests listed as "not run" above, on iPad Pro 11-inch (M5), one class per `scripts/uitest.sh` run. `scripts/test.sh` first: 391 tests, 0 failures.

| Class | Result | Change |
|---|---|---|
| `TextToolTests` | fixed, passes (3 runs) | Test: the toolbar Undo is taken by identifier. The tap-away opens a fresh empty box (as on the web), so the keyboard's own `assistantUndo` key also matched `buttons["undo"]` by label. App: under `-xwUITest` the text editor turns off autocorrect, spell check and inline prediction. A pending suggestion had swallowed the tap-away and appended a space ("Hello\nthere "), so nothing was committed. Real use keeps autocorrect. |
| `LatexUITests` | passed | — |
| `LibraryCloudTests` | fixed, 4/4 (2 runs) | App: the preview store's fake download holds "Downloading…" for 1.5 s instead of 0.4 s. The tap's wait-for-idle outlasted 0.4 s, so the overlay was gone before the test looked. Supabase downloads are unchanged. Test: `confirm-delete-forever` uses `firstMatch`, because the iPad popover dialog exposes the action twice (UIKit action wrapping the SwiftUI button). |
| `LibraryPreviewTests` | passed 4/4 | — |
| `LibraryTests.testInEditorNewFromPdfKeepsTheStrokeAndShowsThePdf` | passed | — |
| `LayerPageTests` | passed 3/3, incl. `testSecondNotebookStillHasLayersAndTheSidebar` | — (first case took 104 s: long app-idle waits on a cold first launch) |
| `SelectionTests` | passed 5/5, incl. move-undo and resting palm | — (`testMoveUndoKeepsInkAtTheOldPositionOnly` took 147 s, same idle waits) |
| `TouchCommandUITests` | passed 8/8 (palm swipe, three-finger hold zoom, photo orientation, bundled image) | — |
| `ChromeTests` | fixed, 2/2 (2 runs) | Test only. A tap on a SwiftUI `Toggle` row lands on its label and does not flip it. The test now taps the switch and waits for value 1 before leaving Settings, which is stricter than before. The Settings form is a lazy list, so the Gestures and About rows are not in the tree until scrolled to; the test scrolls to `settings-gesture-tips` and `settings-version`. Settings persistence itself was fine (pen type Ball persisted). |
| `PerfUITests` | passed 2/2 | — |

Simulator note: launching the runner a second time on a re-booted simulator failed with `SBMainWorkspace … Busy ("Application failed preflight checks")`. Uninstalling `com.studyszn.xournal.uitests.xctrunner` and `com.studyszn.xournal` before each run (boot, `bootstatus`, uninstall, shutdown, then `scripts/uitest.sh`) cleared it every time.

`testLibraryScreenshots` rewrites `docs/screenshots/library-ios-*.png` on every run. Those re-captures were not committed.

## Laser pointer (#5, 24 Nov 2026)

Parity with `xournal-web` (`src/ink/laser.ts`, Round 10) and `xournal-android` (PR #11).

- `Laser` / `LaserTrail` in `Packages/XoppKit/Sources/XoppCore/Ink/Laser.swift`: pure Swift fade/prune model (1.5 s linear fade from each trail's own pen-up, overlapping trails on independent clocks, web colours `#ff2b2b` core 3.5 pt over `rgba(255, 60, 60, 0.35)` glow 9 pt, non-finite point guard).
- `LaserOverlayView` + `LaserController`: viewport-sized sibling above `WetInkView` outside all tiles; maps page points live from `scrollView.zoomScale`, `contentOffset`, and `pageView.frame` so trails follow pan and zoom while keeping constant screen widths; `CADisplayLink` runs only while a trail is visible and stops on the final clear frame.
- Input routes through `StrokeGestureRecognizer` (`inkAccepts`, palm rejection, Finger draws rule, Pencil double-tap unchanged) and never touches `InkInputPipeline`, `CommitCoordinator`, undo, dirty state, autosave, or `.xopp`.
- Toolbar: `More tools` (`more-tools`) popover with `Laser pointer` (`tool-laser`, exact web SVG icon path); the More button shows the laser icon when active; hardware keyboard shortcut `L`; colour/size options hidden and ignored while active.
- `scripts/test.sh`: 402 tests, 0 failures (11 new `LaserTests` ported from web + Android). `scripts/build-app.sh` succeeded. `scripts/uitest.sh` on iPad Pro 11-inch (M5): `LaserUITests` (1/1 — Finger draws off ignored, visible red trail on screen, gone after ~1.5 s, `CADisplayLink` stops, undo/dirty/generation/saved XML/tiles/wet ink unchanged) and `ToolbarTests` (`testPortraitControlsDoNotOverlap` incl. `more-tools`, `testSwitchingToolsDoesNotMoveThePage`, 2/2) passed.

## Notebooks, not file types — entry point, blank paper picker, clean wording (Part of #1, 24 Nov 2026)

Mirrors `emmannyyy/xournal-web` #1, #2, and #4 (wording synced with `docs/NOTEBOOK_FLOWS.md` on `xournal-web` `feat/notebook-entry`).

- Library **New** menu (`new-notebook`): `Notebook from a PDF`, `Blank notebook`, `New folder` (no `.xopp` or `Import` wording). Moved `Import from Xournal++` under a separate **More** menu (`library-more`). Landing button changed from `Open a file` to `Open a PDF`.
- `BlankNotebookSheet` + `blankDocument(style:orientation:)` in `XoppCore`: Plain, Lined, Grid (`graph`), Dotted (`dotted`) A4 pages in Portrait or Landscape with real `PageRenderer` previews, persisted in UserDefaults key `xournal-new-paper` as `style:orientation` (same as web). `blankLinedDocument()` stays byte-identical.
- Everyday wording cleanup: `titleFromFilename` strips `.pdf` (`Worksheet 3.pdf` → `Worksheet 3`), removed "Background PDF" and "annotate files" wording.
- `scripts/test.sh`: 394 tests, 0 failures (+3 `CreateDocumentTests`, updated `SyncTests`). `scripts/build-app.sh` succeeded. `scripts/uitest.sh` on iPad Pro 11-inch (M5): `NewNotebookTests` 2/2, `SmokeTests` 1/1, `AccessGateTests` 2/2, `LibraryTests` 7/7 passed.

## New notebook from photos or a scan (Part of #1, 24 Nov 2026)

Mirrors `emmannyyy/xournal-web#3`.

- `PhotosPdfBuilder` in `XoppRender/Pdf/PhotosPdfBuilder.swift`: turns one or more photos or camera scans into a multi-page PDF sized to fit A4 while keeping each image's aspect ratio (portrait or landscape), applying EXIF orientation, downscaling long sides to 2400 px, and embedding JPEG bytes so files stay small.
- `PhotoNotebookController` & `FromPhotosSheet` in `App/Library/PhotoImportController.swift`: `PHPickerViewController` with ordered multi-selection (`selection = .ordered`, `selectionLimit = 0`) and VisionKit `VNDocumentCameraViewController` for camera document scans. Added `NSCameraUsageDescription` to `project.yml`.
- Library **New** menu gains `From photos`; builds the PDF off the main thread and opens a standard `.xopp` + `background.pdf` notebook via `LocalStore.createFromPDF`.
- `scripts/test.sh`: 395 tests, 0 failures (+4 `PhotosPdfBuilderTests`). `scripts/build-app.sh` succeeded. `scripts/uitest.sh` on iPad Pro 11-inch (M5): `FromPhotosTests` 1/1 passed (3 fixture images → 3-page notebook, draw on page 2, save, reload, export PDF share sheet).

## Import from Xournal++, Missing PDF dialog, and Same-PDF detection (Part of #1, 24 Nov 2026)

Mirrors `emmannyyy/xournal-web` #5, #6, and #7 (PRs #22 and #27; exact copy from `origin/feat/same-pdf:docs/NOTEBOOK_FLOWS.md`).

- **Import from Xournal++ (#5)**: Library **More** menu opens `ImportXournalDialog` (`Cancel` / `Choose files`, supports dropping files) and presents a multi-select `UIDocumentPickerViewController` for `.xopp`, `.xoj`, and `.pdf`. `PdfLookup.pickFiles` + `PdfLookup.matchPickedPdf` implement all 6 matching rules (blank paper ignores PDFs, exact basename, case-insensitive basename, single picked PDF under any name, else missing).
- **Missing PDF & Page-count mismatch dialogs (#6)**: `MissingPdfOverlayView` shows `This notebook was written on X.pdf` (`Continue on blank pages` / `Choose X.pdf`, supports dropping a PDF and inline unreadable-PDF errors). Choosing a PDF whose page count differs from `PdfLookup.expectedPdfPageCount` shows `The page count doesn’t match` (`Choose another PDF` / `Use it anyway`). Continuing on blank pages shows the dismissable reminder bar (`X.pdf is missing, so these pages are blank.` with `Choose PDF` and `Dismiss`).
- **Same-PDF detection (#7)**: `PdfHash` computes streaming SHA-256 hex digests off the main thread while `Checking your notebooks…` shows, persists `pdfHash` in local `meta.json` (and backfills on open), and skips trashed notebooks. Re-opening the same PDF presents `SamePdfDialog` (`You already have notes on this PDF` with `Start a fresh copy` / `Continue your notes`). Cloud `pdf_sha256` column wiring (`CloudPdfHashColumn`) is gated off by default until migration `20261124120000_xournal_pdf_hash.sql` is applied.
- `scripts/test.sh`: 397 tests, 0 failures (+3 `PdfHashTests`, +3 `XournalImportMatchTests`). `scripts/build-app.sh` succeeded. `scripts/uitest.sh` on iPad Pro 11-inch (M5): `XournalImportAndPdfFlowTests` 5/5 passed.

## Sharing and exporting (issue #2, 24 Nov 2026)

Mirrors `emmannyyy/xournal-web` #8, #9, and the native-applicable Save a copy flow from #17 (`docs/SHARING.md`, web PRs #24 and #26).

- **Toolbar Share button & menu**: added the Share button (`toolbar-share`, iPad share icon, shows `Share` label at width ≥ 1280 pt) at the right end of `EditorToolbar`, opening `ShareMenuPopover` with exact items, order, hints, and primary accent highlight (`Share as PDF`, `Print`, `Save a copy`, `Export for Xournal++`). Options disable while an export is running; Escape and outside taps dismiss the menu. File menu keeps `Export PDF` and `Print`.
- **Progress & error bar**: `ShareStatusBanner` shows live progress (`Making your PDF…`, `Making your PDF… page <n> of <total>`, `Finishing your PDF…`, `Getting your pages ready to print…`, `Packing your notebook…`) and error alerts with `OK`.
- **Xournal++ zip & Save a copy**: added pure-Swift STORE ZIP writer/reader (`ZipArchive` using `zlib.crc32`), `ExportNames`, and `XournalExport` (`packBackgrounds`, `buildXournalFile`, `buildNotebookCopy`). PDF notebooks pack `<name>.xopp` (first, with relative `domain="absolute" filename="<pdf name>"` without mutating the live open document) and `<pdf name>` at the zip root; blank-paper notebooks export bare `<name>.xopp`; missing PDFs surface `This notebook's PDF is missing. Add the PDF, then try again.`.
- **Library card `Save a copy`**: added after `Duplicate` in `NotebookCard` / `LibraryStore.saveCopy(_:)`, downloading the latest cloud copy when available or using the cached device copy and presenting `<name> (YYYY-MM-DD).zip` or `.xopp` via the system share sheet.
- **Native adaptation**: on iPad, `UIActivityViewController` has no browser user-gesture timeout, so completed files open the system share sheet directly without a `Share now` fallback bar. Browser-only items (`navigator.storage.persist()`, Add to Home Screen card) are omitted; 14-day backup reminder is left to the owner's decision.


## Dotted and dashed pen (#13, 26 Nov 2026)

Parity with `emmannyyy/xournal-web#29` (web PR #32, `src/ink/lineStyle.ts`, same numbers and file format).

- `XoppCore/Ink/LineStyle.swift` ports `lineStyle.ts`: Solid / Dotted / Dashed / Dash-dot, `dashesFor(style, width:)`, `lineStyleOf`, `storedLineStyle`. Up to 1.5 pt the file gets Xournal++'s own `style="dot"` / `"dash"` / `"dashdot"` (`[0.5, 3]`, `[6, 3]`, `[6, 3, 0.5, 3]`, `StrokeStyle.cpp`). Wider strokes scale the pattern with the width and save `cust: …` with two decimals (thick 2.26 pt dotted is `cust: 0.50 4.52`). The 0.5 pt dot stays 0.5, so dots stay round. Solid writes no attribute (byte-identical).
- Pen options card: a line-style row under colour and size (`line-style-solid|dot|dash|dashdot`). Remembered per tool in `xournal-pen-line-style` / `xournal-highlighter-line-style` (web keys). Shapes, splines, ruler lines and hold-to-snap shapes use the pen's style. The highlighter's straight line and freehand use its own style. The highlight Box stays solid, and its card hides the row (as on the web). iOS has no tape tool.
- One painter: `StrokePainter` takes `dashPhase`. The wet-ink planner sends each run and tail the arc length before it, so live ink matches the committed stroke. A fountain stroke's dash pattern runs on across zero-pressure gaps (web `lengthTo`). Tiles, thumbnails and PDF export already draw `stroke.dashes`.
- Card layout is measured by one `arrange(width:apply:)`, and the card narrows to the window (min 280 pt) for compact Split View.
- Tests: `StrokeStyleTests` (12, ports `lineStyle.test.ts`, plus a cross-app check: `Fixtures/public/line-styles-web/doc.xml`, written by the web's own writer, reads and writes back byte-identically, and the same strokes drawn on iOS give the same bytes). `StrokePainterTests`: dashed wet-ink vs full draw for every style, thick dots stay separate, the dash phase across pressure gaps, PDF export, and `testLineStylesMatchXournalpp`, which compares against `Reference/line-styles.png` exported by desktop Xournal++ 1.2.7 (`scripts/xournalpp-check.sh`) from a file XoppCore wrote. Thick, highlighter and fountain styles match pixel for pixel. On the 0.85 pt dot and dash-dot lines, cairo spreads each sub-pixel dot over two columns at 72 dpi, so that test checks the same number of dots in the same places.
- `scripts/test.sh`: 440 tests, 0 failures. `scripts/build-app.sh` succeeded. UI tests (`StrokeStyleUITests`: pick Dotted, draw, save, reopen, `style="dot"`; per-tool memory across relaunch with the Box row hidden; and `ToolbarTests` 7/7) on iPad Pro 11-inch (M5). Screenshots in `docs/screenshots/pr-stroke-style/` (iPad mini, Pro 11, Pro 13, portrait and landscape).
- Seen, not changed here: on iPad mini portrait (744 pt) the toolbar's More and Ruler buttons sit under Undo and Redo. The toolbar layout is unchanged from master.

## Infinite whiteboard (#14, 26 Nov 2026)

Parity with `xournal-web#30` / [PR #34](https://github.com/emmannyyy/xournal-web/pull/34); details in `docs/WHITEBOARD.md`.

- New → Whiteboard (`new-whiteboard`, also on the local landing screen). The file is a one-page plain `.xopp` marked by a layer named `Whiteboard`. The open page grows right and down as you pan or zoom out (`Whiteboard.roomFor`), and that growth is not an edit. It is saved at content + 120 pt, never under 1600 × 1200 (`XoppWriter.prepareWhiteboard`). PDF export is one page at that size. No page chrome, Fit to content button, zoom from 10 %, no page previews. Growing repaints only edge tiles that were cut short.
- The toolbar now fits iPad mini portrait for every notebook: it drops Hide, then narrows the buttons; the ruler and zoom always stay.
- `scripts/test.sh`: 454 tests, 0 failures (incl. 19 `WhiteboardTests` ported from the web, 6 render, 4 perf, 2 cross-app with a web-written golden that round-trips byte-identically). `scripts/xournalpp-check.sh .diff/whiteboard-sample.xopp` succeeded.
- UI tests ran through a locked scratch runner, not `scripts/uitest.sh`: its `sim-guard` `pgrep -f playwright` also matches queued `lockf … npx playwright` waiters, which deadlocks while this job holds the lock. Results: iPad Pro 11 (M5) — `WhiteboardUITests` 1/1, `ToolbarTests` 7/7, `WhiteboardScreenshotTests` 1/1; iPad mini (A17 Pro) — `WhiteboardScreenshotTests` 1/1 and `ToolbarTests.testPortraitControlsDoNotOverlap` 1/1 (this overlapped before the toolbar fix); iPad Pro 13 (M5) — `WhiteboardScreenshotTests` 1/1. Screenshots are in `docs/screenshots/pr-whiteboard/`.

## Tabs for open notebooks (#15, 25 Nov 2026)

Mirrors `emmannyyy/xournal-web#31` (the web work in progress on `feat/doc-tabs`: `src/tabs/tabStore.ts`, `TabBar.tsx`).

- **Tab model** (`XoppSync/TabManager.swift`, `TabStoreState`): open order on the bar, the active tab, the last-shown order, dedupe by notebook id, close picks the right neighbour else the left one (web `removeTab`), `Cmd+1…8` that tab and `Cmd+9` the last one (web `tabForDigit`), `Ctrl+Tab` / `Ctrl+Shift+Tab` wrap (web `cycleTab`), and the relaunch snapshot (id, title, page, zoom, offset, recent order, whether the editor was on screen) in UserDefaults per space (`xournal-open-tabs-<space>`).
- **Tab bar** (`App/Toolbar/TabBarView.swift`) above the editor toolbar: Library, the tabs (one row that scrolls sideways, never wraps; the active tab is scrolled into view), an unsaved dot, ×, a + menu (Open from Library, Blank notebook, Notebook from a PDF), the cloud chip and Settings. The Library, Settings and cloud buttons used to float over the toolbar; they now live in the bar. The Library shows "Open tabs (n)" to go back.
- **Memory**: the active tab plus at most 2 recently shown tabs keep their `DocumentSession` (document, undo history) and `CanvasViewController` (scroll, zoom, tiles). Older tabs are evicted to a light record (id, title, page, zoom, offset) and read back from disk (or downloaded) when picked; undo history of an evicted tab is dropped. A memory warning evicts every tab but the active one. Eviction drops the canvas at once but keeps the document until its local save has landed and its cloud link has flushed; if the save fails the tab stays loaded, so nothing unsaved is dropped. The download cache cap never removes a notebook that is open in a tab.
- **Save and sync**: `CloudSession` keeps one cloud link per loaded tab (each keeps its 25 s / 2 min autosave); the chip shows the active tab. × runs the same steps as leaving a notebook did: save (or the usual Try again / Share a copy / Discard alert), flush the cloud, write and upload the cover. Library saves the shown tab and flushes its upload; tabs stay open. Sign-out and account switches save, flush and unload every tab; the tab list stays stored under the old space.
- **Keyboard**: `Cmd+1…9`, `Ctrl+Tab`, `Ctrl+Shift+Tab` in `KeyCommands.swift` (no clash with the existing `Cmd+0/=/-/z/c/x/v` shortcuts).

### Merged with the whiteboard (#17), 27 Nov 2026

- Toolbar: #17's narrow-toolbar rules (`EditorToolbar.compactSteps`, `ToolButtons.slotSize`) replace this branch's own slot formula; the tab bar keeps Library, cloud and Settings.
- New → Whiteboard opens in a new tab, like a new blank notebook (no save prompt).
- A whiteboard tab restores its own zoom and offset when it comes back; `FileMenu.isWhiteboard` is re-pointed at the active tab.
- The board no longer grows before its first layout: a tab syncs on activation while the zoom is still fit-width, which made new boards start 1600 × 3200.
- `WhiteboardUITests`: the library card now returns to the open tab (zoom kept); the test closes the tab before checking a reopen from the file at 100 %.

## Polish after the 24 Nov E2E check (PR #21, 26 Nov 2026)

Fixes the notes at the end of `docs/E2E-2026-11-24.md`.

- **Missing-PDF dialog is modal.** While the dialog or the page-count warning shows, `CanvasViewController.setEditorModal` turns off the root view's gesture recognizers (restored as they were), the scroll view, the toolbar (also hidden from VoiceOver), the Pencil interaction and key commands. The card stays above the toolbar. Its own buttons and PDF drops still work. The SwiftUI Library/Settings/cloud buttons in `RootView` are outside the editor and stay tappable (tabs lane).
- **Reminder strip.** `MissingPdfStrip` is a 48 pt strip under the toolbar. `applyToolbarInset` adds its height, so the page moves down instead of being covered. Dismiss gives the space back.
- **PDF covers.** `Thumbnailer.png(…, pdfDocument:)` paints the PDF page under the ink (whole-page backdrop, capped). `DocumentSession` opens `background.pdf` on the cover queue. `pdfChanged()` repaints the cover after Choose PDF.
- **Photo import.** The web has no cap, so the iPad caps a notebook at 50 photos (`PhotoImportLimits`). Above the cap it shows a message and creates nothing. Photos are copied to files one at a time (`SequentialPhotoLoader`) with "Adding photo i of n…". The PDF is streamed photo by photo (`PhotosPdfBuilder.writePDF`). `PhotoImportGate` refuses a second import until the first notebook has opened.
- **Editor's New from PDF.** The picker result goes to `importPDF` (same-PDF check) through `ImportController.onPickPDF`. It no longer goes through `importExternal`, which attached the PDF to an open notebook whose PDF was missing.

`scripts/test.sh` (filtered): `PhotoImportTests` 7, `ThumbnailerPdfTests` 3, `PhotosPdfBuilderTests` 4, 0 failures. `scripts/build-app.sh` succeeded. XCUITests on iPad Pro 11-inch (M5): `PolishAfterE2ETests` 5/5, `XournalImportAndPdfFlowTests` 5/5, `FromPhotosTests` 1/1, `LibraryTests.testInEditorNewFromPdfKeepsTheStrokeAndShowsThePdf`, `ToolbarTests` 7/7. Before/after screenshots (iPad mini portrait, iPad Pro 13 landscape) are in `docs/screenshots/pr-polish/`, captured by `PolishScreenshotTests` (runs only with `TEST_RUNNER_XW_SHOT_TAG`).

### Merged with tabs (#16), 27 Nov 2026

- The missing-PDF dialog, its modal lock and the reminder strip live in each tab's own editor, so each notebook keeps its own dialog/strip state.
- New from photos opens as a new tab (no save prompt), like every other new notebook.
- Debug report: `editorWindowY` (the editor's top in window points, below the tab bar). `PolishAfterE2ETests` uses it to compare XCUI frames with the strip and toolbar.

## Post-merge check (#16–#21, 27 Nov 2026)

- Full UI suite, one class at a time on iPad Pro 11-inch (M5): 30 classes, 4 with failures after the merges, all fixed here. `scripts/test.sh`: 497 tests, 0 failures.
- Save failed: the "Not saved – storage is full" label sits in the reminder strip since #21; the strip is now shown with it.
- `-xwOpenLast` (UI tests): opens the last notebook alone when it is not in the saved tab list (that list was left by an earlier run).
- Tab bar: the active tab is scrolled into view when the editor appears (it was cut off on iPad mini when opened from the Library).
- Tests updated for tabs: Library keeps a tab open, so `XournalImportAndPdfFlowTests` closes the tab before checking that the dialog returns, and `LibraryPreviewTests` checks "Saved" on the tab's own chip.
- Manual check and screenshots: `docs/E2E-2026-11-27.md`.

## Phase 4 audit fixes (#79–#83, 3 Dec 2026)

- **#79 SAV-06 reload keeps ink.** `CloudSession.checkStale` re-checks the tab after the sync queue answers "clean": a stroke committed in between (or whose edit notice had not reached the controller) sends it to the Keep mine / Load theirs banner instead of a reload. `AppModel.reloadFromCloud` shows "Loading the newer version…" over the canvas while the newer save downloads (no touch or Pencil ink), allows one reload per tab, and `finishReloadFromCloud` compares the document generation with the one the download replaces: if anything changed it resumes writing (`DocumentSession.resumeWriting`) and asks instead of swapping. A failed download also resumes writing. UI tests: `testSAV06_StrokeDuringStaleCheckIsKept`, `testSAV06_CanvasBlockedWhileReloadDownloads`, `testSAV06_EditDuringReloadDownloadIsKept` (replay actions `cloud-check-race`, `cloud-check-then-edit`, flag `-xwCloudReloadDelayMs`).
- **#82 toolbar at any width.** Below the 36 pt slot, `EditorToolbar` folds controls into More tools, least used first: Undo/Redo, Select, Text, Shapes, the cloud chip, the page jump, Eraser, Highlighter (`foldSteps`). Folded tools are rows in `MoreToolsPopover`; Undo/Redo, page jump and cloud chip are the toolbar's own views moved there. The row starts after the iPadOS 26 window controls (`edgeInsets(for: .safeArea(cornerAdaptation: .horizontal))`), and the tab strip and Library do the same (`GeometryProxy.containerCornerInsets`). Debug key `toolbarFold`.
- **#83 Library at any width.** The header and grid are sized from the width left after the sidebar; below 600 pt the sidebar floats over the Library. Breakpoints: search row < 700, icon-only Select / New < 560, Sort / view / Settings in More < 540, cloud chip icon-only < 900. Grid rows are top-aligned.
- **#81 test hooks out of Release.** Every launch-argument read goes through `LaunchArgs.current`, empty in Release; the destructive switches (`-xwFailSaves`, `-xwResetLibrary`, `-xwAutosaveMs`) and the fixture documents are `#if DEBUG || XW_TEST_HOOKS`; the WETBITS log is Debug-only. For a Release perf run that needs the hooks: `xcodebuild -configuration Release SWIFT_ACTIVE_COMPILATION_CONDITIONS=XW_TEST_HOOKS …`.
- **#80 zero `App/` warnings** in Release and Debug (was 55): `CloudSyncController`, `InMemoryStore`, `SupabaseStore` are `@unchecked Sendable` (queue-confined, documented), `NotebookDirectory: Sendable`, `CloudSession.snapshot` is `nonisolated`, the preview cloud store is `PreviewCloud.store`, `NSLock.withLock` in async code, `registerForTraitChanges` instead of `traitCollectionDidChange`. Swift language mode unchanged (5).
- **Window tests.** `ZZWindowLayoutTests` resizes the app window by its corner (iPadOS 26 windowed apps) to about 400 / 585 / 375 pt and checks the toolbar, More tools, Library header and grid, and that nothing sits under the window controls; it also checks portrait with the sidebar open. iPadOS remembers a resized window per app and orientation even across reinstalls, so these tests run last and put the window back to full screen with the window controls' Zoom button.

## Catalogue gaps (#50, #51, #84, #85, 4 Dec 2026)

- **#50 SHP-08 / PEN-06 fill.** Shapes and Pen options end with a Fill toggle and, while it is on, a fill opacity slider (10–255, default 64), saved as `xournal-shape-fill` (`on:64`, the web's format). Closed shapes from the Shapes tool (rectangle, ellipse, circle) and pen strokes hold-to-snap closes (rect, circle, ellipse, triangle, polygon) take the fill; lines, arrows, axes, arcs and splines never do. The `.xopp` stroke gets `fill="n"` (already read and painted). Debug key `shapeFill`. Tests: `ShapesTests.testFillsClosedShapesOnly`, `testSnappedFillRoundTripsThroughXopp`, UI `testSHP08_PEN06_FillToggleFillsClosedShapesOnlyAndSavesFill`, `testPEN06_PenFillAppliesToHoldToSnapClosedShape`.
- **#51 TXT-05 wrap handle.** The open text box shows a 28 pt `text-wrap-handle` on its right edge (adjustable for VoiceOver, ±10 pt). Dragging it sets a whole-point wrap width between 2 × size and the room left on the page; the editor wraps live (TextKit word wrap). On commit `bakeTextWraps` (XoppRender, same greedy rule as the renderer) writes the wraps in as newlines; the `wrap` attribute is written only in files that already use it (`usesWrap`), as on the web. Debug keys `textWrap`, `textBoxWidth`, `textBoxHeight`, `textSavedWrap`, `textWidestLine`; the report now refreshes while typing. Tests: `TextWrapTests` (5), UI `testTXT05_RightEdgeHandleWrapsLiveAndBakesLineBreaksOnCommit`.
- **#84 TAB-12 middle click.** A window-level `UITapGestureRecognizer` (`buttonMaskRequired = .button(3)`, indirect pointer only) maps the click to the tab under it and runs the × close path (saves, or warns). This needs `UIApplicationSupportsIndirectInputEvents = YES` (Info.plist, new): mouse and trackpad clicks now arrive as `.indirectPointer` touches, which the stroke recognizer already treats as a mouse (PEN-08). UI test via `-xwMiddleClickAsDoubleTap` (Debug/XW_TEST_HOOKS only): `TabMiddleClickTests`.
- **#85 GES-11 haptics.** `Haptics.fire` plays hold-to-snap, two-/three-finger undo and redo (only when there is a step to take) and the page-sidebar drag-reorder drop: `UIImpactFeedbackGenerator` plus `UICanvasFeedbackGenerator` (Apple Pencil Pro, iPadOS 17.5+). No Settings toggle exists for haptics, so none is added. Debug key `haptics` counts each event; `HapticsTests` (3). The feel itself is a real-device check.

## Shape edit handles (SHP-12..17, 5 Dec 2026)

Contract: kallio-qa `specs/shape-edit-handles.md` (strict §1.2 detection, conic ellipse fit). Port of web PR #76 (`feat/shape-edit`).

- **XoppCore `Ink/ShapeEdit.swift`**: `readShape` (hint first, then detection: line, both arrow point orders, closed polygon 4–9 points with edges ≥ 8 pt and corners ≥ 20°, ellipse ≥ 24 points by least-squares conic fit), `shapeHandles`, `dragHandle` (vertex, endpoint with regenerated arrow heads, axis with the opposite side fixed, bend → quadratic curve, straighten), `snapPoint` (8 pt alignment, 15° within 4°, Shift strict, Alt free, circle within 4 %), `curvePoints` (odd N, middle sample = M), `fitHoldCurve` (§5). Same constants as the web. `ShapeEditTests` ports every web case.
- **`kshape` hint**: `Stroke.kshape`, read by `parseStroke`, written last by `strokeToNode`, kept by clone/move/scale/rotate/recolour/width and the clipboard (XML). Shapes tool, highlighter line/box, hold-to-snap results and ruler lines save it; eraser splits drop it.
- **Select tool**: one editable shape opens in Points mode (shape handles, 44 pt targets, accent `#2f62e6` / `#3b6bf0`); a tap on the body or the action bar's "Edit points" (`selection-edit-points`) switches to Box. A drag hides the stroke from the tiles, draws the live stroke on the chrome, and pen-up writes one in-place `replaceElement` (one undo step; none when nothing moved). The selection recogniser's down now lands where the contact began, so a grabbed handle follows the whole drag. The action bar sits below the selection when above would be off screen.
- **SHP-17**: `shapeTap` (one finger, under 300 ms, Finger draws off, Pen/Highlighter/Shapes) opens the handles without changing the tool; the select recogniser then listens only for contacts on a handle, ink ignores them, a Pencil down elsewhere closes the edit and draws.
- **Hold-to-snap**: curves are tried before the line check (§5) and a held curve keeps its bend while the end follows the pen.
- Test hooks (Debug / XW_TEST_HOOKS): `-xwShapeFixture legacy-rect|shots`, replays `hold-triangle` / `hold-curve`, button `debug-save-read` (saves, reads the file back: `savedShapes`, `savedReads`), keys `shapeEdit`, `shapeHints`. UI tests `ShapeEditUITests`; screenshots `ShapeEditScreenshotTests` (needs `TEST_RUNNER_XW_SHOT_TAG`) into `docs/screenshots/shape-edit/`.

## Phase 7: Tape tool removed (TLS-02)

- The iPad app no longer has the Study Tape tool. Strips already in a notebook (strokes on a layer named "Tape") still draw and a finger tap still peeks (not in Read or Select). Select and Eraser remove them (`XoppCore/Edit/TapeLayer.swift`). A page with no chosen layer now edits the layer under a top "Tape" layer.

## Phase 7: Ball pen is the default (PEN-03)

- With no saved `xournal-pen-type`, the pen is Ball (even width). That key was only ever written by a user choice (popover chips, File menu, Settings picker), so there is no migration. Ball is listed first everywhere.

## Phase 7: Select icon and shapes (SEL-02)

- Select shows the rope lasso (UI_SPEC §4). Its options are two 44 pt icon buttons, rectangle (default on every launch, not persisted) and lasso. The pill is 370 pt wide, and wraps "Keep width" to its own row in a narrower window.

## Phase 7: Find stage 1 (FND-04..06)

- Toolbar Find button left of Share (`toolbar-find`; first control to fold on a narrow bar, File → Find… stays). Results list under the find bar: one row per page with the Pages-sidebar thumbnail, count, snippet and source. Source filter All | Text, kept in `xournal-find-source`; Handwriting stays hidden until `FindResultsPanel.handwritingSearchAvailable` is on.
- Matching moved to `XoppFind` (PDF, typed text, ordering, de-duplication, rows, filter). A phrase that wraps onto the next PDF line is now found; a hyphenated word split over two lines still is not.
- 100-page PDF on this Mac: first query 0.14 s, next 0.004 s; typed text on 100 pages 14 ms.
- `FindTests` (3 new) compile but could not run: Xcode 26.3 cannot start its simulator service on macOS 27.2.1. Checked with the harness screens `find-results` and `find-empty` instead.

## Phase 7: Read mode merged into Select (PDF-11 / PDF-12)

- No Read tool. With Select, holding 0.45 s on PDF text selects the word (drag on to extend; Copy bar, Cmd+C, Esc), and a tap on a link with no ink under it follows it. A drag is always an ink selection (`XoppCore/Gesture/SelectPress.swift`). `R` picks Select. As before, a finger in Select acts on the page even with Finger draws off (two fingers scroll).
- Screenshot harness surface `pdf-select`.

## Phase 7: Find stage 2b, handwriting (FND-06..08)

- Every open notebook has a `FindInkSession` (one `InkIndexer`): it starts on open, reads on the shared `.utility` queue nearest the page in view, re-reads edited pages after 1.5 s, pauses while the pen is down and in the background, and saves to `Library/Caches/FindIndex/<space>/<notebook>.json` (UI tests use `uitest-<space>`). Deleting a notebook or an account removes its sidecars.
- Find: handwriting matches (matched off the main thread) with the `Handwriting` filter, "Reading handwriting… N of M pages", and live updates at most twice a second.
- `-xwHandwriting 2|50` opens the synthetic handwriting notebook (Debug only; `handwriting.xopp` is excluded from Release). Harness screens `find-ink`, `find-ink-progress`, `find-ink-waiting`, `find-ink-timing`.

## Phase 7: Find stage 3b, scanned PDFs (FND-09)

- A notebook with a PDF background has a `FindScanSession` (`ScanIndexer`): PDF pages with no text layer are read in the background, nearest the one in view, cached per PDF hash in `Library/Caches/FindIndex/pdf` (shared; never removed with a notebook, removed on account deletion). Same pen / background pauses; a replaced PDF gets a new session.
- Scan hits are found under `Text` with a `Scan` chip; "Reading scanned pages… N of M". The old "This PDF is a scan" hint is gone.
- Debug builds only: the Latency HUD has two Find lines (pages read, time to all read, ms a page, last search).
- `-xwPdfScan <pages>` opens a scanned PDF (page 1 keeps text). Harness screens `find-scan`, `find-scan-progress`, `find-scan-timing`, `find-hud`.

