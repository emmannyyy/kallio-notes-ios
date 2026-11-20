# M2d review + M2a fix check (Fable, read-only, dc7bb0b) — apply at the start of the next milestone

Read from the diff `e8dcd5b..dc7bb0b`. Nothing was built or run (another agent was using the repo). Line numbers are at `dc7bb0b`. Reference-PNG ink shares below were measured with a script over `Tests/Fixtures/public/*/ref`.

## M2a fixes: verdict

All eight landed and are correct. `XmlText.text` no longer mutates on read, `withSourceBytes` is non-mutating, the writer clones payload nodes and never reads `.text`, `needsEscape` covers CDATA / `&` / `>`, bad character refs stay literal, depth limit 200 in parser and `textContent`, ISIZE reserve capped at 64 MB, `strtod_l` is the real Darwin symbol (`_xlocale_stdlib_h` exists in the iPhoneOS, simulator and macOS SDKs of Xcode 26.3). No code sets `XmlText.text` on a payload node, so `PayloadRef: @unchecked Sendable` is true in practice. Leftovers are in should-fix 9–11.

## Must-fix

1. **The app never passes the image cache or the assets** — `App/Canvas/PageRasterizer.swift:114` and `:138` call `PageRenderer.render` without `cache:`/`assets:`, and `Page/PageRenderer.swift:39-40` defaults them to `ImageCache()` and `[:]`. Every tile and preview builds a new cache, so each image and formula is base64-decoded and decoded again per tile, and a pixmap page never finds its file. The compare tests pass their own cache, so they do not see this.
   Fix: delete both default values in `PageRenderer.render`. Give `PageRasterizer` (or the document session) one `ImageCache` and the asset map for the open document, pass them at both call sites, and clear the cache when the document closes and on a memory warning (add `ImageCache.removeAll()`).

2. **Cache key can point at the wrong image** — `Image/ImageCache.swift:21,40`. The key is `ObjectIdentifier(box)` but the cache does not hold the box. After an image is deleted (or a document closed) a new `ImageBox` can get the same address and is drawn with the old picture.
   Fix: store `struct Entry { weak var box: ImageBox?; let image: …; let cost: Int }`. A hit counts only when `entry.box === box`; otherwise drop the entry and decode. While there: move a hit to the end of `order` (it is FIFO now, the comment and plan say oldest-used first), and take the lock when reading `decodes`.

3. **A bad `config` or page size crashes the renderer** — `Background/PaperPainter.swift:80-81, 130, 282-283`. `Int(_:)` traps on infinity, NaN and out-of-range values. `style="isograph"` or `"isodotted"` with `r1=0` gives `xstep = 0`, then `Int(floor(width / 0))` → crash. `bli=1e30` crashes at `:130`. A tiny `r1` (`1e-320`) crashes in `indexBounds`; a small one (`0.01` on dotted paper) adds billions of ellipses and hangs. The web is safe because `Math.floor(Infinity)` and `| 0` do not throw.
   Fix: add `private static func safeInt(_ v: Double) -> Int? { v.isFinite && abs(v) < 1e9 ? Int(v) : nil }`. In `indexBounds` return `(0, -1)` when either bound is nil or `end - start > 20_000`. `:130` → `Int(exactly: num(cfg, "bli", 0).rounded(.towardZero)) ?? 0`. In `drawIso` return early unless `triangle > 0` and both `contentCols`/`contentRows` convert. Add a test that renders every style with `r1=0`, `r1=1e-320`, `r1=0.01`, `bli=1e30`, `lw=1e308` and expects no crash and under 100 ms.

4. **PDF formulas are a 72 dpi bitmap, and matrix formulas are drawn too big** — `Image/ImageDecoder.swift:91-109`, `Image/ImagePainter.swift:10-20`. The formula is rasterised once at 1 pt = 1 px, so on a Retina iPad at any zoom it is an upscaled blur; this fails the milestone's own iPad check ("formulas are crisp when zoomed"). The natural size is also `ceil` of the crop box (20.126 pt → 21), so a formula placed by `matrix` (fileversion 5+) is drawn up to 1 pt (here 4 %) too wide; a legacy-frame formula is stretched up then squeezed back, which blurs it more.
   Fix: cache `enum Decoded { case bitmap(CGImage, naturalW: Double, naturalH: Double); case pdf(CGPDFDocument, box: CGRect) }`. For `.pdf`, natural size = `box.width × box.height` exactly (no rounding), and `ImagePainter` draws vectors inside the element transform: `translateBy(x: 0, y: box.height); scaleBy(x: 1, y: -1); translateBy(x: -box.minX, y: -box.minY); context.drawPDFPage(page)`. Cost for the budget = the PDF byte count. Use `page.getDrawingTransform(.cropBox, …)` if a `/Rotate` is present.

5. **The compare tests cannot fail for text or formulas** — `Tests/XoppRenderTests/FixtureRenderTests.swift:13-21`. Mismatch is counted over the whole page, so a page that is mostly white passes even when the element is missing:

   | Fixture | Ink in reference | Measured mismatch | Locked limit | A render that draws nothing scores |
   | --- | --- | --- | --- | --- |
   | latex-fileversion-4 (50 × 50) | 1.52 % (38 px) | 1.76 % (44 px) | 2.26 % | 1.52 % — passes, and beats the real render |
   | linebreaksLatex | 0.93 % (incl. margin line) | 0.84 % | 1.34 % | about 0.6 % — passes |
   | text-fileversion-4 | 7.7 %, almost all ruling; glyphs about 0.2–0.3 % | 0.32 % | 0.82 % | about 0.3 % — passes |
   | pages p-1, p-7, p-8 | 0.08 %, 1.8 %, 2.0 % | — | 1.81 % (one limit for all ten) | p-1 passes blank |

   So "1.76 % on latex" is not a small number: more pixels differ than the formula has. It is either the 72 dpi double resample in item 4 or a real offset; the test cannot tell which. Strokes (22 % ink), image (34 %) and layers (0.033 %) are meaningful.
   Fix: (a) add a control to every case: render the page with the elements under test removed (paper only) and require `mismatch(real) < 0.5 × mismatch(paperOnly)`; (b) for text and formula fixtures compare inside the reference ink box grown by 4 px instead of the whole page, with limits locked from that; (c) per page limits for `pages`; (d) extend the ink-box test to all four edges, per element (crop around each text's expected box), and add the latex fixtures (box within 1 px on each edge, total darkness within 15 %); (e) after item 4, regenerate latex references at 3× (`xournalpp --create-img --export-png-dpi=216`) and compare at `scale: 3`, where antialiasing is a small share of the ink.

## Should-fix

6. **Big photos** — `ImageDecoder.swift:77-80`, `ImageCache.swift:29-42`. `CGImageSourceCreateImageAtIndex` decodes lazily, ignores EXIF rotation (the web's `createImageBitmap` applies it, so iPhone photos come out sideways here), and a 12 MP photo costs 48 MB: two on one page evict each other on every tile under the 64 MB budget, and one image larger than the budget is still kept whole. Fix: `CGImageSourceCreateThumbnailAtIndex` with `kCGImageSourceCreateThumbnailFromImageAlways`, `…WithTransform: true`, `kCGImageSourceShouldCacheImmediately: true`, `kCGImageSourceThumbnailMaxPixelSize: 3072`; keep the full (rotated) pixel size from `CGImageSourceCopyPropertiesAtIndex` as the natural size for the matrix (same split as item 4); cost = `bytesPerRow × height`. Plan line 684 already defers finer downsampling to the perf milestone; this is the minimum so two photos do not thrash.
7. **Fonts are opened by family name, twice per text box, per tile** — `Text/FontMap.swift:69`, `TextPainter.swift:11-12`. `CTFontCreateWithName` with a non-PostScript name takes the slow lookup path and logs. Fix: PostScript names (`Helvetica`, `TimesNewRomanPSMT`, `ArialMT`, `BradleyHandITCTT-Bold`), a locked `[key: CTFont]` cache, and let `layout` return the font it used. Also cache the `TextLayout` per `TextBox` (the box is immutable) and skip text/images whose box misses the tile region (`PageRenderer.swift:57-60`).
8. **Text raster settings differ between the Mac test host and the iPad** — `TextPainter.swift:64-69`. macOS bitmap contexts apply font smoothing (heavier glyphs), iOS does not, and glyph origins are quantised. Fix: before `CTLineDraw` set `setShouldSmoothFonts(false)`, `setAllowsFontSubpixelPositioning(true)`, `setShouldSubpixelPositionFonts(true)`, `setAllowsFontSubpixelQuantization(false)`, `setShouldSubpixelQuantizeFonts(false)`; then re-measure and re-lock.
9. **Unknown-family metrics** — `Text/PangoMetrics.swift:60-64` skips the `ceil` and the leading that the table path applies. Fix: `ascent: ceil(CTFontGetAscent − 1e-6)`, `lineH: max(1, asc + desc + CTFontGetLeading)`. (The table values are Core Text's own numbers, so this is the same rule for every font.)
10. **Whitespace rule is two different rules** — `Text/TextMeasure.swift:78-81` (ASCII only) vs `:135` (`Character.isWhitespace`). A no-break space becomes its own "word". Use one predicate for both, matching JS `\s`.
11. **Pixmap page** — `Background/PixmapBackground.swift:16-18` decodes the file on every tile; `:37` iterates a dictionary and takes any key ending in the name (`xbg_1.png` matches `bg_1.png`, order is random). Fix: decode through the `ImageCache` keyed by filename; port `lookupAsset` from `render/assets.ts` exactly.
12. **Payload decode copies the base64 twice** — `XoppCore/Model/Elements.swift:223-233`. For one range node decode straight from the bytes: `Data(bytesNoCopy:count:deallocator: .none)` inside `withSourceBytes`. Better: have `PayloadRef` keep its own immutable `(Data, Range<Int>)` slices taken at parse time, so the background decode never touches `XmlText` and the `@unchecked` can go.
13. **`num`** — `PaperPainter.swift:60-64`. JS `Number("")` is 0 and trims spaces; `Double("")` is nil. Trim, and return 0 for an empty value.
14. **Gzip** — `Format/Gzip.swift:126-139`: also cap the reserve at `data.count × 1032`. `:57-60` now rejects trailing bytes, same as the web; note it in PROGRESS as a known difference from Xournal++ (zlib ignores them).

## Checked and fine

- **Threads**: `ImageCache` is locked; `CGImage`, `CTFont` and `CTLine` creation and drawing are safe off the main thread, and the text code has no shared state. `TextBox`/`ImageBox` are immutable. The raster queue is serial, so two decodes of one image cannot overlap today; if it becomes concurrent, add a per-key in-flight guard.
- **iPad fonts**: the iOS 26.2 runtime ships `Helvetica.ttc`, `TimesNewRoman*.ttf`, `Arial*.ttf`, `Verdana*.ttf` and `BradleyHand-Bold.ttf`. Nothing macOS-only is used. Bradley Hand has only a bold face on both platforms; the bold-trait copy falls back to the base font correctly.
- **Text layout** is a line-for-line port of `layoutText`/`drawText` (tabs, wrap, align, justify, `ceil` ascent). **Paper** matches `background.ts` for every style apart from items 3 and 13. **Legacy frame** matches `legacyImageMatrix`.
- The 1 px text offset on `layers` is glyph rounding at 72 dpi (baseline at a fractional y), not a metrics error.

## Notes for later

- Pango wraps with word-then-character breaking, so one long word wider than the box is split in Xournal++; the web and this port leave it overflowing. Fix both together or neither.
- fileversion-5 text/latex/image have no references. Until a newer Xournal++ can export them, add structural tests: the matrix-rotated "Transformation Matrix" link's ink box must sit inside the matrix-applied `TextMeasure` box; a v5 teximage's ink box must fit its matrix box. Drop `links-fileversion-5` from the acceptance list (its reference is blank because Xournal++ 1.2 has no links).
- M3a: "PDF background missing" notice (`renderPage.ts:128-135`) is not ported; `.pdf` pages are plain white.
- M3b export: draw the `.pdf` formula case as vectors and text as text through the same painters; nothing here blocks that once item 4 lands.
- Generic families (`Monospace`, `Mono`, `Cursive`) fall to Helvetica, same as the web.
