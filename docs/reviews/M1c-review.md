# M1c review (Fable, read-only, 97a2e81..15acc91) — apply at the start of M1d

## Must-fix
1. Garbled tiles after every pinch — App/Canvas/TileLayerController.swift:61-68. `apply` reuses a record by TileIndex when the scale changes, but the same index covers a different page rect at the new scale. Fix: when spec.scale != record.scale, move all current layers into a `stale` generation (frames untouched, below the new ones, one generation max, counted in `bytes`) and make fresh layers. Drop `stale` from setImage once every non-margin record has imageScale == scale.
2. Tiles not on device pixels — CanvasViewController.swift:170-171, DocumentScrollView.swift:56,180-187. Page origin (16 + i·(h+16), × zoom × screenScale) is fractional. Fix: before .settled and in fitWidth, set each PageView.frame.origin to (place·s).rounded()/s with s = tilePixelScale; use pageView.frame in tileSpecs and evictOverBudget. Round the centring inset to 1/screenScale.
3. `tokens` never shrinks — PageRasterizer.swift:55-56, 85-87, 94-96. Fix: issue tokens from the global `sequence` (tokens[id] = sequence); in cancel/cancelAll remove non-kept entries instead of incrementing (isCurrent already fails on nil).

## Should-fix
- PageRasterizer.swift:176: `running` cleared before main-thread delivery → re-enqueue + discard. Clear it inside the DispatchQueue.main.async block (117, 145).
- CanvasViewController.swift:72-96: per-scroll-frame rebuild of specs/snapshots/id strings/debug JSON (249-280 recounts strokes). Early-out when (mounted pages, tile row/col range, scale) unchanged; publish debug only when debug.uiTest; cache stroke counts.
- :79 and :235: unmounted pages keep preview CGImage → call setPreview(nil).
- :172: grow visible rect by one tile side before intersecting with the page (no preview→sharp pop at page boundaries).
- Preview prefetch ± 3 pages at priority 5 (blank pages on fling).
- Rotation: DocumentScrollView.swift:83-88 not clamped to contentSize.height - bounds.height; restore the zoom-1 content point at the viewport centre. CanvasViewController.swift:54 should also sync on height-only change.
- UI test proves little: publish min/max record.imageScale and a tilesReady count; assert the zoom changed. CanvasViewController.swift:198-199: ceil, not rounded(), for edge tile pixels.
- WetInkPlanner.swift:173: use `tail = []` not removeAll(keepingCapacity:).
- NumberFormat @_silgen_name vsnprintf_l: add a comment that it relies on register-passed args (arm64/x86_64).

## M1d notes
- Do must-fix 1–3 first; "no blink" depends on #2.
- WetInkView is a viewport-sized sibling ABOVE the scroll view at screenScale, never inside the zoomed contentView. Build InkView geometry from pageView.frame, zoomScale and contentOffset at pen-down, so wet pixels align with the tile grid.
- Record has no revision: syncTiles:137 skips any tile with an image at the current scale, so a fallback re-render after commit never happens. Add imageRevision, compare it there; appendStroke stamps the new revision on all records incl. untouched ones.
- Pen-up order: model edit (revision+1) → appendStroke → clear wet, in one CATransaction → sync(.settled). In-flight renders at the old revision are dropped by install:157, so tiles without an image need that sync. If appendStroke returns false, re-render crossed tiles (≤4 synchronously) and keep wet ink until they land.
- appendStroke on main thread: clip to the stroke box; count tiles per commit in the long-stroke replay.
- sync refuses to re-tile while pen is down (penDown gate beside allowTiles). Disable pan + pinch recognisers during a stroke.
- Add addWetFullRedraw/addWetTailDraw to PerfCounters; add per-tile pixel hash to the debug bridge for acceptance (4).

## PLAN.md amendments (to apply)
- 2.5 Layout: "the gap scales with zoom (16 pt at zoom 1)"; "page origins are snapped to device pixels at each settle".
- 2.5 Pinch: "old-scale tiles are kept as one stale generation".
- M1c rules: "tokens pruned", "preview prefetch ± 3".
- M1d rules: the first four M1d notes above.
