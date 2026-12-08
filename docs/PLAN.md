# Kallio Notes for iPad (kallio-notes-ios) — architecture and build plan

Written 20 Nov 2026 from a read of `../xournal-web` (commit `15b1abd` plus its uncommitted working copy). Nothing was built or run for this plan.

Goal: a purely native iPad app (Swift, UIKit canvas, SwiftUI chrome) that clones xournal-web: same features, same small touches, very similar look, pen latency on par with GoodNotes, and `.xopp` files that open unchanged in desktop Xournal++ and in xournal-web. Good enough that students drop GoodNotes.

How this plan is used: Grok agents build it through Cursor, **one milestone per agent, one after another**. Each brief = section 7 (machine rules, paste it whole) + the milestone's block from section 6 + "read `AGENTS.md` and `docs/PROGRESS.md` first".

Rules that hold for every milestone:

- `../xournal-web` is **read-only**. It is the reference. Never edit it. Never read or mention `../xournal-web/fixtures/private/` (student data).
- Port, don't reinvent. When a web module exists for the job, port it function by function and port its `*.test.ts` to XCTest in the same milestone. Line numbers below are from 20 Nov 2026; if they have moved, search for the symbol name.
- When rendering or file output differs from Xournal++, compare outputs and the `.xopp` format; never read or port Xournal++ source or the web app's old translated modules (see [CLEANROOM.md](../CLEANROOM.md)).
- Never hand-edit `*.xcodeproj`. Change `project.yml` and run `xcodegen generate`. The generated project is not committed.
- End every milestone with: `scripts/test.sh`, `scripts/build-app.sh`, the milestone's UI test if it has one, a `docs/PROGRESS.md` entry (what was done, test counts, gaps), and a commit.

---

## 1. Decisions at a glance

| Topic | Decision |
| --- | --- |
| Ink engine | **Custom engine. PencilKit rejected.** |
| Rendering tech | **Core Graphics everywhere**: one stroke painter used for wet ink, committed tiles, thumbnails and PDF export. Metal is a fallback for the wet layer only, built only if the latency gate in M1e fails. |
| Wet ink | Screen-fixed `WetInkView` above the scroll view, redrawn by dirty rectangle (port of `ink/wetInk.ts`), coalesced touches in, predicted touches as a throwaway tail. |
| Committed ink | Our own tile layer per page (512 px tiles at `zoom × screen scale`, rendered on a background queue, visible area only). A finished stroke is drawn straight into the tiles in the pen-up call. |
| Scroll and zoom | `UIScrollView` (momentum, bounce and pinch from the system). The web's `momentum.ts` is not ported. |
| Language / UI | Swift 6.2 toolchain, Swift 5 language mode. UIKit for the canvas, SwiftUI for toolbar, dialogs and library. |
| Project | XcodeGen `project.yml`. One local Swift package `Packages/XoppKit` with 4 library targets that all build and test on macOS with `swift test`. |
| Deployment target | **iPadOS 17.0**, iPad only. Pencil squeeze behind `#available(iOS 17.5, *)`. |
| Dependencies | `supabase-swift` (app target only), `SwiftMath` (LaTeX, `XoppLatex` target only), system zlib. Nothing else. No WKWebView anywhere. |
| File model | Port of the web design: an order-keeping XML tree plus typed models that point at their nodes. Untouched elements are written back from their original text. |
| Undo | Port of `edit/history.ts`: splice edits + structure steps, 100 steps. Not `UndoManager`. |
| Storage | Local-first: every notebook lives in Application Support. Cloud sync uses the web's tables, bucket, paths and version check unchanged. |
| Sign-in | Supabase Google OAuth through `ASWebAuthenticationSession` (same pattern as `../studysznIOS/Studyszn/Services/OAuthWebAuthSession.swift`). |

---

## 2. Ink engine

### 2.1 PencilKit or custom: custom (lean confirmed)

PencilKit cannot do the job:

1. **No lossless round trip.** A Xournal++ stroke is a polyline with a width per point (`width="nominal w0 w1 …"`), a tool, cap style, dash style and fill. `PKStroke` is a spline of `PKStrokePoint`s drawn by Apple's private ink brushes. Converting either way changes the shape and the widths, so a file would look different in Xournal++ and on the web.
2. **No control of the look.** We must match Xournal++'s outline for pressure strokes (`render/contour.ts`), its highlighter (multiply, alpha 0.47) and its dashes. `PKInk` offers pen, marker, pencil and a few more, none of which match.
3. **No control of behaviour.** The standard eraser must split strokes exactly like Xournal++ (`ink/erase.ts`). Squiggle-to-erase, hold-to-snap, the ruler lock, the stabiliser and the fountain curve all work on our own point list while the stroke is live.
4. Text, LaTeX boxes, images and layers live in the same z-order as strokes. With `PKCanvasView` they would have to sit in separate views.

What we give up: PencilKit's private fast path to the screen. We get close with the public tools in 2.3 and we measure it (2.7).

### 2.2 Rendering tech: Core Graphics, with a Metal escape hatch

**Core Graphics for everything.** Reasons:

- **One painter.** `StrokePainter.draw(stroke, in: CGContext)` is used for wet ink, committed tiles, thumbnails, covers and PDF export. Wet ink and committed ink are then the same pixels, so there is no jump when the pen lifts, and the PDF export is vector for free.
- **Direct port.** The web renderer is Canvas 2D (`arc`, `lineTo`, `fill`, `multiply`). Every call has a `CGContext` twin. The Xournal++ outline port (`render/contour.ts:143-249`) carries over line by line. A Metal version would need triangle strips, joins, caps, anti-aliasing and blend modes written from scratch, and would still need the CG painter for export.
- **Testable on the Mac.** Core Graphics, Core Text, ImageIO and `CGPDFDocument` exist on macOS, so the renderer is tested with `swift test` against Xournal++'s own reference PNGs. No simulator needed. This matters on this machine (section 7).
- **Latency is not decided by the rasteriser.** Third-party apps all go through the same public path: touch event → draw → Core Animation commit → next screen refresh. A dirty-rectangle redraw of a few short segments costs well under a millisecond on the CPU. What decides the feel is covered in 2.3. Apple's own WWDC16 sample "Speed Sketch" draws low-latency Pencil ink with Core Graphics in exactly this way.

**Metal fallback, only if measured.** `WetInkView` hides behind a small protocol (`WetInkSurface`: `begin`, `update(points, predicted)`, `clear`). If M1e's measurement shows our tip-to-ink gap is clearly worse than GoodNotes on the same iPad, M6a swaps in a `CAMetalLayer` surface for the wet stroke only. Committed tiles and export stay Core Graphics.

### 2.3 Latency strategy

The pen path, start to finish:

1. **Input.** `StrokeGestureRecognizer` (a `UIGestureRecognizer` subclass on the canvas, `allowedTouchTypes = [.pencil]`, plus `.direct` when a finger may draw; `delaysTouchesBegan = false`, `cancelsTouchesInView = false`). In `touchesMoved` it reads `event.coalescedTouches(for:)` (up to 240 samples a second from the Pencil) and `event.predictedTouches(for:)`. Positions come from `preciseLocation(in:)`.
2. **Stroke building.** Each coalesced sample goes through the stabiliser and `StrokeBuilder.extend` (ports of `ink/stabilizer.ts` and `ink/strokeInput.ts`). Predicted samples never reach the stored points; they only extend a scratch copy of the tail for drawing (web rule, `ink/wetInk.ts:47-49`).
3. **Wet draw.** One `setNeedsDisplay(dirtyRect)` per touch delivery. Touch deliveries are already lined up with the screen refresh, so no display link is needed. `draw(_:)` clears and redraws only the dirty rectangle: the last `K = 3` confirmed points, the new points, the predicted tail, and any older segment that crosses the rectangle. This is `WetInk.frame` (`ink/wetInk.ts:91-154`, `WET_TAIL_K` at `:8`). Work per frame does not grow with stroke length.
4. **Commit.** On pen up, the finished stroke is drawn into the visible tiles it crosses and the wet view is cleared, inside one `CATransaction` in the same call. No full page repaint, no blink (web Round 1.3).
5. **Nothing else on the main thread.** No SwiftUI state changes on the pen path (the web's Round 1.4): `canUndo`/`canRedo` publish only when they flip. Tile rendering, PDF rendering, image decoding, saving and thumbnails all run on background queues. The scroll view's pan and pinch are switched off while the pen is down, so the page cannot move under the nib.

Other levers:

- **120 Hz.** ProMotion iPads deliver touches and commits at 120 Hz with no setting. Any `CADisplayLink` we add (ruler label, glide after palm rollback) sets `preferredFrameRateRange = CAFrameRateRange(minimum: 80, maximum: 120, preferred: 120)`.
- **Estimated pressure.** The Pencil first reports an estimated force and corrects it a frame or two later (`touchesEstimatedPropertiesUpdated`). Keep a map from `estimationUpdateIndex` to the raw sample. Apply a correction only if that sample is still in the unbaked tail (the last K points); otherwise ignore it. Check on a real Pencil (M1e).
- **Hover** (`UIHoverGestureRecognizer`, Pencil hover on M2 and later iPads): shows the eraser ring before contact. A hovering pen never blocks finger gestures (web review fix, `PROGRESS.md` "Round 3 review fixes").
- **`UIPencilInteraction`** (M4a): double-tap follows the user's system choice (`UIPencilInteraction.preferredTapAction`): switch to eraser and back, switch to previous tool, or show the colour palette. Pencil Pro squeeze (`preferredSqueezeAction`, iPadOS 17.5+) maps the same way, with "show palette" opening the pen presets at the hover point.
- **Highlighter.** Drawn opaque on the wet view while the view itself takes `opacity = 0.47` and `layer.compositingFilter = "multiplyBlendMode"`, reset on commit and on cancel. Same trick as the web (`PROGRESS.md` Round 1). Wet highlighter then matches committed highlighter.

### 2.4 Pressure and width model (must match the web and Xournal++)

All in `XoppCore/Ink/StrokeBuilder.swift`, ported from `ink/strokeInput.ts`:

| Rule | Value | Source |
| --- | --- | --- |
| Raw pressure | `touch.force / touch.maximumPossibleForce`, clamped 0…1, Pencil only. Finger and mouse have no pressure (constant width). | `strokeInput.ts:49-52` |
| Fountain pen (default) | width factor `0.45 + 0.9 × p^0.7`, clamped to `[0.35, 1.35]`; `p = 0` stays 0 (pen lifting) | `strokeInput.ts:30-41` |
| Ball pen | no pressure: one width | `strokeInput.ts:54-69` |
| Highlighter | never pressured | `strokeInput.ts:60` |
| Point width | `z = factor × nominal width`; last point and no-pressure points are `-1` (`NO_PRESSURE`) | `strokeInput.ts:61, 118-128` |
| Drop tiny moves | under 0.3 pt from the last stored point (thicken the first point if pressure rose) | `strokeInput.ts:5, 84-87` |
| Split width jumps | if `|Δz| > 0.3`, insert evenly spaced points so each step is ≤ 0.3 | `strokeInput.ts:7, 88-111` |
| Zero-pressure samples | ignored while drawing | `strokeInput.ts:78` |
| Dot | two identical points | `strokeInput.ts:119-125` |
| Saved `width` attribute | nominal width, then every point width except the last | `format/strokeXml.ts:38-43` |
| Stabiliser | Off / Light (default) / Strong. Light: mean of the last 3 samples within 10 ms for a pen, 5 for a finger. Strong: buffer 5 (pen) or 8, behind a spring (drag 0.4, mass 3). Pen-up catch-up curve ends exactly on the release point. Smoothed points are what is saved. | `ink/stabilizer.ts:37, 44-49, 82-128, 135-164, 177-195` |

Drawing (in `XoppRender/Stroke/`), ported from `render/stroke.ts` and `render/contour.ts`:

- Pressure stroke = filled outline (`addContour`, `contour.ts:144`; dashed variant `:179`). Split into portions at non-positive widths (`stroke.ts:13-29`).
- Constant-width stroke = `CGContext` stroke with round joins, the stroke's cap, its dash pattern (`stroke.ts:36-53`). A zero-length round stroke is a filled circle.
- Highlighter = multiply blend, alpha 0.47, or `fill / 255` when filled (`stroke.ts:7, 112-142`). Saved alpha is `0x7f` (`strokeXml.ts:51`).
- Pen fill = polygon fill at `fill / 255` under the outline (`stroke.ts:105-110`).

### 2.5 Committed pages: tiles, cache, zoom

Layout: `DocumentScrollView` (a `UIScrollView`) → one content view sized in page points at zoom 1 → one `PageView` per mounted page, stacked with a 16 pt gap (`Viewer.tsx:119`) that scales with the zoom (16 pt at zoom 1), centred. Page origins are snapped to device pixels at each settle. `zoomScale` is the zoom. Zoom 1 means 1 pt of page = 1 pt of screen. Limits from `ui/zoom.ts:3-11`: max 8, min shows about 3 page-widths (clamped 0.2…1). Fit width is the opening zoom.

Each `PageView` holds:

- **Preview layer**: the whole page as one small image (320 px wide), drawn first so a page is never blank while tiles render. Kept in an LRU of 120 across the document. The page sidebar (M4j) and the web's "placeholder" idea (`render/placeholders.ts`) use the same store.
- **Tile layers**: 512 × 512 px bitmaps at exactly `zoomScale × screen scale`, only for the visible rectangle plus one tile of margin. Rendered on a serial background queue (`PageRasterizer`), newest request first, cancelled when the tile leaves the margin. Each tile = backdrop region (PDF or paper) + every element whose cached bounds touch the tile, in order, through the one painter.
- **Backdrop**: for a PDF page, the page rendered once per zoom level into an immutable `CGImage` capped at 8 M px; tiles copy from it. Past the cap (deep zoom) tiles render their PDF region directly with a clip and scale. Budget 96 MB of backdrops, least recently used first. Solid paper is drawn as vectors, no backdrop.

Rules:

- **Pen up**: for each visible tile the stroke crosses, make a new bitmap = old tile + the new stroke, swap it in, clear the wet view, all in one `CATransaction`. Allowed only when a full repaint would draw this stroke last (it is the top element of the top visible layer); otherwise re-render those tiles. Tiles that are not visible are just dropped.
- **Undo, erase, lasso commit**: re-render the dirty tiles. Up to 4 tiles: synchronously on the main thread. More: on the queue, old tiles stay until the new ones land.
- **Pinch**: the system scales the existing tiles (soft for a moment). 140 ms after the zoom ends (`ZOOM_SETTLE_MS`, `Viewer.tsx:120`) re-tile at the new scale; old-scale tiles are kept as one stale generation underneath until each new one arrives. Never re-tile while the pen is down.
- **Mounting**: pages within one page of the viewport are mounted; others release tiles and backdrop (web B1 behaviour).
- **Budgets**: tiles 128 MB, backdrops 96 MB, previews about 60 MB, decoded images 64 MB. On a memory warning drop everything that is not on screen.
- Counters, not timings, prove the rules in tests: `PerfCounters` (`fullRepaints`, `incrementalCommits`, `wetFullRedraws`, `wetTailDraws`, `tileRenders`, `backdropRenders`, `imageDecodes`), the native twin of the web's `window.__xwPerf` (`ui/perf.ts`).

### 2.6 Palm rejection (native version of `ui/palm.ts`)

iPadOS already tells Pencil from finger, so most of the web's guesswork goes away. What stays, as pure functions in `XoppCore/Gesture/PalmGuard.swift` with the web's numbers (`ui/palm.ts:7-30`):

| Rule | Native form |
| --- | --- |
| Once a pen has been seen, a finger pans and never draws unless "Finger draws" is on (`fingerDraws`, `:44`) | `UserDefaults` key `xw.penSeen` (`prefs.ts:40`). Scroll pan/pinch take `.direct` touches only. |
| Touches are ignored while the pen is down | scroll recognisers disabled during a stroke |
| Ignore a new finger within 300 ms of the last pen contact (`PEN_QUIET_MS`, `:19`); only contact counts, not hover | gesture delegate `shouldReceive touch` |
| Ignore a contact 90 pt or larger (`PALM_SIZE_PX`, `:21`) | `touch.majorRadius × 2 ≥ 90` |
| A pen landing on a palm-like touch gesture puts the scroll and zoom back (`shouldRollBack`, `:77-84`: started ≤ 250 ms ago; or still down and ≤ 1 s old; or moved < 48 pt without zooming) | save `contentOffset`/`zoomScale` when a touch gesture starts; restore and cancel the recognisers |
| Two/three-finger taps: all up within 250 ms, each moved < 8 pt, not within 1 s of pen contact, two fingers 40–500 pt apart (`:23-30, 87-99`) | `MultiTouchCommandRecognizer` (M4f) |

Pan and pinch slop come from `UIScrollView`; the web's `PAN_SLOP_PX` and `PINCH_SLOP_*` are not ported.

### 2.7 How latency is measured

1. **Built-in HUD** (debug menu, M1e): for each touch delivery, time from the newest coalesced `UITouch.timestamp` to the end of the Core Animation commit that drew it; shows median and 95th percentile, plus wet-draw CPU time. Logged with `os_signpost` so Instruments can read it.
2. **Camera test** (the real answer): film the nib at 240 fps with a phone while drawing fast straight lines along a ruler. Gap between nib and ink head in mm ÷ pen speed = lag. Do the same in GoodNotes and in xournal-web on the same iPad, same line. Record all three in `docs/LATENCY.md`.
3. **Gate**: our gap ≤ GoodNotes' gap + about 1 frame (8 ms on ProMotion). If it fails after tuning, do the Metal wet surface in M6a.

---

## 3. Modules and layout

```
xournal-ios/
  project.yml                 XcodeGen spec (app + UI tests). Generated .xcodeproj is gitignored.
  AGENTS.md                   Section 7 of this plan + the standing rules. Written in M0.
  Config/
    App.xcconfig              committed; `#include? "Secrets.xcconfig"` and `#include? "Signing.local.xcconfig"`
    Secrets.xcconfig.example  committed; SUPABASE_HOST, SUPABASE_ANON_KEY placeholders
    Secrets.xcconfig          gitignored; written by scripts/make-secrets.sh
    Signing.local.xcconfig    gitignored; DEVELOPMENT_TEAM
  Packages/XoppKit/
    Package.swift             platforms: .iOS(.v17), .macOS(.v14); swiftLanguageModes [.v5]
    Sources/
      XoppCore/               Foundation + zlib only
        Xml/  Format/  Model/  Geometry/  Edit/  Ink/  Gesture/  Prefs/
      XoppRender/             CoreGraphics, CoreText, ImageIO (no UIKit)
        Stroke/  Background/  Text/  Image/  Page/  Pdf/  Export/  Tiles/  Wet/
      XoppLatex/              SwiftMath -> CGImage / PNG bytes
      XoppSync/               Foundation only: cloud save rules, queue, library logic, store protocols
    Tests/
      XoppCoreTests/  XoppRenderTests/  XoppLatexTests/  XoppSyncTests/
      Fixtures/public/<name>/doc.xopp (+ ref/p-N.png, + expected.xml)   copied from xournal-web/fixtures/public
      Fixtures/goldens/*.json                                           golden input/output from the web code
  App/                        the iPad app (UIKit + SwiftUI + supabase-swift)
    XournalApp.swift  Session/  Canvas/  Toolbar/  Tools/  Library/  Cloud/  Debug/  Resources/
  AppUITests/                 XCUITests
  scripts/                    test.sh, build-app.sh, uitest.sh, sim-guard.sh, make-secrets.sh, gen-goldens.sh, xournalpp-check.sh
  docs/                       PLAN.md, PROGRESS.md, LATENCY.md
```

### 3.1 Targets

| Target | Kind | Depends on | Holds | Tested with |
| --- | --- | --- | --- | --- |
| `XoppCore` | SwiftPM library | zlib | XML tree, `.xopp` read/write, models, numbers, colours, geometry, edits + undo, stroke builder, stabiliser, eraser, squiggle, recogniser, shapes, ruler maths, palm/tap/three-finger decisions, zoom maths, prefs codecs | `swift test` on macOS |
| `XoppRender` | SwiftPM library | `XoppCore` | stroke/paper/text/image painters, page renderer (region + scale), tile grid maths, wet-ink planner, PDF loading, PDF export, thumbnails | `swift test` on macOS (bitmap compares against `ref/`) |
| `XoppLatex` | SwiftPM library | `XoppCore`, SwiftMath | LaTeX source → image + PNG bytes + size | `swift test` on macOS |
| `XoppSync` | SwiftPM library | `XoppCore` | `CloudStore` protocol, save planning, conflict copies, offline queue, library sorting/folders/trash, `savedAgo` | `swift test` on macOS, in-memory store, no network |
| `Xournal` | iOS app (XcodeGen) | all four + `supabase-swift` | canvas views, gesture recognisers, toolbar, dialogs, library screens, Supabase store, local store | `xcodebuild` build; XCUITests |
| `XournalUITests` | UI test bundle | app | a small suite per milestone | `scripts/uitest.sh` |

Why this split: everything with real logic is in the package and runs with `swift test` in seconds, with no simulator. The app target is thin glue. `supabase-swift` is linked only by the app, so `swift test` never downloads or builds it.

### 3.2 Project facts

- Bundle id `com.studyszn.xournal`, display name "Xournal" (owner may rename), iPad only (`TARGETED_DEVICE_FAMILY = 2`), all four orientations, single scene.
- Document type: exported UTI `com.studyszn.xopp` (extension `xopp`, conforms to `public.data`), plus viewer for `com.adobe.pdf`. `LSSupportsOpeningDocumentsInPlace = NO` (we import a copy). `UIFileSharingEnabled = YES`.
- URL scheme `xournal` for the OAuth return (`xournal://auth-callback`) and for `xournal://notebook/<uuid>`.
- Secrets: `SUPABASE_HOST` (host only: `//` starts a comment in xcconfig files, so never put a full URL there) and `SUPABASE_ANON_KEY`, passed into Info.plist as `SupabaseHost` / `SupabaseAnonKey`. `scripts/make-secrets.sh` reads `VITE_SUPABASE_URL` and `VITE_SUPABASE_ANON_KEY` from `../xournal-web/.env.local` and writes `Config/Secrets.xcconfig` without printing them. With no secrets file the app still builds and runs local-only (web behaviour: `cloud/client.ts:6-22`).
- Swift 5 language mode in every target (agents should not spend sessions on strict-concurrency errors). Types sent to background queues are immutable and marked `Sendable`.
- Simulator for UI tests: "iPad Pro 11-inch (M5)" (installed). Compile check without booting anything: `xcodebuild … -destination 'generic/platform=iOS Simulator' build`.

### 3.3 Dependencies

| Need | Choice | Notes |
| --- | --- | --- |
| Supabase | `supabase-swift` 2.x via SPM, app target only | Auth (Google OAuth + PKCE through `ASWebAuthenticationSession`), PostgREST, Storage, RPC |
| LaTeX | **SwiftMath** (`mgriebling/SwiftMath`, SPM) | Pure Swift on Core Text with bundled maths fonts; iOS and macOS; no web view. Existing formulas are shown from the image stored in the file, so SwiftMath only renders formulas the user creates or edits. If a formula uses a command SwiftMath lacks, show the error in the dialog and keep the old image. iosMath is the Objective-C original of the same engine; no reason to prefer it. |
| gzip | system zlib (`import zlib`, `linkedLibrary("z")`) | `inflateInit2(… 15 + 32)` to read, `deflateInit2(… 15 + 16)` to write. `../XournalPad/XournalPad/XoppIO/Gzip.swift` is a working example. |
| XML | our own parser (port of `format/xml.ts`) | Foundation's `XMLParser` loses attribute order and exact text. |
| PDF | Core Graphics (`CGPDFDocument`, `CGContext` PDF output) | No pdf.js, no pdf-lib. |

### 3.4 App structure

- `XournalApp` (SwiftUI `@main`) → `RootView` switches between `LibraryScreen` and `EditorScreen`.
- `EditorScreen` = SwiftUI toolbar and panels over a `CanvasViewController` (UIKit, wrapped once with `UIViewControllerRepresentable`).
- State: `@Observable` classes. `ToolState` (tool, colours, widths, toggles; saved to `UserDefaults` under the web's pref names, `ui/prefs.ts:23-40`), `DocumentSession` (model, history, file location, cloud link), `LibraryStore`, `AccessStore`.
- The canvas reads `ToolState` when a stroke starts. It never writes observable state while the pen is down.
- `Debug/` : `PerfCounters`, the latency HUD, the replay hook and the UI-test bridge (3.5).

### 3.5 Testing approach

1. **Ported unit tests** (`swift test`): each web `*.test.ts` that covers a ported module becomes an XCTest file with the same cases.
2. **Golden vectors** (`swift test`): `scripts/gen-goldens.sh` runs a small TypeScript script (lives in `xournal-ios/scripts`, executed with `../xournal-web/node_modules/.bin/tsx`, imports the web modules read-only) and writes JSON into `Tests/Fixtures/goldens/`: inputs and the web code's outputs for the stroke builder, stabiliser, eraser split, squiggle, recogniser, shapes, number formatting, and the web's re-serialised XML for each public fixture (`expected.xml`). The JSON is committed, so tests never need Node. Swift must produce the same numbers (tolerance 1e-9) and the same XML.
3. **Render compare** (`swift test`): render fixture pages at 72 dpi with `XoppRender`, compare with `ref/p-N.png` (Xournal++ 1.2.7's own render). Per-pixel compare with a colour threshold; report mismatch %.
4. **Desktop Xournal++ check** (manual script, not in `test.sh`): `scripts/xournalpp-check.sh file.xopp` runs `/Applications/Xournal++.app/Contents/MacOS/xournalpp --create-img=… --export-png-dpi=72` on a file saved by our code and compares with our render. About 2 s per file, no simulator.
5. **XCUITests** (`scripts/uitest.sh`, simulator, only where UI matters). XCUITest cannot fake a Pencil, so:
   - with `-xwUITest 1` the app starts on an in-memory document, cloud off, "Finger draws" on, so a coordinate drag draws;
   - `-xwReplay <name>` feeds a recorded list of samples (x, y, force, time, pencil/finger) from `App/Debug/Replays/` through the same `InkInputPipeline` entry the gesture recogniser calls;
   - a hidden element `xw-debug` exposes JSON (stroke count per page, undo depth, tool, zoom, `PerfCounters`) for assertions.
6. **Real iPad checklist** per milestone: the owner runs it; results go in `docs/PROGRESS.md`.

---

## 4. Data model, undo, `.xopp` mapping

### 4.1 Model (port of `format/model.ts`, `format/xml.ts`)

The web keeps two things side by side and so do we:

- **The XML tree** exactly as read: `XmlElement` (name, ordered attributes, children), `XmlText`, `XmlComment` (`xml.ts:3-30`). In Swift these are `final class`es, because edits splice children in place and models point at their node.
- **Typed models** that read from the tree and point back at it.

```swift
public struct Rgba: Hashable, Sendable { var r, g, b, a: UInt8 }
public struct Matrix: Hashable, Sendable { var xx, yx, xy, yy, x, y: Double }      // model.ts:5-12
public struct StrokePoint: Hashable, Sendable { var x, y, z: Double }               // z = width, -1 = none

public final class Stroke: Sendable {      // immutable once committed; bounds cached   (model.ts:27-38)
  let tool: String            // "pen" | "highlighter" | "eraser" | anything else kept as is
  let color: Rgba; let width: Double; let points: [StrokePoint]
  let fill: Int               // -1 = none, else 0...255
  let cap: CapStyle           // round | butt | square
  let dashes: [Double]        // from style: plain | dash | dashdot | dot | cust: …   (model.ts:129-142)
  let fn: String?; let ts: String?        // audio attrs: kept, never used
}
public final class TextBox: Sendable {     // kind .text or .link                       (model.ts:40-54)
  let kind; let font: String; let size: Double; let color: Rgba; let matrix: Matrix
  let text: String; let wrap: Double?; let align: Align; let justify: Bool; let url: String?; let fn, ts: String?
}
public final class ImageBox: Sendable {    // kind .image or .teximage                  (model.ts:56-65)
  let kind; let matrix: Matrix?; let legacy: LegacyFrame?   // left/top/right/bottom + natural_size
  let payload: PayloadRef     // points at the base64 text node; decoded lazily, never copied
  let latex: String?; let attachment: String?
}
public enum Element { case stroke(Stroke), text(TextBox), image(ImageBox), unknown(name: String, node: XmlElement) }

public final class Layer { var name: String?; var elements: [Element]; let node: XmlElement; var visible = true }  // visible is runtime only
public enum Background {                                                                // model.ts:86-106
  case solid(color: Rgba, style: String, config: String)   // plain, lined, ruled, graph, dotted, staves, isometric…
  case pdf(pageIndex: Int, filename: String?, domain: String?)
  case pixmap(filename: String?, domain: String?)
}
public final class Page { var width, height: Double; var background: Background; var layers: [Layer]
                          let node: XmlElement; var activeLayer: Int?; var revision = 0 }
public final class XoppDocument { var creator: String; var fileversion: Int; var title: String
                                  var pages: [Page]; let xml: XmlDocument }
```

Points to keep:

- Committed elements are never changed in place; an edit makes a new object. That lets bounds be cached per stroke (web Round 2.4, `ink/erase.ts:49-76`) and lets a background queue read a page safely from a snapshot: `PageSnapshot` (size, background, the visible layers' element arrays) is `Sendable` and cheap to copy.
- `<timestamp>` children of a layer are skipped as elements but stay in the tree (`model.ts:307-309`); edit indexes must skip them the same way the web does (`edit/document.ts:23-72`).
- Unknown elements and unknown root children (for example `<preview>`) are kept and written back.
- Layer visibility is not stored in the file (`model.ts:79-84`). Hidden layers come back visible, as in Xournal++.
- All coordinates are `Double`. Units are points (1/72 inch).

### 4.2 Undo and redo (port of `edit/history.ts`, `edit/document.ts`, `edit/structure.ts`)

- `Edit { pageIndex, layerIndex, index, removed: [Piece], inserted: [Piece] }` where `Piece = (model, node)` (`document.ts:7-19`). Applying an edit splices both the layer's element array and the layer node's children. Reverting swaps the two lists.
- `History` (`history.ts:8-56`): two stacks of steps, limit 100. A step is either a list of edits (one pen stroke, one eraser drag, one lasso action, one paste) or a structure step (page or layer add/delete/move/rename) holding `undo` and `redo` closures. A new step clears the redo stack. `undo`/`redo` return the page indexes to repaint; `structural` says the layout must be rebuilt.
- Every edit bumps `page.revision` (used by tile invalidation, thumbnails and the page-level save cache in 4.4).
- History is per open document and is lost on close (same as the web).

### 4.3 `.xopp` mapping

Reading (`format/io.ts`, `xml.ts`, `model.ts`, `numbers.ts`, `color.ts`):

- Bytes starting `1f 8b` are gunzipped; otherwise treated as plain XML (`io.ts:4-9`).
- The parser works on UTF-8 bytes, not `String` indexes (a notebook with images is tens of MB of base64). It keeps attribute order, text nodes (including the whitespace between elements), comments, CDATA as text, and decodes the five named entities and numeric ones (`xml.ts:32-49, 67-174`).
- Numbers are scanned the way Xournal++ does: leading number, trailing junk ignored (`numbers.ts:5-54`). Colours: `#RRGGBBAA`, `#RRGGBB` and the named colours (`color.ts:8-60`).
- Stroke (`model.ts:168-206`): `width` holds the nominal width then point widths; an old-style `pressures` attribute wins if present; points beyond `pressures + 1` are cut; the last point's width is forced to none.
- Text (`model.ts:208-227`): `matrix` if present (fileversion 5), else `x`/`y`; `wrap`, `align`, `justify`, `url` for links.
- Image / teximage (`model.ts:237-256`): `matrix`, or the older `left/top/right/bottom` (+ `natural_size`); payload is the element's own text; `<attachment path>` child is kept.
- Background (`model.ts:275-296`): `pdf` (`pageno` is 1-based in the file), `pixmap`, else `solid` with `style` and `config`. Page size defaults 595 × 842.
- PDF lookup order (PRD): the `filename` as written, then a file with the same base name beside the `.xopp`, `domain="attach"` means `<xopp>.bg.pdf`; later pages may leave `filename` out and inherit it.

Writing (`xml.ts:176-188`, `strokeXml.ts`, `elementXml.ts`, `numberFormat.ts`, `create.ts`):

- The whole tree is serialised: declaration (kept, or `<?xml version="1.0" standalone="no"?>`), a newline, the root, a newline. Text is escaped with `& < >`; attributes also escape `"`, newline as `&#10;` and carriage return as `&#13;` (`xml.ts:52-65`). An element with no children is written `<name/>`.
- Elements that were never edited are written from their original nodes, so nothing drifts.
- New or changed elements get new nodes with attributes in the order Xournal++'s `SaveHandler` writes:
  - stroke: `tool, ts, fn, color, width, fill, capStyle, style` (`strokeXml.ts:45-63`); highlighter alpha `7f`, others `ff`; points as `x y x y …`.
  - text: `font, size, x, y, color, …` when the matrix is a plain scale + move (size is multiplied by the scale), else `font, size, matrix, color` (`elementXml.ts:13-49`); link: `align, font, size, matrix, color, url` (`:51-61`).
  - image / teximage: `text` first for teximage; `left, top, right, bottom, natural_size` when axis-aligned with a known pixel size, else `matrix` (`elementXml.ts:63-107`).
- Numbers: C `%.8g` (`numberFormat.ts`), which is what Xournal++ writes. In Swift: `vsnprintf` with `"%.8g"` into a stack buffer, with `0` for zero, negative zero and non-finite values. Never `String(format:locale:)`: passing a `Locale` rounds twice (110.222815 comes out `110.22282`, C and the web give `110.22281`) and costs about 14 µs a number against 0.26 µs. Where the web differs from C, C wins: exact ties (100.015625 is `100.01562` in C, `100.01563` on the web) and 99999999.6 (`1e+08` in C). Goldens taken from the web must leave those inputs out; a Swift-only test pins them. Dash lists: `cust: a b …` with two decimals (`strokeXml.ts:19-26`).
- New documents (`create.ts:10-37`): `creator="xournal-ios"`, `fileversion="4"`, the standard `<title>`, A4 lined page `595.275591 × 841.889764`, or one PDF-background page per PDF page with `domain="absolute"`.
- gzip with zlib defaults. Byte-identical gzip is not a goal; identical XML is.

### 4.4 Saving without hitching

- Serialising walks the tree on the main thread (the tree is not thread-safe). To keep that short, `XoppWriter` caches each page's serialised bytes keyed by `page.revision`, so a save re-serialises only edited pages, joins the pieces and hands the result to a background queue for gzip and the file write.
- Local autosave: 2 s after the last edit, and at once when the app goes to the background or the editor closes. Written atomically (temp file then rename).

### 4.5 Round-trip test plan

For each of the 12 public fixtures (`strokes`, `layers`, `pages`, `text-fileversion-4/5`, `latex-fileversion-4/5`, `image-fileversion-4/5`, `links-fileversion-5`, `linebreaksLatex`, `relativePaths`):

1. parse → serialise → parse gives an equal model signature (port of `modelSignature`, `model.ts:329-399`, and of `format/roundtrip.test.ts`);
2. the serialised XML equals `expected.xml` (the web's own re-serialisation) byte for byte;
3. gunzip(gzip(xml)) is the same XML;
4. edit cases: add a stroke, erase half a stroke, move a text box, add a layer, insert a page → save → reload → only the touched elements differ, and their attribute order matches the web's output for the same edit (golden vectors);
5. `scripts/xournalpp-check.sh` on the edited files (owner or orchestrator, not in the default run).

---

## 5. Feature parity checklist

"Web source" is where the behaviour and numbers live. "M" is the milestone that delivers it. Items marked *(planned on web)* are specified in `GOODNOTES_AUDIT.md` but not yet in the web app; build them natively from that spec. The web repo is being worked on; re-check the listed file at the start of the milestone.

### 5.1 Pens and ink

| Feature | Exact behaviour to port | Web source | M |
| --- | --- | --- | --- |
| Pen, highlighter | tools `pen`, `highlighter`; defaults pen blue `#3333cc`, highlighter yellow `#ffff00` | `ui/tools.ts:25-26` | M1d |
| Sizes | pen fine 0.85 / medium 1.41 / thick 2.26; highlighter 2.83 / 8.5 / 19.84; eraser 2.83 / 8.5 / 12; ranges pen 0.2–12 step 0.05, highlighter 1–40 step 0.5, eraser 1–40 step 0.5 | `ui/tools.ts:21-23, 58-59`, `Viewer.tsx:2571` | M1d, M4b |
| Palette | the 11 Xournal++ colours | `ui/tools.ts:4-16` | M4b |
| Ball / fountain pen | section 2.4; default fountain; chosen in the size editor; pref `xournal-pen-type` | `ink/strokeInput.ts`, `ui/tools.ts:34` | M1e |
| Stabiliser | Off / Light / Strong, default Light, pref `xournal-stabilizer`; real pen position leads the wet tail | `ink/stabilizer.ts` | M1e |
| Presets (favourites) | per tool (pen, highlighter): 5 colour slots + 3 size slots in the bar; tap applies; tap the active slot, double-tap or 450 ms long-press edits; Shapes uses the pen's | `ui/PenPresets.tsx:22`, `ui/tools.ts:42-55`, `prefs.ts:33-36, 71-92` | M4b |
| Remember per tool | last colour and width per tool across launches | `prefs.ts:25-26, 33-34` | M4b |
| Wet ink | section 2.3; K = 3 | `ink/wetInk.ts` | M1d |
| No blink on pen up | stroke lands in tiles in the pen-up call | `PROGRESS.md` Round 1 | M1d |
| Highlighter wet look | multiply + 0.47 while wet | `render/stroke.ts:7` | M1d |
| Finger draws | setting; before any pen is seen one finger draws | `ui/palm.ts:44-46` | M1e |
| Mouse / trackpad | constant width; buffer-5 stabiliser | `ink/stabilizer.ts:44-49` | M1e |

### 5.2 Eraser

| Feature | Exact behaviour | Web source | M |
| --- | --- | --- | --- |
| Whole-stroke mode (default) | stroke centre line meets the eraser square | `ink/erase.ts:306-338` | M4a |
| Standard (split) mode | padded box, cut out the middle, keep the pieces; padding by cap: round 0.4, butt 0.01, square 0.5; closed-stroke distance 0.3 | `ink/erase.ts:12-13, 167-241, 344-382` | M4a |
| Mode remembered | pref `xournal-eraser-mode` | `prefs.ts:24, 43-45` | M4a |
| Ring | ring of the eraser size at the pen while erasing and on hover; radius as `Viewer.tsx:1343`; pass the size to `eraseAt` exactly as `Viewer.tsx:1792-1798` does | `ui/chrome.ts`, `Viewer.tsx` | M4a |
| One undo per drag | a whole eraser drag is one step | `edit/history.ts:7` | M4a |
| Cost | bounds test before any point is read; a miss over 2 000 strokes reads 0 points | `edit/eraseCost.test.ts` | M4a |
| Squiggle to erase | fast tight scribble with the pen deletes what it crosses and is not kept; on by default; pref `xournal-squiggle`; ≥ 16 points; ≤ 1500 ms + 250 ms per pass; length/span ≥ 3.5; 4 reversals with drift ≤ span (6 with ≤ 2×, 10 with ≤ 4×); deadband 30 % of span (min 2); crosses with 3 pt pad; uses real sample times | `ink/squiggle.ts:18-21, 50-113, 116-139` | M4a |
| Erases text, LaTeX, images too | squiggle hits any element whose box it crosses | `ink/squiggle.ts:116-123` | M4a |

### 5.3 Shapes, snap, ruler

| Feature | Exact behaviour | Web source | M |
| --- | --- | --- | --- |
| Hold to snap | pen rests 550 ms within 5 screen pt; stroke at least 28 screen pt across (÷ zoom); recognises line, arc, circle, ellipse, rectangle, triangle, polygon; lines snap to 0/45/90° within 4°, boxes and ellipses to the page axes within 8°; with the stabiliser on, recognise up to the real pen position; pref `xournal-hold-shape`, on by default | `Viewer.tsx:122-124, 1180-1208`, `ink/recognize.ts:19-24, 364-373` | M4c |
| After the snap | keep holding and drag to adjust: read the `snapped` handling after `Viewer.tsx:1208` | `Viewer.tsx` | M4c |
| Shapes tool | line, arrow, double arrow, rectangle, circle (centre out), ellipse, coordinate axes, spline; saved as plain strokes; nothing under 1.5 pt; arrow head `min(max(7 + 3w, 0.18 L), 0.45 L)` at 28°; ellipse 72 segments; pref `xournal-shape` | `ink/shapes.ts:9-20, 34-37, 56-112` | M4c |
| Spline | each tap adds a point; tap the last point again, double-tap or Return ends; Catmull-Rom, 16 steps | `ink/shapes.ts:114-137`, `Viewer.tsx:1226-1270` | M4c |
| Constrain | with a hardware Shift key: 15° steps, squares, circles | `ink/shapes.ts:42-54` | M4c |
| Highlighter shapes | freehand, straight bar, filled box (fill 120, 0.5 pt edge); pref `xournal-highlight-shape` | `ink/shapes.ts:23-26, 161-165` | M4c |
| Ruler | 15 cm × 2.2 cm in true units; drag the body to move, the knob (22 pt hit) to turn; angle snaps to 15° within 3°; a pen stroke starting within 14 screen pt of an edge locks to that edge, offset by half the pen width; shows length in cm and angle in degrees | `ink/ruler.ts:5-10, 54-94`, `Viewer.tsx:946-966` | M4d |

### 5.4 Select, text, LaTeX, images

| Feature | Exact behaviour | Web source | M |
| --- | --- | --- | --- |
| Rectangle and lasso select | picks strokes, text, formulas, images on the active layer; lasso keeps its last point; a tap on empty desk clears; a tap on an element selects it (8 pt tap slop) | `ui/useMarkup.ts:84`, `edit/geometry.ts:244-326` | M4e |
| Action bar | Copy, Cut, Paste, Delete, Duplicate, colour (strokes + text), width, text size; each is one undo step | `edit/selection.ts`, `Viewer.tsx` (options row) | M4e |
| Move | the ink itself follows the finger (sprite), not just the box *(planned on web, R8.1)* | `GOODNOTES_AUDIT.md` R8 | M4e |
| Resize | 44 pt corner handles; a single axis-aligned image or formula resizes now; ink and text scale about the opposite corner *(planned on web, R8.2)* | `edit/transform.ts:61-76, 107-140` | M4e |
| Rotate | knob 34 screen pt below the box; snaps to 15° within 4° | `ui/useMarkup.ts:77-86`, `edit/transform.ts:100-145` | M4e |
| Paste | goes to the page in view, nudged 12 pt | `edit/selection.ts:13, 75-85` | M4e |
| Drag across pages | release over another page moves the selection there, one undo *(planned on web, R8.3)* | `GOODNOTES_AUDIT.md` R8 | M4e |
| Text tool | tap to place (x/y is the top of the box); multi-line; tap an existing box to edit; empty text is dropped; fonts Sans, Sans Bold, Arial, Arial Bold, Serif, Bradley Hand Bold; sizes 12/18/24/36, default 12 | `ui/tools.ts:29-31`, `edit/objects.ts:5-25`, `render/text.ts` | M4g |
| Text placement | first baseline at `ceil(ascender)`, later lines advance by ascender + descender + leading, using the per-family table | `render/text.ts:25-45, 94-102` | M2d |
| LaTeX | dialog with live preview; insert makes a `<teximage>` with `text` = source and a PNG payload in a `left/top/right/bottom + natural_size` frame; tap a formula to edit its source | `ui/LatexDialog.tsx`, `latex/raster.ts:20-21`, `edit/objects.ts:50-73`, `format/elementXml.ts:79-107` | M4h |
| Images | insert from Photos or Files, or paste; placed at the visible centre, scaled to fit the page, then selected; corner handles resize | `edit/objects.ts:27-48`, `Viewer.tsx:2465` | M4f |
| Clipboard | in-app clipboard for elements; system clipboard for images | `edit/selection.ts:65-85` | M4f |

### 5.5 Pages, layers, paper

| Feature | Exact behaviour | Web source | M |
| --- | --- | --- | --- |
| Layers | add above the active one, rename, show/hide (not saved), pick active, delete (confirm; the last layer is replaced by an empty one), move up/down; tools work on the active layer | `edit/structure.ts:65-190`, `ui/LayerPanel.tsx` | M4i |
| Page actions | insert before/after, duplicate, delete (confirm; refused on the only page), move up/down; all undo | `edit/structure.ts:205-275` | M4i |
| Inserted page | copies the current page's size; copies a solid or pixmap background; on a PDF page inserts lined white | `edit/structure.ts:190-217` | M4i |
| Page jump | "3 / 12": tap the number, type, Return | `ui/Toolbar.tsx` (`PageJump`) | M4b |
| Page sidebar | left drawer of thumbnails; tap jumps; current page ringed; per-page menu; drag to reorder; multi-select delete/move *(planned on web, R7.1–7.2)* | `GOODNOTES_AUDIT.md` R7 | M4j |
| Paper templates | Blank, Lined, Ruled, Graph, Dotted in white or yellow, and "Same as this page"; remember the last choice *(planned on web, R7.3)*. The renderer must already draw plain, lined, ruled, graph, dotted, staves, isometric with `config`. | `render/background.ts:54-359` | M2d (draw), M4j (picker) |

### 5.6 PDF

| Feature | Exact behaviour | Web source | M |
| --- | --- | --- | --- |
| PDF backgrounds | `type="pdf"` pages show the PDF page; lookup order in 4.3; a missing PDF asks the user to pick it | `App.tsx:195-212`, PRD | M3a |
| New from PDF | one page per PDF page, PDF page sizes, `domain="absolute"` | `format/create.ts:22-37` | M3a |
| Scanned PDFs | image-only pages must show at every zoom with bounded memory | `PROGRESS.md` "iPad canvas-memory cap", `e2e/scanned-pdf.pw.ts` | M3a |
| Opening progress | "Loading the PDF…", then page 1 shows at once (on iOS page sizes are cheap to read, so all pages are sized up front on a background queue) | `App.tsx:217-226` | M3a |
| Sharp at any zoom | tiles at full `zoom × screen scale` for the visible area | `PROGRESS.md` Round 4 | M1c, M3a |
| Export PDF | flattened: original PDF page as vectors, paper as vectors, strokes as vectors (highlighter multiply), text as real text, images; hidden layers left out | `export/pdf.ts:379-398` | M3b |
| Print | system print sheet with the exported PDF | `export/deliver.ts` | M3b |
| Share | share sheet for the `.xopp` and for the PDF | `export/deliver.ts` | M3b |

### 5.7 Gestures and view

| Gesture | Exact behaviour | Web source | M |
| --- | --- | --- | --- |
| One-finger pan with momentum | system `UIScrollView` (the web copies iOS's 0.998 per ms) | `ui/momentum.ts:8` | M1c |
| Pinch zoom about the fingers | system; re-tile 140 ms after it ends | `Viewer.tsx:120` | M1c |
| Zoom limits, fit width | max 8; min about 3 page-widths; Fit width button; buttons step × 1.2 | `ui/zoom.ts:3-17`, `Viewer.tsx:2498-2500` | M1c, M4b |
| Two-finger tap = undo | rules in 2.6 | `ui/palm.ts:23-30, 87-99`, `Viewer.tsx:2143-2156` | M4f |
| Three-finger tap = redo | same | same | M4f |
| Three-finger pinch out = paste, in = copy | spread ratio > 1.3 paste, < 0.75 copy | `Viewer.tsx:929-946` | M4f |
| Three-finger swipe left = undo, right = redo | centroid moved > 70 pt sideways and more than twice the vertical move | `Viewer.tsx:939-944` | M4f |
| Palm rejection | section 2.6 | `ui/palm.ts` | M1e |
| Tool switch never moves the page | options float over the page as a pill; the size slot keeps its width | `PROGRESS.md` Round 3 | M4b |
| Hardware keyboard | P pen, H highlighter, E eraser, S or V select, T text, A shapes, ⌘Z / ⇧⌘Z, ⌘= ⌘− ⌘0, ⌘S, ⌘C/X/V, Delete, `?` list; never while typing | `Viewer.tsx:197-217` | M4b |

The system's own three-finger editing gestures are turned off on the canvas (`editingInteractionConfiguration = .none`) so they do not fire twice.

### 5.8 Toolbar and small touches

| Item | Behaviour | Web source | M |
| --- | --- | --- | --- |
| Bar order | ‹ Documents, File menu, tools (pen, highlighter, eraser, shapes, text, LaTeX, select, ruler toggle), colour button + palette pop-up, size control, presets, undo, redo, cloud status, page jump, zoom − / % / +, Fit width, title, hide ▾ | `ui/Toolbar.tsx` | M4b |
| 44 pt targets, landscape and portrait | at narrow widths show 3 colours + 3 sizes, then hide the presets | `PROGRESS.md` Round 6.3 | M4b |
| Hide toolbar | remembered, pref `xournal-toolbar-hidden` | `prefs.ts:23` | M4b |
| File menu | Open, Save .xopp, Export PDF, Print, Insert image, Paste image, Finger draws, Squiggle to erase, Hold to snap, Stabiliser, Shortcuts, Pages group, Layers | `Viewer.tsx` (file menu, about `:2715-2790`) | M4b |
| Options pill per tool | eraser modes; select rectangle/lasso + Paste; shape list; highlighter shapes; text fonts | `Viewer.tsx` (options row, about `:2600-2680`) | M4b |
| Undo/redo buttons | disabled when empty | `ui/Toolbar.tsx` | M1d |
| Cloud status chip | "Not in cloud – Save to cloud", "Saving…", "Saved to cloud · 2 min ago", "Offline – will sync" | `ui/CloudStatus.tsx`, `cloud/savedAgo.ts` | M5d |
| Dark mode | follows the system (library and chrome; pages stay paper) | `PROGRESS.md` library gaps | M6b |
| Native extras | Pencil double-tap and squeeze, hover ring, haptic tick on snap and on undo gesture | — | M4a, M6b |

### 5.9 Library, sync, access

| Feature | Exact behaviour | Web source | M |
| --- | --- | --- | --- |
| Access | signed out: local use only. Signed in: `rpc("xournal_access_role")` returns a role string (member), null (not authorised screen with sign-out), or an error ("couldn't check access", retry). Fails closed. | `cloud/useAccess.ts:12-24`, `supabase/migrations/20261119180000_xournal_fortify_access.sql` | M5b |
| Tables | `xournal_notebooks` (id, owner_id, title, xopp_path, pdf_path, page_count, updated_at, created_at, version, folder_id, starred, thumb_path, opened_at, trashed_at), `xournal_folders` (id, owner_id, parent_id, name, color, created_at, updated_at) | `supabase/migrations/*`, `cloud/supabaseStore.ts` | M5b |
| Bucket and paths | private bucket `xournal-notebooks`; `<uid>/<notebookId>/<version>.xopp` (`application/gzip`), `<uid>/<notebookId>/background.pdf`, `<uid>/<notebookId>/thumb.png`; upload with upsert; 100 MB limit | `cloud/paths.ts:8-32`, `cloud/types.ts:116-121`, `cloud/supabaseStore.ts:165-172` | M5a, M5b |
| Versioned save | insert when never saved; else update only `where version = base`, new object at `version + 1`; if the server moved on, keep both: insert ours as "Title (copy)" and tell the user | `cloud/sync.ts:20-49, 93-146` | M5a |
| Library fields never touch `version` | title, folder, star, cover, opened, trashed | `cloud/libraryPatch.ts`, `cloud/types.ts:33-45` | M5a |
| Offline queue | one pending save per notebook, original base version kept, limit 8, drained in order, stops at the first network failure | `cloud/queue.ts:31-62`, `cloud/sync.ts:166-223` | M5a, M5d |
| Autosave | local file 2 s after an edit (native); cloud: backup timer 10 minutes from the first edit after a save, plus at once on going to the background and on leaving the editor; manual Save now | `cloud/scheduler.ts:16-47`, `cloud/useCloud.ts:324-350` | M5d |
| First cloud save | a local file is not uploaded on its own; the chip offers "Save to cloud"; after that it autosaves | `PROGRESS.md` iPad pass | M5d |
| Library screen | sidebar (Documents, Recents, Favourites, folder tree, Trash), breadcrumb, title search, sort, grid or list (remembered), collapses in portrait | `library/LibraryScreen.tsx`, `library/Sidebar.tsx`, `library/logic.ts` | M5c |
| Folders | nested, coloured, create/rename/move/delete (delete moves its contents up first), drag a notebook onto a folder, Move dialog | `library/logic.ts:60-145`, `library/MoveDialog.tsx` | M5c |
| Notebook actions | open, rename, duplicate, star, move, trash, restore, delete forever (removes storage objects then the row); select mode | `library/NotebookCard.tsx`, `library/ContextMenu.tsx`, `cloud/supabaseStore.ts:232-249` | M5c |
| Trash | `trashed_at`; anything trashed more than 30 days is deleted on load | `library/logic.ts:7, 147-163` | M5c |
| Covers | page 1 at about 240 pt × screen scale (max 2); uploaded on the first save, at most once a minute, and on leaving the editor; shown from signed URLs cached on disk by id + `updated_at`; a notebook with no cover shows a page with its initial | `library/thumbnails.ts:9-10`, `library/logic.ts:8, 165-174` | M5c, M5d |
| New / import | New blank, New from PDF, Import `.xopp` (+ PDF) | `library/LibraryScreen.tsx` | M2c, M3a, M5c |
| Opening progress | "Downloading…" with bytes, then "Opening…" | `cloud/openDocument.ts`, `App.tsx` | M5d |
| Leaving the editor | ‹ Documents waits for the pending save, writes a cover if due, then shows the library | `PROGRESS.md` "Document library" | M5d |
| Offline | library shows what is on this device with an Offline chip; rename/delete need the network | `PROGRESS.md` | M5c, M5d |
| Signed-out landing | Open a file, Google sign-in, Recent on this device | `library/Landing.tsx` | M2c, M5b |
| Deep link | web `?notebook=<uuid>` → `xournal://notebook/<uuid>` | `PROGRESS.md` Phase C | M5d |
| Local cache | the web keeps 4 notebooks + 1 PDF; native keeps everything opened, with a 2 GB cap, oldest first | `cloud/queue.ts:31-33` | M5d |

Not in scope (same as the web's non-goals, PRD): audio recording, plugins, real-time collaboration, compass/set-square. Web backlog items not yet built anywhere (search, outline, bookmarks, laser, tape, zoom window, stickers, document tabs) are listed in M7 as optional.

---

## 6. Milestones

Order follows impact: (1) ink canvas and pen feel, (2) `.xopp` round trip, (3) PDF backgrounds, (4) tools and gestures, (5) library and sync, (6) polish. Each block is one agent session. "Files" are the main new files; names may be adjusted but keep the folders.

Every block ends with the standard finish (top of this document). UI tests run only through `scripts/uitest.sh`.

### M0 — Scaffolding

- **Goal**: an empty app that builds, a package that tests on macOS, and scripts that respect the machine.
- **Files**: `project.yml`, `Config/App.xcconfig`, `Config/Secrets.xcconfig.example`, `Packages/XoppKit/Package.swift` (4 library targets, 4 test targets, each with one trivial test; `Fixtures` as a `.copy` resource), `App/XournalApp.swift` + `App/RootView.swift` (a label), `App/Resources/Assets.xcassets` (placeholder icon, accent colour), `AppUITests/SmokeTests.swift` (launches, finds the label), `AGENTS.md`, `docs/PROGRESS.md`, `docs/LATENCY.md` (empty template), and the scripts below. Copy `../xournal-web/fixtures/public/*` (688 KB) into `Packages/XoppKit/Tests/Fixtures/public/`.
- **Scripts**:
  - `scripts/test.sh` — `swift test --package-path Packages/XoppKit -j 4 "$@"`. Uses `--scratch-path "/Volumes/Regular Files/XcodeStorage/xournal-ios/spm"` when that volume is mounted; otherwise refuses to run under 5 GB free on `/System/Volumes/Data`.
  - `scripts/build-app.sh` — `xcodegen generate` then `xcodebuild -project Xournal.xcodeproj -scheme Xournal -destination 'generic/platform=iOS Simulator' -jobs 4 -quiet build CODE_SIGNING_ALLOWED=NO`. Boots nothing.
  - `scripts/sim-guard.sh` — exits non-zero (after waiting up to 10 minutes, checking every 30 s) if `pgrep -fl "playwright|chrome-headless"` finds anything, if another `xcodebuild` is running, if any simulator is already booted, or if free space is under 3 GB.
  - `scripts/uitest.sh [-only-testing:…]` — runs the guard, then `xcodebuild test -scheme Xournal -destination 'platform=iOS Simulator,name=iPad Pro 11-inch (M5)' -jobs 4 -parallel-testing-enabled NO`, and always ends with `xcrun simctl shutdown all` (shell `trap`).
  - `scripts/make-secrets.sh` — writes `Config/Secrets.xcconfig` from `../xournal-web/.env.local` (host only, see 3.2); prints only "written".
  - `scripts/gen-goldens.sh` — placeholder that explains the plan in 3.5; filled in M1a and M2b.
- **Acceptance**: `scripts/test.sh` green (4 tests); `scripts/build-app.sh` succeeds; `git status` shows no `.xcodeproj`, no secrets; `scripts/uitest.sh` smoke test passes once (the only simulator boot in M0).
- **iPad check**: none.

### M1a — Core types and the stroke builder (pure Swift)

- **Goal**: models, numbers, and everything that turns pen samples into a stored stroke, with undo.
- **Files** (`XoppCore`): `Xml/XmlNode.swift` (types only; the parser is M2a), `Model/{Rgba,Matrix,Elements,Layer,Page,Background,XoppDocument}.swift`, `Format/NumberFormat.swift`, `Format/StrokeXml.swift` (`strokeToNode`, `formatStrokeWidth`, `formatLineStyle`), `Format/Create.swift` (blank lined document built as nodes), `Ink/StrokeBuilder.swift` (`Sample`, `StrokeDraft`, `begin`, `extend`, `finish`, `fountainPressure`, `sampleTime`), `Ink/Stabilizer.swift`, `Edit/Edit.swift` (`Edit`, `Piece`, apply/revert, `insertStroke`, `editingLayer`), `Edit/History.swift`.
- **Approach**: port `ink/strokeInput.ts`, `ink/stabilizer.ts`, `format/strokeXml.ts`, `format/numberFormat.ts`, `edit/document.ts` (insert path), `edit/history.ts`. Fill `scripts/gen-goldens.sh` for stroke-builder and stabiliser vectors (at least: a pressured stroke with width jumps, a dot, a zero-pressure tail, light and strong stabiliser runs with times).
- **Acceptance** (`swift test`): ports of `ink/strokeInput.test.ts`, `ink/stabilizer.test.ts`, `edit/history.test.ts` (stroke cases); golden vectors equal within 1e-9; `formatXoppNumber` cases (0, −0, 1e-5, 12345678.9, 0.1 + 0.2, 595.275591); a stroke's node has the attribute order `tool, color, width, capStyle` and the right width list.
- **iPad check**: none.

### M1b — Stroke painter and wet-ink planner (Core Graphics, macOS-testable)

- **Goal**: draw any stroke into a `CGContext` exactly like the web; draw a growing stroke with constant work.
- **Files** (`XoppRender`): `Stroke/StrokeContour.swift` (port of `render/contour.ts`), `Stroke/StrokePainter.swift` (port of `render/stroke.ts`), `Wet/WetInkPlanner.swift` + `Wet/WetInkRenderer.swift` (port of `ink/wetInk.ts`: baked index, stale box, tail, older runs that cross the region, padding by the widest width × 1.35), `Page/BitmapContext.swift` (helpers to make an RGBA context at a scale and read pixels), `Tiles/TileGrid.swift` (pure maths: tiles for a rect at a scale, tile ↔ page rect), test helper `PixelCompare.swift`.
- **Approach**: page-point coordinates with y down (flip the context once). Highlighter multiply via `ctx.setBlendMode(.multiply)` and alpha 0.47. Filled highlighter boxes go through an off-screen mask as in `stroke.ts:73-94`.
- **Acceptance** (`swift test`): ports of `ink/wetInk.test.ts` and `render/appendStroke.test.ts` ideas: (1) 600 samples → every frame's draw touches at most K + new + predicted points plus crossing runs; (2) incremental result vs one full draw of the same stroke differs < 0.5 % of pixels in the stroke box, for a pen pressure stroke and for a highlighter; (3) a 2 pt horizontal line at scale 2 is 4 px tall at its middle; (4) yellow highlighter over mid-grey gives the multiply colour (± 2); (5) butt/square/round caps and a dash pattern produce the expected covered lengths; (6) drawing a stroke on top of a rendered page equals re-rendering the page with the stroke last (< 0.1 %); (7) `TileGrid` cases.
- **iPad check**: none.

### M1c — Canvas shell: scroll, zoom, tiled pages

- **Goal**: a scrolling, zooming, multi-page view that shows committed content sharply at any zoom.
- **Files** (`App/Canvas`): `CanvasViewController.swift`, `DocumentScrollView.swift` (layout, fit width, zoom limits from `ZoomMath` in `XoppCore/Gesture/ZoomMath.swift`, a port of `minimumZoom`/`clampZoom`), `PageView.swift`, `TileLayerController.swift`, `PageRasterizer.swift` (serial queue, cancellation, budgets), `PagePreviewStore.swift`; (`XoppRender/Page`) `PageRenderer.swift` (`render(snapshot, region, scale, into:)`: for now plain/lined paper + strokes), `PageSnapshot.swift`; (`App/Debug`) `PerfCounters.swift`, `DebugBridge.swift` (the `xw-debug` element, `-xwUITest`).
- **Approach**: section 2.5. The document for this milestone is made in code: 5 A4 lined pages with a few generated strokes. Page indicator label ("2 / 5") from the page nearest the viewport centre. Disable implicit layer animations on tiles.
- **Acceptance**: `swift test` — `ZoomMath` port of `ui/zoom.test.ts` (limits only), `PageRenderer` renders the generated page identically twice. UI test — launch with `-xwUITest 1`; scroll to the last page (indicator says 5 / 5); pinch out; after the settle, `xw-debug` reports tile scale = zoom × screen scale and tile count ≤ visible tiles + margin; `fullRepaints` does not rise while scrolling inside mounted pages.
- **iPad check**: scroll feels like any iOS list (momentum, bounce); pinch keeps the content under the fingers; text-size lines stay sharp at 300 % after a short settle; no white pages when flinging through 5 pages; rotate the iPad and the page re-fits.
- **Rules from the M1b review**: `Page` and `Layer` are mutable and not `Sendable`, so `PageSnapshot` is built on the main thread (page size, background, revision, and each visible layer's `[Element]` array, which is a cheap copy) and the queue only ever sees the snapshot. One `BitmapContext` per tile render, made and dropped on the queue; `StrokePainter` keeps no state. A result is thrown away if the page's revision moved on. Cull strokes per tile with `stroke.bounds` grown by half the widest width (× 1.42 for square caps) plus 1 px: the box is of the points only. `TileGrid.tiles` does not know the page size, so cap columns and rows at the page edge and clip edge tiles. Tile layers sit on whole device pixels. No `CATiledLayer`. Counters are bumped from the queue, so they need a lock or atomics. Raster tokens are pruned when a tile is cancelled. Previews prefetch ± 3 pages.

### M1d — Wet ink and the input pipeline

- **Goal**: draw with pen and highlighter; strokes land without a blink; undo and redo.
- **Files** (`App/Canvas`): `StrokeGestureRecognizer.swift`, `InkInputPipeline.swift` (touch samples → page-point `Sample`s → `StrokeBuilder` → wet surface → commit → `History`), `WetInkView.swift` (+ `WetInkSurface` protocol), `CommitCoordinator.swift` (append to tiles, fall back to tile re-render); (`App/Toolbar`) `MiniToolbar.swift` (pen, highlighter, 3 sizes, a few colours, undo, redo — replaced in M4b); (`App/Debug`) `Replay.swift` + two replay files (handwriting line, long 1 000-point stroke).
- **Approach**: section 2.3 steps 1–5 without pressure and stabiliser (constant width for now). Clamp points to the page where the stroke began. Scroll recognisers off while drawing. `canUndo`/`canRedo` are published only when they flip.
- **Rules from the M1c review**: `WetInkView` is a viewport-sized sibling above the scroll view at screen scale, never inside the zoomed content view. Its geometry comes from `pageView.frame`, `zoomScale` and `contentOffset` at pen-down. Tile records carry `imageRevision`; `syncTiles` compares it, and `appendStroke` stamps the new revision on every record, including tiles the stroke did not touch. Pen-up order is model edit (revision + 1) → `appendStroke` → clear the wet overlay, inside one `CATransaction` with actions disabled, then `sync(.settled)`. If `appendStroke` returns false, re-render the crossed tiles (at most four synchronously) and keep the wet ink until they land. `sync` does not re-tile while the pen is down.
- **Rules from the M1b review**: `WetInkPlanner.frame` moves its state forward when it plans, not when the pixels are drawn. So `frame` is called once per `draw(_:)`, inside it; the touch handler only asks for the rectangle (a non-mutating `peekRegion`) and calls `setNeedsDisplay`. `draw(_:)` hands its own dirty rect to the planner as a rectangle the frame must cover, because UIKit may clear more than the planner asked for. Read `draft.points` inside `draw(_:)` and never store it: a second owner makes the next sample copy the whole stroke. Wet highlighter (accepted M1b deviation): painted opaque in the wet layer, the layer is multiplied at 0.47 once (`compositingFilter = "multiplyBlendMode"`, opacity 0.47); check that on a real iPad. Add a third replay file: dense shading back and forth, 1 500 points, where crossing runs are the cost.
- **Acceptance**: UI tests — (1) with Finger draws on, a drag adds 1 stroke (`xw-debug`); undo → 0; redo → 1; (2) replay "long stroke": `wetFullRedraws ≤ 1`, `incrementalCommits` +1, `fullRepaints` +0; (3) replay 20 strokes: `incrementalCommits` +20, `tileRenders` +0; (4) highlighter replay over a dark stroke, then force a re-render of the tile: the debug bridge's pixel hash of that tile is unchanged (append = full repaint). `swift test` stays green.
- **iPad check**: write a full line of small handwriting: ink stays under the nib, no gaps, no blink when the pen lifts, nothing moves when the palm rests; highlighter looks the same while drawing and after; undo/redo buttons work; a 20-second scribble does not slow down.

### M1e — Pen feel: pressure, stabiliser, palm, hover, latency numbers

- **Goal**: it feels right with a real Pencil, and we have numbers.
- **Files**: `App/Canvas/PencilSampling.swift` (force → pressure, estimated-property updates), `App/Canvas/PalmGuardController.swift`, `App/Canvas/HoverController.swift`, `XoppCore/Gesture/PalmGuard.swift` (port of `ui/palm.ts`), `XoppCore/Prefs/PrefKeys.swift`, `App/Debug/LatencyHUD.swift`, `App/Tools/ToolState.swift` (pen type, stabiliser, finger draws, pen seen), settings rows in the mini toolbar's menu; write the protocol and the first numbers into `docs/LATENCY.md`.
- **Approach**: sections 2.4, 2.6, 2.7. Predicted touches drawn as the tail, with the real pen position first when the stabiliser is on (`PROGRESS.md` Round 6.1).
- **Acceptance**: `swift test` — port of `ui/palm.test.ts` (every rule as table rows). UI tests — replay with force values: fountain saves a width list inside `[0.35, 1.35] × width`, ball saves one width (read back through the debug bridge's last-stroke XML); replay "touch pans 30 pt then pen lands within 100 ms": scroll offset is back where it started and exactly one stroke exists; with pen-seen set, a finger drag pans and adds no stroke; stabiliser setting survives a relaunch.
- **iPad check** (the important one): light, medium and heavy pressure give a clear but not extreme width change with the fountain pen; ball pen is even; Light stabiliser removes jitter without lag; rest the palm first, then write: the page does not drift or zoom; a finger still scrolls right after hovering the pen; draw fast lines and do the camera test of 2.7 against GoodNotes and the web app; record all numbers.

### M2a — Read `.xopp`

- **Goal**: parse every fixture into the model.
- **Files** (`XoppCore`): `Xml/XmlParser.swift`, `Format/Gzip.swift`, `Format/Numbers.swift`, `Format/Color.swift`, `Format/ModelParser.swift` (all element kinds, backgrounds, both file versions), `Format/ModelSignature.swift`.
- **Approach**: section 4.3 "Reading". Byte-based parser. Image payloads are not copied or decoded at parse time.
- **Acceptance** (`swift test`): all 12 fixtures parse; per-fixture counts (pages, layers, element kinds) match numbers produced by the web (goldens); ports of the parsing cases in `format/roundtrip.test.ts` and `format/elementXml.test.ts`; `scanDoubles` and colour cases; malformed input (unclosed tag, bad gzip) throws a clear error; parsing a generated 20 MB document (100 pages × 500 strokes + a 5 MB image payload) takes under 1.5 s in release mode (`swift test -c release`, one perf test).
- **iPad check**: none.

### M2b — Write `.xopp`, round trip, edits in the tree

- **Goal**: lossless save; edits change only what they touch.
- **Files** (`XoppCore`): `Xml/XmlSerializer.swift`, `Format/ElementXml.swift` (text, link, image, teximage nodes), `Format/XoppWriter.swift` (page-level cache, 4.4), `Edit/DocumentEdits.swift` (rest of `edit/document.ts`: `insertElements`, `replaceElement`, content indexes that skip `<timestamp>`), `Format/DocumentIO.swift` (`read(data)`, `write(document) -> Data`); finish `scripts/gen-goldens.sh` (writes `expected.xml` per fixture and edit-case goldens); `scripts/xournalpp-check.sh`.
- **Acceptance** (`swift test`): section 4.5 items 1–4 for all 12 fixtures; a stroke inserted between existing elements lands at the same child index the web gives; undo after save restores the original XML byte for byte.
- **iPad check**: none.

### M2c — Document session, Files, local library

- **Goal**: open, edit, autosave and share real `.xopp` files on the device.
- **Files** (`App/Session`): `DocumentSession.swift` (model, history, dirty flag, autosave timer), `LocalStore.swift` (Application Support `/Notebooks/<id>/{doc.xopp, background.pdf, meta.json, thumb.png}`), `ImportController.swift` (document picker, "Open in", drag in), `ShareController.swift`; (`App/Library`) `LocalLibraryScreen.swift` (plain grid of local notebooks, New blank, Import; replaced by M5c), `Info` document types in `project.yml`.
- **Approach**: section 4.4. Opening a `.xopp` with a PDF background that is not found shows a "pick its PDF" prompt (the page is blank white until M3a).
- **Acceptance**: UI tests — New blank → draw → leave → reopen: the stroke is there; import the bundled `strokes` fixture → page count matches; Save/share produces a file that `XoppCore` reads back equal (checked in-app through the debug bridge). `swift test` — `LocalStore` path and metadata logic that is pure.
- **iPad check**: AirDrop a `.xopp` from the Mac → "Open in Xournal" works; edit; share it back; open in desktop Xournal++: identical, new strokes present; kill the app mid-edit and reopen: nothing lost beyond the last 2 s.

### M2d — Draw everything: text, images, formulas, paper

- **Goal**: every element and paper style renders like Xournal++.
- **Files** (`XoppRender`): `Text/FontMap.swift` (Pango font string → Core Text font; Sans → Helvetica, Arial, Serif → Times New Roman, Bradley Hand Bold, fallbacks), `Text/PangoMetrics.swift` (the table at `render/text.ts:25-31`), `Text/TextPainter.swift` (lines, wrap, align, matrix), `Text/TextMeasure.swift`, `Image/ImageDecoder.swift` (PNG/JPEG via ImageIO, PDF payload via `CGPDFDocument`, size sniffing as `edit/geometry.ts:166-212`), `Image/ImageCache.swift`, `Image/ImagePainter.swift` (matrix or legacy frame), `Background/PaperPainter.swift` (port of `render/background.ts`: plain, lined, ruled, graph, dotted, staves, isometric, `config` keys), `Background/PixmapBackground.swift`; extend `PageRenderer` (layers in order, hidden layers skipped).
- **Acceptance** (`swift test`): render compare against `ref/` for `strokes`, `layers`, `pages`, `text-fileversion-4`, `latex-fileversion-4`, `image-fileversion-4`, `linebreaksLatex`, `links-fileversion-5`. First run records the numbers in `PROGRESS.md`; targets: stroke-only fixtures ≤ 1 %, image and formula ≤ 2 %, text ≤ 5 %. Then lock each threshold at measured + 0.5. Text box origin within 1 px of the reference ink box. Each paper style has a small structural test (line spacing, margin line colour).
- **iPad check**: open a marked script with red typed comments, ticks and formulas (owner's own file): text sits where Xournal++ puts it, Bradley Hand shows as handwriting, formulas are crisp when zoomed.

### M3a — PDF backgrounds

- **Goal**: annotate PDFs, including long and scanned ones, within a fixed memory budget.
- **Files** (`XoppRender/Pdf`): `PdfDocumentHandle.swift` (opens from a file URL, serial queue, page sizes from the crop box with rotation, re-opens itself after every 40 page renders to flush Core Graphics' internal cache), `PdfBackdropRenderer.swift` (whole page to an image under the pixel cap; region render for deep zoom), `PdfLookup.swift` (the lookup order); (`App`) `BackdropStore.swift` (budget, pinning while visible), "New from PDF" and "pick its PDF" flows, opening progress overlay; `XoppCore/Format/Create.swift` gains `documentFromPdf`.
- **Approach**: section 2.5 "Backdrop". All PDF work off the main thread, inside `autoreleasepool`. Skip the full-resolution region path when model page and PDF page sizes differ by more than 0.5 pt (`render/detail.ts:170`); stretch the backdrop instead.
- **Acceptance** (`swift test`, PDFs generated in the test with Core Graphics): page count and sizes read correctly (incl. a rotated page and mixed sizes); `documentFromPdf` XML equals the web's for the same sizes; a 60-page generated PDF renders page 30 correctly; a "scanned" PDF (each page one 2480 × 3508 image) renders 20 pages in a loop with peak memory growth under 150 MB (measured with `task_info`); region render equals the matching crop of a full render (< 0.5 %). UI test — New from PDF with a bundled 3-page PDF: 3 pages, draw on page 2, relaunch, still there.
- **iPad check**: open a 100+ page exam PDF and a scanned script: first page appears quickly; fling to the end without white pages or a crash; zoom to 400 % on small print: sharp after the settle; draw on a scanned page: no blink; memory in Xcode's gauge stays flat while paging.

### M3b — PDF export, print, covers

- **Goal**: flattened PDF out; thumbnails for later use.
- **Files** (`XoppRender/Export`): `PdfExporter.swift` (`CGContext` PDF: per page draw the PDF page or paper, then layers through the same painters; text as real text), `Thumbnailer.swift` (page → PNG at a width); (`App`) Export PDF, Print (`UIPrintInteractionController`), share actions, "Preparing PDF…" state.
- **Acceptance** (`swift test`): port the spirit of `export/pdf.test.ts`: page count; hidden layers left out; exported page rasterised at 72 dpi vs direct render < 1 %; exported file for a text page contains selectable text (extract with `CGPDFScanner` or PDFKit); a highlighter over text still shows the text (multiply); export of the scanned test PDF is under 1.5 × the source size. UI test — Export PDF produces a share sheet.
- **iPad check**: export a marked script, open in Files and in Preview on the Mac: looks the same, ticks (✔ ✘) are real characters, file size sensible; print preview shows all pages.

### M4a — Eraser, squiggle, Pencil double-tap

- **Files**: `XoppCore/Ink/Eraser.swift` (port of `ink/erase.ts`), `XoppCore/Edit/EraseEdits.swift` (`eraseAt`, `edit/document.ts:168-218`), `XoppCore/Ink/Squiggle.swift`, `XoppCore/Geometry/ElementBox.swift` (port of the box functions in `edit/geometry.ts`), `App/Canvas/EraserController.swift` (ring layer, hover ring, one history step per drag, dirty-tile re-render), squiggle hook in `InkInputPipeline`, `App/Canvas/PencilInteractionController.swift`.
- **Acceptance** (`swift test`): ports of `ink/erase.test.ts`, `edit/eraseCost.test.ts`, `ink/squiggle.test.ts` ("mmm", "www", zigzag underline stay ink); eraser-split golden vectors. Erasing half a stroke, then save, matches the web's XML for that edit (plan 4.5 item 4). UI tests — replay a stroke then an eraser pass through its middle in standard mode → 2 strokes; whole-stroke mode → 0; undo restores 1; replay squiggle over two strokes → both gone, squiggle not kept, one undo brings both back.
- **iPad check**: ring follows the nib and shows on hover; erasing dense writing stays smooth; scribble-out works on a word but not when writing "mmm"; Pencil double-tap switches to the eraser and back (per the system setting).

### M4b — Full toolbar, presets, prefs, keyboard

- **Files** (`App/Toolbar`): `EditorToolbar.swift`, `ToolButtons.swift`, `ColorPopover.swift`, `SizeControl.swift`, `PenPresetsBar.swift`, `OptionsPill.swift`, `FileMenu.swift`, `PageJumpField.swift`, `ZoomControls.swift`, `Icons.swift` (redraw the web's SVG icons from `ui/icons.tsx` as SwiftUI shapes or use close SF Symbols), `KeyCommands.swift`; `XoppCore/Prefs/Presets.swift` (port of `storedPresets`/`presetsToPref`).
- **Approach**: section 5.8. Look: copy sizes, spacing and colours from `ui/viewer.css`. The options pill floats; nothing in the bar changes height or width when the tool changes.
- **Acceptance**: `swift test` — port of `ui/prefs.test.ts`. UI tests (port of `e2e/presets.pw.ts`) — set colour slot 2 to red and size slot 2 to 1.4, relaunch, tap both, draw → last stroke is `#ff0000ff`, width 1.4; switching pen → eraser → select → pen never changes the page's on-screen position and adds 0 tile renders; hide toolbar persists; in portrait at 744 pt width nothing overlaps.
- **iPad check**: every button is easy to hit in landscape and portrait; long-press a preset opens its editor; with a keyboard attached, P/H/E/S/T/A and ⌘Z work and do nothing while typing in a text field.

### M4c — Hold-to-snap and the Shapes tool

- **Files**: `XoppCore/Ink/Recognizer.swift` (port of `ink/recognize.ts`), `XoppCore/Ink/Shapes.swift` (port of `ink/shapes.ts`), `App/Canvas/HoldToSnapController.swift`, `App/Canvas/ShapeToolController.swift` (drag shapes, spline taps), highlighter shape modes.
- **Acceptance** (`swift test`): ports of `ink/recognize.test.ts`, `ink/shapes.test.ts`; golden vectors for 6 rough inputs (line, circle, ellipse, rectangle, triangle, an "S" that must stay ink). UI tests (ports of `e2e/hold-shape.pw.ts`, `e2e/shapes.pw.ts`) — replay a rough circle with a 600 ms rest → one stroke with 73 points and no width list; a 300 ms rest → raw stroke kept; rectangle tool drag → 5-point closed stroke.
- **iPad check**: draw a wobbly line, circle, rectangle and triangle and hold: each snaps clean, with a small haptic tick; normal handwriting pauses never snap; arrows and axes look right; spline ends on a double-tap.

### M4d — Ruler

- **Files**: `XoppCore/Ink/Ruler.swift` (port of `ink/ruler.ts`), `App/Canvas/RulerView.swift` (body with cm ticks, knob, labels), `App/Canvas/RulerController.swift` (move, turn, edge lock for pen and highlighter).
- **Acceptance** (`swift test`): port of `ink/ruler.test.ts`. UI test — toggle ruler, replay a wobbly stroke starting 5 pt above the edge → saved stroke is a 2-point line along the edge, offset by half the width; a stroke starting 40 pt away is freehand.
- **iPad check**: the ruler spans 15 cm of an A4 page (about 71 % of its width) and its ticks match the page scale; turning snaps at 15° steps; lines hug the edge on both sides.

### M4e — Select: lasso, rectangle, action bar

- **Files**: `XoppCore/Geometry/HitTest.swift` (rest of `edit/geometry.ts`), `XoppCore/Edit/Selection.swift` (port of `edit/selection.ts`), `XoppCore/Edit/Transform.swift` (port of `edit/transform.ts`), `App/Canvas/SelectionController.swift` (modes, handles, live sprite for move/resize/rotate, drop on another page), `App/Toolbar/SelectionActionBar.swift`.
- **Approach**: section 5.4. At drag start render the selected elements once into a sprite, re-render the tiles without them once, then move/scale/rotate the sprite layer; commit on release as one history step.
- **Acceptance** (`swift test`): ports of `edit/selection.test.ts`, `edit/rotate.test.ts`, the hit-test cases; scale by 2 doubles a stroke's box and widths and a text's size. Moving an image keeps its `<attachment>` child. Rotated text writes `matrix` and legacy `x`/`y`; non-rotated text stays byte-equal to the web. UI tests (port of `e2e/tools2.pw.ts` select parts) — rectangle-select a stroke, drag 50 pt → saved points shifted by the drag; `tileRenders` rises once at drag start and once at the end, not per move; Duplicate adds one element; Delete then undo restores it.
- **iPad check**: lasso a word and drag: the ink moves with the finger; resize and rotate feel direct; recolour works on ink and text; drag a selection onto the next page.

### M4f — Multi-finger commands, clipboard, images

- **Files**: `XoppCore/Gesture/TouchCommands.swift` (pure classifier: tap rules from `ui/palm.ts:87-99`, three-finger pinch/swipe thresholds from `Viewer.tsx:929-946`), `App/Canvas/MultiTouchCommandRecognizer.swift`, `App/Session/ClipboardService.swift` (in-app elements + a private pasteboard type holding their XML + a PNG for other apps; reads images from the system pasteboard), `App/Tools/ImageInsertController.swift` (Photos picker, Files, paste; `createImage` port of `edit/objects.ts:27-48`).
- **Acceptance** (`swift test`): classifier table tests (ratio 1.31 → paste, 0.74 → copy, dx −71 with dy 10 → undo, dx 71 → redo, dx 71 with dy 40 → nothing; tap rules incl. the 1 s pen-quiet rule and the 40–500 pt spread). UI tests (port of `e2e/three-finger.pw.ts`, driven through the replay hook with multi-touch samples) — two-finger tap undoes one stroke; three-finger tap redoes; three-finger swipe left undoes; select → three-finger pinch in → pinch out → element count +N. Insert a bundled PNG → one `<image>` at the view centre, selected.
- **iPad check**: two-finger tap undo and three-finger tap redo are reliable and never fire while writing with the palm down; three-finger pinch copy/paste works; paste a screenshot from another app; insert a photo and resize it.

### M4g — Text tool

- **Files**: `App/Tools/TextToolController.swift` (tap to place, tap to edit), `App/Tools/TextEditorOverlay.swift` (a `UITextView` placed on the page, scaled with zoom, same font, size and colour), `XoppCore/Edit/Objects.swift` (`createText`), font and size options in the pill.
- **Acceptance** (`swift test`): text node has the attribute order of `format/elementXml.ts:31-49`; empty text produces no edit. UI tests — tap, type "Hello", Return, "there", tap away → one `<text>` with `x`/`y` at the tap and a newline in the body; tap it again → editor shows the same text; clear it → element removed, one undo restores. Run `scripts/xournalpp-check.sh` on a saved sample (ink origin within 1 px of our render).
- **iPad check**: the on-screen keyboard does not shove the page oddly; the typed text does not shift when editing ends; fonts and sizes apply; Scribble (handwriting into the field) works.

### M4h — LaTeX

- **Files**: `XoppLatex/LatexRenderer.swift` (source → SwiftMath display → `CGImage` at 3× + PNG bytes + natural size; error text on failure), `App/Tools/LatexDialog.swift` (source field, live preview, Insert / Update), `createTexImage` in `XoppCore/Edit/Objects.swift` (port of `edit/objects.ts:50-73`).
- **Approach**: section 3.3. Payload is a PNG; frame is `left/top/right/bottom + natural_size` as the web writes. Size on the page: natural pixel size ÷ render scale, so a formula has the same height as the web's at the same font size (compare with `latex/raster.ts`).
- **Acceptance** (`swift test`): `x^{2}`, a fraction, a square root, an aligned pair of equations and `\text{…}` render non-empty with sensible sizes; an unknown command returns an error, not a crash; the node round-trips; saved sample passes `xournalpp-check.sh`. UI test — open the dialog, type `x^{2}`, Insert → one `<teximage text="x^{2}">`; tap it → dialog shows `x^{2}`.
- **iPad check**: type a few real formulas from an H2 Maths answer; preview updates as you type; inserted formula is crisp at 400 %; file opens with the formula in desktop Xournal++ and on the web.

### M4i — Layers and page actions

- **Files**: `XoppCore/Edit/Structure.swift` (port of `edit/structure.ts`: layers and pages), `App/Tools/LayerPanel.swift`, page actions in the File menu, confirm dialogs, relayout after structural undo.
- **Acceptance** (`swift test`): port of `edit/structure.test.ts`. Adding a layer and inserting a page, then save, match the web's XML for those edits (plan 4.5 item 4). UI tests (port of the B3 e2e checks) — add a layer, name it "Marks", hide layer 1 → its ink disappears from the tiles; saved file has 2 layers, `name="Marks"`, no visibility attribute; insert page after a PDF page → lined white page of the same size; delete page, undo, redo; page indicator follows.
- **iPad check**: drawing goes to the active layer; hiding a layer is instant; page insert/duplicate/delete/move behave and undo cleanly.

### M4j — Page sidebar and paper templates

- **Files**: `App/Tools/PageSidebar.swift` (lazy list of thumbnails from `PagePreviewStore`, current page ring, per-page menu, drag reorder, multi-select), `XoppCore/Edit/Structure.swift` additions (`movePages`, `deletePages`, `insertTemplatePage`), `App/Tools/TemplatePicker.swift`.
- **Approach**: `GOODNOTES_AUDIT.md` Round 7. One thumbnail render at a time on the rasteriser queue at low priority; a page's thumbnail refreshes when its `revision` changes.
- **Acceptance** (`swift test`): `movePages`/`deletePages` with undo/redo restore exact order; each template writes `<background type="solid" style="…">` that round-trips. UI tests — open the sidebar on a 20-page document: at most 12 thumbnail renders; tap thumbnail 15 → indicator 15; drag 3 above 1 → saved order 3, 1, 2; undo → 1, 2, 3; add a Graph page → grid pixels present.
- **iPad check**: sidebar opens instantly on a 100-page PDF; thumbnails fill in as you scroll; drag reorder feels natural; new Dotted and Graph pages look right in white and yellow.

### M5a — Sync rules (pure Swift, no network)

- **Files** (`XoppSync`): `Types.swift` (`NotebookMeta`, `FolderMeta`, patches, `SaveRequest`, `SaveOutcome`, `CloudStore`, `NotebookDirectory` protocols; constants bucket, content types, 100 MB), `Paths.swift`, `SavePlanner.swift` (`planCloudSave`, `saveCloudNotebook`, `conflictCopyTitle`, `conflictMessage`, `titleFromFilename`), `Queue.swift` (`enqueueSave`, `settleQueue`, `runQueuedSaves`, `isOfflineError`), `SaveScheduler.swift`, `LibraryLogic.swift` (port of `library/logic.ts`), `LibraryPatch.swift`, `SavedAgo.swift`, test double `InMemoryStore.swift`.
- **Acceptance** (`swift test`): ports of `cloud/sync.test.ts`, `cloud/libraryPatch.test.ts`, `cloud/savedAgo.test.ts`, `cloud/saveSnapshot.test.ts` (the parts without a browser), `library/logic.test.ts`.
- **iPad check**: none.

### M5b — Supabase client, sign-in, access gate

- **Files** (`App/Cloud`): `SupabaseClientProvider.swift` (reads Info.plist; nil when not configured), `AuthController.swift` (Google OAuth via `ASWebAuthenticationSession`, return URL `xournal://auth-callback`, session kept in the keychain by the SDK), `AccessStore.swift` (states local / checking / member / denied / unavailable from `rpc("xournal_access_role")`), `SupabaseStore.swift` (implements `NotebookDirectory`: the queries listed in `cloud/supabaseStore.ts`, storage upload/download with progress/list/remove, signed URLs), `AccessGateView.swift`; add `supabase-swift` to `project.yml`; run `scripts/make-secrets.sh`.
- **Approach**: read `../studysznIOS/Studyszn/Services/OAuthWebAuthSession.swift` (read-only) for the working sign-in pattern in this Supabase project. Tests never call Supabase.
- **Acceptance**: `scripts/build-app.sh` with and without `Secrets.xcconfig`; unit tests in the app's test bundle (or pure parts moved to `XoppSync`) for row ↔ `NotebookMeta` mapping (snake_case columns, null handling as `cloud/supabaseStore.ts:40-75`) and for the access state machine with a fake RPC. UI test — with no secrets the landing shows "Open a file" and no crash.
- **Owner step before the iPad check**: add `xournal://auth-callback` to the Supabase Auth redirect allow-list (dashboard).
- **iPad check**: Google sign-in returns to the app; an approved student account lands in the library; an unapproved account sees the not-authorised screen with Sign out; airplane mode at launch shows the local library, not a spinner.

### M5c — Library screen

- **Files** (`App/Library`): `LibraryStore.swift`, `LibraryScreen.swift`, `LibrarySidebar.swift`, `NotebookCard.swift`, `FolderCard.swift`, `MoveDialog.swift`, `CoverLoader.swift` (signed URL → disk cache keyed by id + `updated_at`), context menus, select mode, search/sort bar, `LandingView.swift`; replaces `LocalLibraryScreen`.
- **Approach**: section 5.9. Copy layout, spacing and colours from `library/library.css` and the screenshots in `../xournal-web/docs/screenshots/`. Local-only notebooks appear in the same grid with a "not in cloud" badge.
- **Acceptance**: UI tests with an in-memory directory (launch flag `-xwLibraryPreview 1`, the twin of the web's `?library=preview`; port of `e2e/library.pw.ts`): grid shows, new folder, move a notebook into it, breadcrumb, grid/list toggle persists, star shows in Favourites, trash and restore, search filters by title.
- **iPad check**: the same account shows the same notebooks, folders, stars and covers as xournal.studyszn.com; drag a notebook onto a folder; portrait collapses the sidebar; dark mode looks right.

### M5d — Open, save and sync notebooks

- **Files** (`App/Cloud`): `CloudSession.swift` (link between a `DocumentSession` and a notebook row: base version, dirty, phase), `SyncEngine.swift` (scheduler wiring, drain queue on reconnect via `NWPathMonitor`, background task on app background), `PendingSaveStore.swift` (queue on disk), `NotebookDownloader.swift` (progress, cache with 2 GB cap), `CoverUploader.swift`, `CloudStatusChip.swift`, conflict alert, deep link handler.
- **Approach**: section 5.9 rows "Versioned save" to "Local cache". Read the edit generation before serialising, as `cloud/useCloud.ts` does, so an edit made during an upload marks the document dirty again.
- **Acceptance**: `swift test` — engine tests against `InMemoryStore` with a fake clock and a fake network flag: edit → 10 min → one save; background → immediate save; offline edit ×3 → one queued item with the original base version → online → one upload; server moved on → "Title (copy)" inserted, original untouched, message set; leaving the editor waits for the save. UI test — preview library: open a notebook, draw, back to library → cover changed, "Saved" state seen.
- **iPad check**: draw on the iPad, open the same notebook on the web: strokes there; edit on the web, reopen on the iPad: there; edit the same notebook on both while the iPad is offline, reconnect: a "(copy)" appears and nothing is lost; background the app right after writing, then check the web; open a 50 MB notebook: progress shows, then page 1.

### M6a — Speed and memory hardening

- **Goal**: prove the budgets on worst cases; decide the Metal question.
- **Work**: Instruments (Time Profiler, Allocations) on a real iPad for: a 300-page scanned PDF, a page with 5 000 strokes, a notebook with 60 formulas and 20 photos; fix what shows up (bounds culling, image downsampling to the tile's pixel size, backdrop budget, tile queue priorities, launch time under 1 s to the library). Memory-warning handler. If the M1e gate failed: build `MetalWetInkSurface` (triangle-strip strokes with round caps, 4× MSAA, same commit path) behind `WetInkSurface`.
- **Acceptance**: `swift test` perf cases (release): tile render of a 5 000-stroke page region under 20 ms; eraser pass over 5 000 strokes with a miss reads 0 points; save of a 100-page document re-serialises only the edited page (counter). UI test: open the generated 200-page PDF, jump to page 200, draw, `fullRepaints` +0. `docs/LATENCY.md` updated with final numbers.
- **iPad check**: repeat the camera latency test; 10 minutes of real note-taking on the 300-page PDF with no hitch, no memory warning in the console, battery and heat reasonable.

### M6b — Look and small touches

- **Work**: side-by-side pass against the web app at the same sizes (bar heights, icon weights, pill, popovers, library cards); app icon and launch screen; dark mode; haptics (snap, undo gesture, reorder); empty states and error messages worded like the web; VoiceOver labels on every control (same labels as the web's `aria-label`s, which the UI tests already use as identifiers); Stage Manager / Split View resizing; pointer and trackpad (scroll, pinch, hover states); Settings sheet gathering the toggles; first-run tip sheet (gestures list from `Viewer.tsx:207-217` plus the finger gestures).
- **Acceptance**: UI test screenshots at 1366 × 1024, 1180 × 820, 820 × 1180 and 744 × 1133 attached to `PROGRESS.md`; every toolbar control has an accessibility label; all earlier UI tests still pass.
- **iPad check**: owner compares with the web app and GoodNotes and lists anything that feels off; fix list goes back into this milestone.

### M6c — Release prep

- **Work**: signing with the owner's team (`Signing.local.xcconfig`), privacy manifest, Photos usage string, export-compliance flag, TestFlight build, a short tester note. Universal link for `https://xournal.studyszn.com/?notebook=<id>` (needs an `apple-app-site-association` file on the web host — owner/other repo).
- **Acceptance**: archive builds; TestFlight install opens, signs in, syncs.

### M7 — Optional extras (only if asked)

From the web's backlog (`GOODNOTES_AUDIT.md` Rounds 9–11), none exist on the web yet: find in PDF text and typed text (PDFKit text), PDF outline, bookmarks, laser pointer, tape, "highlighter only" eraser, shape fill, zoom window, saved elements, recent-document switcher. Native-only ideas: scan paper into a notebook with the document camera.

---

## 7. Machine constraints (paste into every agent brief)

```
MACHINE RULES — this is a 16 GB Mac that shut down twice on 19–20 Nov 2026. Follow these exactly.

1. One heavy thing at a time, machine-wide: one simulator, one Xcode build, one browser. Never start
   a second xcodebuild, never boot a second simulator, never run tests in parallel.
2. Before booting a simulator or running UI tests, run:  pgrep -fl "playwright|chrome-headless"
   If anything is listed, another job is using a browser: wait (check every 30 s) until it is gone.
   scripts/uitest.sh does this for you (scripts/sim-guard.sh). Only run UI tests through that script.
3. Disk: the internal disk has about 3 GB free. Check with:  df -g /System/Volumes/Data
   Do not boot a simulator under 3 GB free. DerivedData is symlinked to an external SSD
   (/Volumes/Regular Files/...), but simulators cannot run from the SSD, so they use internal space.
   Do not download simulator runtimes, do not create new simulator devices, do not clear caches.
4. Prefer `scripts/test.sh` (swift test on macOS) for all model, format, geometry, render and sync logic.
   It needs no simulator. Use `scripts/build-app.sh` (compiles for the simulator, boots nothing) to
   check the app builds. Boot a simulator only for the milestone's XCUITests, once, at the end.
5. Always pass `-jobs 4` to xcodebuild and `-j 4` to swift build/test (the scripts do).
6. Shut the simulator down when done:  xcrun simctl shutdown all   (scripts/uitest.sh does it on exit).
   Do not leave Simulator.app or Xcode open.
7. Never run anything in ../xournal-web that starts a browser (`npm run visual`, playwright). You may
   read its source. You may run `scripts/gen-goldens.sh` (Node only, no browser).
8. Never commit secrets. The Supabase host and publishable anon key come from xournal-web's .env.local
   (VITE_SUPABASE_URL / VITE_SUPABASE_ANON_KEY) into the gitignored Config/Secrets.xcconfig, written by
   scripts/make-secrets.sh. Never print them, never paste them into code, logs, tests or docs.
9. Never read, copy or mention ../xournal-web/fixtures/private/ (student data). Use only the public
   fixtures already copied into Packages/XoppKit/Tests/Fixtures/public/.
10. Never hand-edit the .xcodeproj. Edit project.yml and run `xcodegen generate` (/opt/homebrew/bin/xcodegen).
11. If a command hangs or the machine feels slow (swap), stop, shut down the simulator, and report
    instead of retrying in a loop.
```

---

## 8. Risks and how each is reduced

| Risk | Why it matters | How we reduce it |
| --- | --- | --- |
| **Pen latency is not at GoodNotes level** | the whole point | Measured in M1e, before any tool work, with the HUD and the 240 fps camera test against GoodNotes on the same iPad (2.7). Constant-cost wet draw, predicted tail, nothing else on the main thread. Wet surface sits behind a protocol so a Metal version can replace it in M6a without touching the rest. |
| **Wet ink and committed ink differ at pen lift** | a visible "pop" on every stroke | One painter for both; tiles at exactly `zoom × screen scale`; append in the same transaction that clears the wet view. Pixel-equality tests in M1b and a tile-hash test in M1d. |
| **`.xopp` fidelity** (files change in Xournal++) | teachers' marked scripts must survive | Tree-keeping design ported from the web, which already round-trips 0.000 % on ink. Byte-equal XML against the web's own output for every fixture; golden vectors for every edit kind; `xournalpp-check.sh` against the installed desktop app in M2b, M4g, M4h. |
| **Pencil pressure differs from the web** | same file would look thinner or thicker depending on the device used | Same curve and thresholds; M1e iPad check compares a stroke drawn natively and one drawn in Safari on the same iPad; adjust only the force → 0…1 mapping, never the stored rules. |
| **Large or scanned PDFs exhaust memory** | crashes mid-lecture | PDF opened from disk, rendered on one queue in `autoreleasepool`, handle re-opened every 40 renders, backdrops under a pixel cap and a byte budget, tiles only for the visible area, everything dropped on a memory warning. Memory-growth test in M3a, Instruments pass in M6a. |
| **Text does not land where Xournal++ puts it** | typed marking comments shift | Port the Pango baseline rule and metric table; Core Text is the same engine Xournal++ uses on the Mac; render compare with a 1 px origin check in M2d. Glyph anti-aliasing differences are accepted (the web has them too). |
| **SwiftMath lacks a command a teacher uses** | a formula cannot be edited on the iPad | Existing formulas always show from the stored image. On a render error keep the old image and show the message. Collect failures during the M4h iPad check and decide then. |
| **Agents cannot fake a Pencil in tests** | pen behaviour would go untested | Replay hook feeding recorded samples through the real pipeline, counters instead of timings, and the per-milestone iPad checklist for feel. |
| **The simulator cannot be used freely** (RAM, 3 GB disk) | agents stall or crash the Mac | Nearly all logic in the package under `swift test`; compile checks boot nothing; one guarded UI-test run per milestone; section 7 in every brief. |
| **The web app keeps changing** (lasso, sidebar in progress) | parity target moves | Line numbers are hints; each milestone re-reads the listed web files first. Items planned but not built on the web are built from the audit's spec and marked as such. |
| **Supabase limits and costs** | every cloud save stores a whole new `.xopp` object | Keep the web's 10-minute backup rhythm plus save on background/leave; never save an unchanged document; respect the 100 MB limit with a clear message. Old version objects are handled the way the web handles them (check `cloud/supabaseStore.ts` at M5b). |
| **Sign-in setup** | OAuth return fails | Same pattern as the existing iOS app in this project; owner adds the redirect URL before the M5b iPad check. |
| **iPadOS 17 cannot be tested here** | only the newest simulator is installed | `#available` checks at compile time; owner tries one older iPad before release (M6c). |
| **Main-thread save hitch on huge notebooks** | a pause every 2 s of idle | Page-level serialisation cache (4.4); gzip and file write off the main thread; counter test in M6a. |

---

## 9. Owner decisions and steps

1. App name and bundle id (`com.studyszn.xournal`, "Xournal" assumed).
2. Apple developer team id for `Config/Signing.local.xcconfig` (needed from M1c to run on the iPad).
3. Add `xournal://auth-callback` to Supabase Auth redirect URLs (before M5b's iPad check).
4. After M1e: run the camera latency test (about 15 minutes) so the Core Graphics vs Metal question is settled early.
5. Confirm iPadOS 17 as the oldest supported version, or raise it to 18 if every student iPad already runs 18 or later.
