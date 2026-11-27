# Infinite whiteboard (issue #14)

Spec: [emmannyyy/xournal-web#30](https://github.com/emmannyyy/xournal-web/issues/30). iOS issue: [#14](https://github.com/emmannyyy/xournal-ios/issues/14).

A whiteboard is a notebook with one canvas and no page breaks, for mind maps and rough work. You make one from the library's **New → Whiteboard** item, next to Blank notebook. The landing screen's local library has the same button.

The storage format, growth rules, saved size and PDF export are the same as xournal-web's: [PR #34](https://github.com/emmannyyy/xournal-web/pull/34), branch `feat/whiteboard`, files `src/format/whiteboard.ts`, `src/edit/whiteboard.ts` and its `docs/WHITEBOARD.md`. Those files were checked as identical to the port. The Swift port is `Packages/XoppKit/Sources/XoppCore/Edit/Whiteboard.swift`, and its tests reuse the web's test numbers. A file made in one app opens the same way in the others.

## Storage: still a plain .xopp

The file is an ordinary Xournal++ file (fileversion 4) with **one page**:

```xml
<page width="5724" height="4524">
<background type="solid" color="#ffffffff" style="plain"/>
<layer name="Whiteboard"> …strokes, text, images… </layer>
</page>
```

- **The mark.** A document is a whiteboard when it has exactly one page, that page has a solid background, and one of its layers is named `Whiteboard` (`Whiteboard.isWhiteboard`, also `XoppDocument.isWhiteboard`). Xournal++ keeps layer names when it saves, but drops unknown root attributes. So a whiteboard saved again from desktop Xournal++ is still a whiteboard. Nothing goes in `<xournal>`, `meta.json` or Supabase. Adding a layer keeps it a whiteboard. Renaming that layer, adding a second page or switching to a PDF background makes it an ordinary notebook, and nothing is lost.
- **Size.** A new whiteboard is 1600 × 1200 pt. When saved, the page is written at the size of its content: the right-most and bottom-most ink plus a 120 pt margin, in whole points, never smaller than 1600 × 1200 (`Whiteboard.savedSize`). Strokes are padded by `width × 1.35 / 2 + 1` (the widest a pressure stroke paints) and text by 4 pt, as on the web. Coordinates are never shifted, so content keeps its position from save to save.
- **Where the size is written.** `XoppWriter.xml` calls `Whiteboard.prepareForSave` before every save: the local journal, the cloud save, Export for Xournal++ and Save a copy. It writes the content size onto the page node and drops that page's cached bytes. The open page keeps its larger size in the model (`Page.growOpenSize`). XoppCore has no CoreText, so the app sets `XoppWriter.boardTextMeasure = measureTextBox` at launch.

## Growth while open

- The open page grows right and down so there is always at least half a screen of board past the view. When less than half a viewport is left, it grows to 1.5 viewports past the view, rounded up to 400 pt (`Whiteboard.roomFor`).
- Panning or zooming out grows it (`DocumentScrollView.growBoardIfNeeded`, called from `sync` on every scroll and settle). It does not grow mid-pinch: writing the content size then moves the focal point, so the zoom settling grows it instead. It does not grow while the pen is down either: `sync` returns early.
- Growing changes only the open model. It is not an edit: no undo step, no unsaved mark, no page revision bump. The empty space the view wandered into is not saved.
- **Left and up:** the board does not grow that way. The top-left corner is fixed at (0, 0), as on the web. Growing left or up would mean moving every element, and every undo step, by the same offset on each growth. A board opens at its top-left corner at 100 %, so there is room to the right and below from the start.

## How desktop Xournal++ shows it

Xournal++ 1.2.x opens the file as a normal one-page document: one large white page the size of the content plus the margin, and the layer list shows `Whiteboard`. Everything can be edited there. If the desktop app saves the file, the page size and the layer name are kept. Checked with `scripts/xournalpp-check.sh` (see the PR).

## PDF export

**One big page** at the saved size (`Whiteboard.pagesForExport`, used by `PdfExporter`): the area from (0, 0) to the content plus the margin, not the size the view grew the open page to. Strokes and text stay vectors. Tiled A4 was not chosen, to match the web: it splits a mind map across sheets. Pages wider or taller than 14,400 pt (200 in) are past what some PDF readers, such as Acrobat, show at full size. Preview and browsers show them.

The library cover is drawn from the same content-sized page (`DocumentSession.scheduleCover`).

## Editor

- No page chrome: no page number, page jump or page sidebar button, and no page commands in the File menu (Layers stays). The desk around the sheet is white, so growth never shows an edge, and the board is never centred.
- Pan with two fingers (one finger when Finger draws is off). Pinch zooms from 10 % (a page document stops at 20 %) up to 800 %.
- On narrow widths (iPad mini portrait, Split View) the toolbar first drops its Hide button (Hide toolbar stays in the File menu) and then narrows the buttons to 36–40 pt. The ruler and zoom buttons always stay. This applies to every notebook, not just whiteboards.
- **Fit to content** is the toolbar button that takes the page-jump field's place (`fit-to-content`). The zoom menu's Fit item and ⌘0 do the same. It frames everything drawn with a 24 pt margin, up to 200 %. An empty board frames its start area.
- Every tool works as on a page: pen, highlighter, eraser, lasso, shapes, text, LaTeX, images, laser and ruler, with undo and redo. They use the same page view. Inserted images are sized to the view, not to the huge page.

## Rendering: only what is on screen

- Tiles are 512 × 512 device pixels at the current zoom, as for every page. Only the tiles covering the view and its margin exist, and tiles that leave are dropped, so memory follows the view, not the board.
- A whiteboard has **no page preview** (the low-resolution full-page bitmap under the tiles). Its cost would grow with the board, so a fast pan shows white paper until the tiles land.
- **Growing repaints almost nothing.** The page revision does not change, so painted tiles stay valid. Only the edge tiles that were cut short at the old right or bottom edge get a new region. `TileLayerController.apply` marks them stale and they are painted again. Until then the old bitmap stays at its true size (`contentsRect`), so the ink there doesn't flash. A growth always re-tiles (`markFrameDirty`), and a bitmap that was in flight for an old, shorter region is refused in `install` and asked for again.
- A finished stroke is drawn onto the tiles it touches (the normal incremental commit).

## Tests

- `XoppCoreTests/WhiteboardTests` (ported from the web's `whiteboard.test.ts`): the mark, ordinary notebooks and PDF pages not confused, extra layers, growth (right, down, a long pan, zoom out, never shrinks, not an edit), saved size (empty board, content plus margin, text and pressure width), a far-away draw → grow → save → reopen round trip with a byte-identical second save, whole-point sizes in the XML, the page-byte cache, ordinary notebooks untouched, export size, fit to content.
- `XoppRenderTests/WhiteboardRenderTests`: one PDF page at the saved size with both strokes in it, an empty board at the start size, the cover framing the content, Export for Xournal++ at the saved size, and text measured with CoreText.
- `XoppRenderTests/WhiteboardPerfTests` (3,000 strokes on 12,000 × 9,000 pt): growing changes only edge tiles and bumps no revision; the tile count in view is the same on a 60,000 pt board; painting a screenful; saving.
- `XoppCoreTests/WhiteboardCrossAppTests`: `Fixtures/goldens/whiteboard/web-board.xopp` is written by xournal-web's own code from PR #34 (`scripts/goldens/whiteboard.mts`). It opens here as a whiteboard with the same saved size, and iOS writes it back byte-identical, also after the open page grows. To regenerate it: `XW_WEB=<xournal-web on feat/whiteboard> <web>/node_modules/.bin/tsx scripts/goldens/whiteboard.mts Packages/XoppKit/Tests/Fixtures/goldens/whiteboard`. This runs Node only, no browser.
- `AppUITests/WhiteboardScreenshotTests`: on each iPad, in portrait and landscape, the toolbar buttons do not overlap and no page chrome shows. It writes PR screenshots to `docs/screenshots/pr-whiteboard/` when the runner has `XW_SHOT_DIR`.
- `AppUITests/WhiteboardUITests`: New → Whiteboard, no page chrome, a pan grows the board without marking it unsaved, draw near the start, pan about 2,000 pt right and down (stroke 1's tile is let go), draw there, pan back (stroke 1 painted again), Fit to content, back to the library (cover), reopen (two strokes, file page = content size plus margin).

## Sister apps

- xournal-web: issue #30, [PR #34](https://github.com/emmannyyy/xournal-web/pull/34) (the reference).
- xournal-android: no whiteboard issue yet. It should match this file and the web's.
