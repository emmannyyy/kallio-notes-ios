# M4 tools logic review (Fable, read-only, 7459f23) — apply before the M4 UI halves

Read from the diff `90c552b..7459f23` and the web sources (`ink/{erase,squiggle,recognize,shapes,ruler}.ts`, `edit/{geometry,selection,transform,structure,document}.ts`, the call sites in `ui/Viewer.tsx` and `ui/useMarkup.ts`). Nothing was built or run (another agent had the repo). Line numbers are at `7459f23`.

For the Xournal++ question I read the upstream source: `LoadHandler.cpp` and `LoadHandlerHelper.cpp` on `release-1.2`, and `SaveHandler.cpp` and `XmlParser.cpp` on `master`. The image half of must-fix 3 is from the same helper but I did not re-read `parseImage`; it is marked.

Verdict: the port is faithful. I compared every constant and branch of the eraser, squiggle, recogniser, shapes, ruler, geometry, selection, transform and structure code against the web and found no difference in behaviour for finite input. The rotated-text form is right for 1.3 and safe for 1.2. Three things need fixing before the UI is built on top: lasso and rectangle hit tests have no box test (a lasso on a dense page will freeze for a second or more), page structure edits give the UI nothing to invalidate its page-index caches with, and rotated images still stop 1.2 from opening the file.

## Fidelity check (no action)

| Area | Checked against | Result |
| --- | --- | --- |
| Eraser padding 0.4 / 0.01 / 0.5, closed distance 0.3, whole-stroke reach `2.5·half + 0.2`, segment test `len ≥ half`, `half·√2`, `+0.1` | `erase.ts:12-13, 306-338` | same |
| `intersectWithPaddedBox`, `remainingSections`, `cloneSection`, `cloneCircular` | `erase.ts:167-303` | same, branch for branch |
| `eraseAt` order (high to low), lazy `positions`, `onlyTool` | `document.ts:168-220` | same; Swift adds the revision and generation bump per hit |
| Squiggle: 16 points, 1500 ms + 250 ms per pass, span ≥ 8, length/span ≥ 3.5, 4/6/10 reversals with drift 1×/2×/4×, deadband `max(2, 0.3·span)`, pad 3 | `squiggle.ts:18-21, 93-123` | same |
| Recogniser: resample 72, line 0.07, arc radius ≤ 4·diag, arc error 0.06, sweep 25–340°, corners 0.06 / 0.05, tolerance 0.045, ellipse wins at 0.9×, circle ratio 0.85, right angle ±20°, closed gap `max(0.2·diag, 0.08·length)` and length > 1.8·diag, snaps 4° and 8° | `recognize.ts` | same |
| Shapes: min 1.5, head `min(max(7 + 3w, 0.18L), 0.45L)` at 28°, 72 segments, spline 16 steps, highlight fill 120 with 0.5 edge, 15° constrain | `shapes.ts` | same |
| Ruler: 15 cm × 2.2 cm, snap 14 px, knob inset 0.75 cm, knob hit 22 px, 15° within 3°, zoom floor 0.15 | `ruler.ts` | same |
| Geometry, selection, transform, structure | `geometry.ts`, `selection.ts`, `transform.ts`, `structure.ts:17-232, 408-505` | same, apart from the listed deviations |

The deviations in the agent report are all sound: the box in `Stroke.init` is exact because strokes are immutable; keeping `<attachment>` is what upstream's parser expects (`XmlParser.cpp` accepts `attachment` under `image` and `teximage`); `floor(x + 0.5)` differs from `Math.round` only at `0.49999999999999994`.

## Rotated text and Xournal++ 1.2 / 1.3

What the upstream source says:

- **1.2** (`LoadHandler::parseText`) reads `font`, `size`, `x`, `y`, `color`, `fn`, `ts`. It never reads `matrix`. `getAttribDouble` records a load error when `x` or `y` is missing, which is the abort the owner decision is about.
- **1.3 / master writer** (`SaveHandler::visitLayer`) writes either `size × xx` + `x` + `y` (even positive scale, no rotation) or the unscaled `size` + `matrix`. Never both. Our plain case matches it, and so does our `size` in the matrix case.
- **1.3 / master reader** (`XmlParser::parseTextTag`) reads `matrix` first and reads `x`/`y` only when there is no parseable matrix. It does not look at `fileversion`. So a file with both is read by the matrix.
- The web reader (`format/model.ts:209-211`) and ours (`ModelParser.swift:140-144`) do the same: matrix wins.

So what we write (`ElementXml.swift:36-43`) is correct:

- 1.3, the web and the iPad show the rotated text exactly.
- 1.2 opens the file and shows the text **unrotated**, with its top-left corner at `matrix.x`/`matrix.y` (where the rotated box's own top-left corner went) and at the unscaled `size`. For a 180° turn that means the text starts at the old bottom-right corner and runs right and down from there, so it can sit off its old place or off the page. Nothing is lost: saving again from the iPad or web keeps the matrix.
- `size` must stay unscaled. 1.3 multiplies by the matrix, so writing a scaled size for 1.2's benefit would double-scale in 1.3.

This is acceptable for a compatibility fallback. Two limits to record in `DECISIONS.md` (should-fix 9): 1.2 shows the text unrotated and possibly displaced, and a file re-saved by the web or by Xournal++ 1.3 after that element is edited loses `x`/`y` again, because both write the matrix form only.

A better 1.2 position (centre the unrotated box on the rotated box's centre) needs the text's measured size, which the writer in XoppCore does not have. Not worth it now.

## Must-fix

1. **Lasso and rectangle select walk every point of every stroke, with no box test** — `Packages/XoppKit/Sources/XoppCore/Geometry/HitTest.swift:72-102, 116-126`.
   `strokeHitsLasso` costs points × lasso points for every stroke that is not hit. A Pencil lasso is 240 points a second, so a 1.5 s lasso is about 360 points. On a page with 3 000 strokes of 100 points that is over 200 million segment tests on the main thread at release: a freeze of a second or more. `strokeHitsRect` has the same shape at a smaller cost, and it is what `tapTarget` runs for every stroke on every tap. The web has the same gap; it matters more here because the lasso is denser.
   Fix (results are identical, because a hit needs the boxes to overlap):
   - `strokeHitsRect`, first lines:
     ```swift
     guard let b = stroke.bounds else { return false }
     let grown = expandBox(rect, strokeHalfWidth(stroke))
     if b.maxX < grown.minX || b.minX > grown.maxX || b.maxY < grown.minY || b.minY > grown.maxY { return false }
     ```
   - `elementHitsLasso`: add an internal overload that takes the lasso's box, and use it from `indexesInLasso` so the box is computed once.
     ```swift
     func elementHitsLasso(_ element: Element, _ poly: [Pt], polyBox: Box, measure: TextMeasure, imageSize: ImageMeasure?) -> Bool {
         guard poly.count >= 3 else { return false }
         guard let box = elementBox(element, measure: measure, imageSize: imageSize),
               boxesIntersect(box, polyBox) else { return false }
         if case .stroke(let stroke) = element, strokeHitsLasso(stroke, poly) { return true }
         return boxHitsPolygon(box, poly)
     }
     ```
     The public `elementHitsLasso` calls it with `aabbOf(poly)`. `strokeBox` is the point box grown by the half width, so it covers both the point test and the box fallback.
   - Make `strokeHalfWidth` constant time (`ElementBox.swift:93-100`), otherwise the two guards above still walk the points: `return max(stroke.bounds?.maxWidth ?? stroke.width, 0.8) / 2`. `bounds.maxWidth` already holds `max(width, largest positive z)`.
   Tests: a counter like `erasePointWalks` for the hit tests; a lasso and a rectangle that miss 2 000 strokes read 0 points; the existing selection tests still pass unchanged.

2. **Page structure edits leave the app's page-index caches valid** — `Packages/XoppKit/Sources/XoppCore/Edit/Structure.swift:239-245`, `Model/XoppDocument.swift:11`.
   `splicePages` touches only the inserted pages. Deleting or moving a page shifts every later page to a new index with its revision unchanged. The save path is fine (`XoppWriter` keys by page identity). The app is not: `PageRasterizer.TileKey` (`App/Canvas/PageRasterizer.swift:13-18`), `PagePreviewStore.Key` (`App/Canvas/PagePreviewStore.swift:10-13`) and `CanvasViewController.FrameKey` (`:197-205`) are all page index + revision. Delete page 1 of three untouched pages and index 1 is now the old page 2 at revision 0, which is the key the deleted page's tiles are stored under: the wrong page's ink is drawn, and `FrameKey` compares equal so nothing even re-syncs. Bumping the revisions of the shifted pages would not fix it (keys can still collide, and it would throw away the writer's cached bytes).
   `PROGRESS.md` says "Each splice bumps the page revision"; that is true for layer splices only.
   Fix in Core, so the UI half has one number to watch:
   ```swift
   // XoppDocument
   /// Bumped whenever the page list changes (insert, delete, move, and their undo and redo).
   /// Anything cached by page index must be dropped when this changes.
   public private(set) var structureGeneration = 0
   func bumpStructure() { structureGeneration += 1 }
   ```
   and `document.bumpStructure()` in `splicePages` right after `replaceSubrange`. The M4j `setPageOrder` port needs the same line.
   Test: three untouched pages, `deletePage(document, 0)` → `structureGeneration` rises, the two remaining revisions are unchanged; undo and redo each raise it again.
   The UI side is note 1 under "Pages" below.

3. **Rotated images still stop Xournal++ 1.2 from opening the file (needs the owner's OK)** — `Packages/XoppKit/Sources/XoppCore/Format/ElementXml.swift:116-117`.
   The owner decision covers text. A rotated or mirrored image or formula is written as `matrix` only, and 1.2 reads `left`, `top`, `right`, `bottom` through the same `getAttribDouble` that fails on a missing `x`. Rotate is an M4e handle, so this will be a common file. (I read `parseText` in the 1.2 source, not `parseImage`: open one rotated-image file in 1.2 to confirm before adopting.) 1.3, the web and the iPad read the matrix first for images too, so writing both is safe.
   Fix, replacing lines 116-117:
   ```swift
   } else if let matrix = box.matrix {
       // Rotated or mirrored: `matrix` for 1.3, plus the frame of its bounding box so 1.2 can open the file.
       if let natural, natural.w > 0, natural.h > 0,
          let frame = aabbOf([
              apply(matrix, 0, 0), apply(matrix, natural.w, 0),
              apply(matrix, natural.w, natural.h), apply(matrix, 0, natural.h),
          ]) {
           attrs.append(contentsOf: boxAttrs(
               left: frame.minX, top: frame.minY, right: frame.maxX, bottom: frame.maxY, natural: natural
           ))
       }
       attrs.append(XmlAttr(name: "matrix", value: formatMatrix(matrix)))
   }
   ```
   1.2 then shows the picture unrotated, stretched to the rotated picture's bounding box. Axis-aligned images are untouched and stay byte-equal to the web. Add the decision to `DECISIONS.md`, and a test that the node parses back to the same matrix.

## Should-fix

1. **Moving a large selection is O(selected × layer size)** — `Edit/Selection.swift:44-53` and the other loops, through `replaceElement` (`DocumentEdits.swift:49-73`). Each element walks the layer's children twice (`contentNode`, then `spliceContent`). Select-all on 5 000 strokes and one drag is about 50 million node visits plus 5 000 array splices at commit, and the same again on undo. Add a batched replace that builds the content positions once (the way `eraseAt` does at `EraseEdits.swift:49-54`) and returns the same `[Edit]`, high index first, so history and the XML stay as they are.
2. **`translateElement` builds every stroke twice** — `Edit/Transform.swift:49`. `switch cloneElement(element)` allocates a copy and computes its box, then each case builds the real result. Change it to `switch element`. `pasteClipboard` (`Selection.swift:134`) does it three times: drop its `cloneElement` too.
3. **No `rotateSelection`** — the web rotates in the hook (`useMarkup.ts:977`). Add `rotateSelection(document, selection, cx, cy, angle)` next to `scaleSelection` so the controller does not loop over `replaceElement` itself. Test: four 90° turns bring a text box back to the `x`/`y` form with no `matrix`.
4. **Duplicate indexes apply twice** — `Selection.swift:44, 74, 95` sort `selection.indexes` without `Set`, so `[2, 2]` moves element 2 twice. `deleteSelection` and `scaleSelection` already dedupe. Same on the web; use `Set(selection.indexes).sorted(by: >)` in all of them.
5. **`erasePointWalks` is a plain global written on every erase** — `Ink/Eraser.swift:8, 311, 344`. It is a data race the first time an erase or a squiggle check runs off the main thread, and it ships in release. Wrap the variable and the two increments in `#if DEBUG`.
6. **No way to hide a layer that redraws** — `Model/Layer.swift:6`. `visible` is a bare property; setting it changes neither the page revision nor anything else, so tiles keyed by revision keep the hidden ink. Add `public func setLayerVisible(_ page: Page, _ index: Int, _ visible: Bool)` in `Structure.swift` that sets it and calls `page.touch()` when it changed. It must not bump `generation` (visibility is not saved).
7. **`Int(jsRound(...))` traps on NaN or infinity** — `Ink/Ruler.swift:102`, `Ink/Shapes.swift:185`. JavaScript prints `NaN°`; Swift crashes. Guard with `isFinite` and return `"0°"` / `-1`.
8. **`eraseAt` crashes on a layer whose models and nodes disagree** — `Edit/EraseEdits.swift:55-57`. `positions?[index]` is an out-of-range trap before the `preconditionFailure` is reached. Use `item(positions ?? [], index)` and skip the stroke when it is missing.
9. **Docs** — `DECISIONS.md`: add what 1.2 actually shows (unrotated, origin at the matrix translation, unscaled size) and that a web or 1.3 re-save drops `x`/`y`. `PROGRESS.md`: correct "Each splice bumps the page revision" (see must-fix 2). Tell the web project: its writer (`format/elementXml.ts:38-40`) should add the same `x`/`y`, or a rotated text edited on the web stops opening in 1.2 again.
10. **`namedLayer` and `ensureTopLayer` change the tree without bumping `generation`** — `Structure.swift:119-128`, `Edit.swift:82-88`. An ink edit always follows today, so the save still happens. Leave a comment saying so, or pass the document and bump.
11. **Eraser goldens are thin for the hardest function** — `scripts/goldens/m4.ts`. No test on either side covers a closed loop erased through its start (`cloneCircular`), butt or square caps, or a one-point stroke. Add a seeded golden: about 200 random eraser squares over 30 random strokes (all three caps, some closed), comparing the piece count and points to 1e-9.

## Performance for per-move callers

- **Eraser, per sample**: a miss is one box compare per stroke. 5 000 strokes is well under 0.1 ms; at 240 Hz that is under 0.5 ms a frame. **No spatial index is needed** up to tens of thousands of strokes on one page. A hit adds two array splices and one `positions` build, a few microseconds. What costs is the redraw, not the hit test (eraser note 3).
- **Squiggle**: runs once at pen-up. Fine after must-fix 1's `strokeHalfWidth` change.
- **Recogniser**: 72 points, once per hold. Fine.
- **Selection transforms**: must run once at release, not per move (the sprite does the moving). Commit cost is should-fix 1 and 2.
- **Lasso and rectangle**: must-fix 1. Even after it, run `indexesInLasso` once at release, not per move.

## Undo, revision and generation

Checked and correct:

- One eraser sample bumps the page revision and `generation` once per hit; `History.push` of the whole drag undoes in reverse order and redo replays the same nodes.
- Layer add, delete, move and rename touch the page on apply, undo and redo. `pushStructure`, `undo` and `redo` bump `generation`.
- Element edits store page and layer indexes. That is safe because the stack is strictly last-in first-out: a structure step is always undone before any older element edit is reverted.
- The saved file after a page move or delete is right: the root is walked fresh and page bytes are cached by identity.

Not covered by Core (so the UI must do it): must-fix 2 (page-index caches), should-fix 6 (visibility), and a structure function that is called but never pushed to history leaves `generation` unchanged, so the file is not marked for saving. Always push the returned step.

## Notes for the UI halves

### Eraser (M4a)

1. Pass the eraser size as `halfSize`, unchanged, and draw the ring with that radius in page points (`Viewer.tsx:1805, 2362-2370`). Do not halve it.
2. One history step per drag: collect `eraseAt` results across the drag and `push` once at pen-up. On a cancelled touch (palm rejection), `revertEdit` them last to first and push nothing.
3. Dirty tiles. Every hit changes the page revision, and `TileKey` includes the revision, so the naive path re-renders every tile of the page for every sample. Instead: union the `strokeBox` of each removed stroke into a dirty rectangle, re-render only the tiles it touches, once per display frame, and move the other tiles to the new revision without rendering them (the same idea as the commit-append path).
4. Use coalesced touches. The web does not fill in between samples. With the 2.83 pt eraser and a fast swipe, samples can be further apart than the eraser is wide; if strokes get skipped on the iPad, step along the segment every `halfSize`. That is a change from the web, so note it if you add it.
5. `CommitCoordinator.peekUndoStrokes` (`App/Canvas/CommitCoordinator.swift:37-46, 111`) assumes an undo step is appended strokes. Eraser and selection steps have removed and inserted pieces: undo and redo of those must take the dirty-rectangle redraw, not the append path.
6. Hover ring: reuse `HoverController`; hide it when the pen leaves range and when the tool changes.
7. The highlighter-only eraser is `onlyTool: "highlighter"`.

### Squiggle (M4a)

1. `isSquiggle` takes times in **milliseconds**. `UITouch.timestamp` is seconds; passing it unscaled makes every scribble pass the time gate.
2. Feed the raw samples, not the stabilised line (the stabiliser test added in this commit is why).
3. Check on pen-up only, before the stroke is committed. On a match: do not commit the stroke, delete the targets with `deleteSelection`, one history step.

### Hold-to-snap and shapes (M4c)

1. The constants live in the web viewer, not in Core: 550 ms, 5 screen pt slop, 28 screen pt minimum (`Viewer.tsx:155-157`). Pass `28 / zoom` as `minSize`.
2. Timing rule (`Viewer.tsx:1600-1620`): keep a rest point. A sample within 5 pt of it does nothing. A sample further away cancels the timer, moves the rest point there and starts a new 550 ms timer. Pencil sends move events for pressure changes alone, so the distance test matters. Use a timer, not a touch event, to fire.
3. With the stabiliser on, recognise `draft.points + [raw pen position]`.
4. On snap: stop the wet ink and predicted points, show the shape as the wet stroke, tick the haptic. After a snap only a **line** keeps following the pen (`snappedLine(from, pen)`); other shapes stay put. Commit at pen-up with `pathStroke`, with `shapeFill` for pen strokes.
5. Shape tool: nothing is drawn below `isShapeLargeEnough`. Circle is centre-out. Spline: taps add points; tapping the last point again, a double tap, or Return ends it.

### Ruler (M4d)

1. Length is `min(rulerLength, pageWidth × 0.9)` (`Viewer.tsx:753`). The ruler is not saved.
2. Test the ruler before ink: `hitRuler` for body and knob, then `snapEdge` for a pen-down. A locked stroke is two points, `edgePoint(s0)` to `edgePoint(s1)`, with `s1` clamped to `-0.5…1.5 × length` (`Viewer.tsx:2507`).
3. Labels: `formatCm(s1 − s0)` while drawing; `formatDegrees(−angle)` while turning. Note the minus sign (`Viewer.tsx:2488`). Turn about `centre(ruler)`, with `snapRulerAngle`.
4. Draw it as one layer above the tiles that scales with zoom, so the ticks stay true centimetres.

### Selection (M4e)

1. Web constants not in Core (`useMarkup.ts:120-132`, `chrome.ts:445`): tap slop 8 px, handle hit radius 22 px, rotate knob 34 px below the box, rotate snap 15° within 4°, minimum resize 4.
2. Sprite: render the selected elements once at drag start, re-render the tiles without them once, then only transform the sprite layer. Call `moveSelection`, `scaleSelection` or the new `rotateSelection` once at release. `tileRenders` should rise twice per drag.
3. A selection is a list of indexes. Move, scale, rotate, recolour and restyle keep the indexes. Delete, undo, redo, an eraser pass, a layer change and a page change do not: clear the selection on all of those.
4. Keep `indexes` unique (should-fix 4).
5. `scaleElement` returns nil for a scale of zero or less. Clamp the drag so a handle cannot cross its anchor.
6. Cross-page drop: `moveSelectionToPage` with the offset between the two pages' origins; push all its edits as one step.
7. In-app clipboard elements share the source document's payload buffers. Clear the clipboard when the document closes, or a pasted image keeps the old file's bytes alive.

### Layers (M4i)

1. Hide and show through a helper that touches the page (should-fix 6), then redraw. Do not mark the document dirty.
2. Drawing on a hidden active layer commits ink that cannot be seen (`AppendStroke.swift:10` skips it). Either show the layer when it becomes active or block the stroke with a short message.
3. Pass `pages: [pageIndex]` to `pushStructure`. Finish any eraser drag or selection drag before a layer action.
4. Delete asks to confirm; the last layer is replaced by an empty one, which is expected.

### Pages and sidebar (M4i, M4j)

1. After any page insert, delete, duplicate or move, and after an undo or redo where `history.structural` is true: cancel raster jobs, drop tiles, previews and PDF backdrops, and lay the pages out again. Use `structureGeneration` (must-fix 2) in `FrameKey`. Better still, key tiles and previews by page identity so a moved page keeps its tiles.
2. Read `history.structural` straight after the call: the next undo overwrites it.
3. Port `movePages`, `deletePages` and `duplicatePages` as one `setPageOrder` step each (`structure.ts:235-306`). Looping the single-page functions gives one undo step per page.
4. Sidebar thumbnails come from `PagePreviewStore`, which is keyed by page index: the same invalidation applies.
5. After a delete, clamp the current page and the ruler's page; clear the selection.
6. Delete is refused on the only page (`deletePage` returns nil): disable the menu item rather than showing a confirm that does nothing.
