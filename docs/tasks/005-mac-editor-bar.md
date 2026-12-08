# 005 — Mac editor bar (toolbar), tool popovers, colour picker with hex

Phase 9, Lead M. Needs cards 002 (app shell), 003 (canvas: `ViewportState`, `CanvasViewController`) and PR #129
(`Mac/Document/EditorState.swift`) merged. This card fills `EditorViewController.barContainer` with the Kallio
editor bar from UI_SPEC §5 (desktop sizes) and adds the tool option popovers. It does not draw ink (card 004 does).

> **The "Amendments" section at the end of this card overrides any rule above that it contradicts.**

## Shared rules (read first)
- Clean-room rule: read only this repo's current working tree, the files named here, `kallio-qa/UI_SPEC.md` and
  public Apple documentation. Never open Xournal++ or Rnote source, the `kallio-notes-macos`, `-linux`, `-windows`
  forks, any folder named `kallio-qa/wt/macos*`, `wt/linux*`, `wt/windows*`, `wt/ios*`, or
  `~/Desktop/All Repos/xournal-ios`. Never read git history before commit `f164ddf`.
- Work only in your clone (path in the task message). Branch from `origin/master`.
- Every build, test and app run goes through the queue, in the foreground:
  `"/Volumes/Regular Files/Repos/kallio-qa/bin/kallio-heavy" <label> <command...>`. DerivedData only under
  `/Volumes/Regular Files/Repos/kallio-qa/tmp/` (path in the task message). Quit the app inside the same command.
- `project.yml` + `xcodegen generate`, never the `.xcodeproj`. No licence files, no secrets. Commit only your paths
  (`git add <paths>`), no `git stash`. End commits with the trailer in the task message.

## Files
| File | What |
|---|---|
| `Mac/Toolbar/BarIcon.swift` | SwiftUI view drawing one `KallioIcon` |
| `Mac/Toolbar/BarButton.swift` | the 32×32 toolbar button style |
| `Mac/Toolbar/BarColors.swift` | SwiftUI `Color`s from `KallioPalette` for light and dark |
| `Mac/Toolbar/BarLayout.swift` | pure function: which optional items fit a width (tested) |
| `Mac/Toolbar/EditorBar.swift` | the bar (`struct EditorBar: View`) |
| `Mac/Toolbar/InkPopover.swift` | pen / highlighter options |
| `Mac/Toolbar/ColorPickerView.swift` | palette grid + hex field + system colour well |
| `Mac/Toolbar/HexColor.swift` | hex text parsing (tested) |
| `Mac/Toolbar/EraserPopover.swift`, `SelectPopover.swift`, `ShapesPopover.swift`, `MorePopover.swift`, `ZoomPopover.swift`, `PageChip.swift` | the other popovers and the page field |
| `Mac/Toolbar/BarMenus.swift` | the `File` and `Share` button menus (`NSMenu`) |
| `Mac/Document/EditorState.swift` | add `var canUndo = false`, `var canRedo = false`, `var barHidden: Bool` (rule 13) |
| `Mac/App/KallioActions.swift` | add `shareAsPDF`, `exportForXournal` (optional `@objc` methods like the others) |
| `Mac/Document/EditorViewController.swift` | host the bar, own `EditorState`, implement tool and bar actions |
| `MacTests/BarLayoutTests.swift`, `MacTests/HexColorTests.swift` | tests |

## Types and signatures
```swift
// BarIcon.swift — draws KallioEditor's icon paths. The paths are y-down, like SwiftUI.
struct BarIcon: View {
    let icon: KallioIcon
    var side: CGFloat = 20
    // body: Canvas { ctx, size in let rect = CGRect(origin: .zero, size: size)
    //   ctx.stroke(Path(icon.path(in: rect)), with: .foreground,
    //              style: StrokeStyle(lineWidth: icon.lineWidth(forSide: size.width), lineCap: .round, lineJoin: .round))
    //   if let fill = icon.fillPath(in: rect) { ctx.fill(Path(fill), with: .foreground) } }.frame(width: side, height: side)
}

// BarButton.swift
struct BarButton<Label: View>: View {
    var active = false            // accent chip (UI_SPEC accent, on-accent icon)
    var enabled = true
    var help: String              // tooltip, e.g. "Undo (⌘Z)"
    var action: () -> Void
    @ViewBuilder var label: () -> Label
}

// BarLayout.swift
struct BarLayout: Equatable {
    var showFavourites: Bool      // the inline 3 colours | 3 sizes
    var showFind: Bool
    var showShare: Bool
    var showPageChip: Bool
    static func fit(width: CGFloat) -> BarLayout
}

// HexColor.swift
enum HexColor {
    /// "2f62e6", "#2F62E6", " #2f62e6 " → Rgba(47, 98, 230); "#2f62e" / "zzzzzz" / "" → nil.
    static func parse(_ text: String) -> Rgba?
    /// Rgba(47, 98, 230) → "#2F62E6" (upper case, alpha ignored).
    static func format(_ color: Rgba) -> String
}

// EditorBar.swift
struct EditorBar: View {
    @Bindable var state: EditorState
    var viewport: ViewportState
    /// Sends an action selector up the responder chain: NSApp.sendAction(selector, to: nil, from: nil).
    var send: (Selector) -> Void
    var goToPage: (Int) -> Void           // 0-based page index
    var showFileMenu: (NSView?) -> Void   // pops BarMenus.fileMenu under the File button
    var showShareMenu: (NSView?) -> Void
}
```

## Behaviour (numbered rules)
1. **Size.** The bar is exactly 44 pt high and never changes height. Buttons 32×32 pt, corner radius 8, 4 pt
   spacing, 8 pt between groups, 10 pt padding left and right. Icon side 20 pt. Background `bar`, bottom hairline
   `line` (already drawn by card 002's container; don't draw a second one).
2. **Colours (UI_SPEC §3)** from `KallioPalette` (`import KallioEditor`): button idle = transparent with icon `ink`;
   hover = `buttonHover`; active tool = `accent` fill with `onAccent` icon; disabled = icon at 35 % opacity.
   `BarColors` resolves light or dark from `@Environment(\.colorScheme)`.
3. **Order (UI_SPEC §5), three zones in one `HStack`:**
   - Left: `Notes` (icon `.documents`, sends `toggleNotesPanel:`), `Pages` (`.pages`, `togglePagesSidebar:`,
     hidden when `viewport.isWhiteboard`), `File` (`.menu`, opens the File menu, rule 11).
   - A flexible `Spacer`.
   - Centre: Pen `.pen`, Highlighter `.highlighter`, Eraser `.eraser`, Shapes `.shapes`, Text `.text`, Select
     `.lasso`, More `.moreTools`; then the favourites slot (rule 6); then Undo `.undo` (`undo:`, enabled =
     `state.canUndo`), Redo `.redo` (`redo:`, enabled = `state.canRedo`).
   - A flexible `Spacer`.
   - Right: page chip (rule 8) or, on a whiteboard, a Fit to content button `.fitContent` (sends
     `zoomFitWidth:`); the zoom button (rule 9); Find `.find` (`showFind:`); Share `.share` (rule 11).
   Tooltips: `Notes (⌥⌘1)`, `Pages (⌥⌘2)`, `File`, `Pen`, `Highlighter`, `Eraser`, `Shapes`, `Text`, `Select`,
   `More tools`, `Undo (⌘Z)`, `Redo (⇧⌘Z)`, `Go to page`, `Zoom`, `Find (⌘F)`, `Share`, `Fit to content`.
4. **Tool clicks (UI_SPEC §5.4).** Clicking a tool calls `state.click(tool)`: the first click selects it, a click
   on the active tool toggles its popover (`state.toolPopoverOpen`). The popover is a SwiftUI `.popover` attached to
   that tool's button, `arrowEdge: .bottom`; it closes on Escape and on a click outside (SwiftUI's default
   `.transient` behaviour) and then sets `toolPopoverOpen = false`. Text has no popover yet.
5. **More tools.** Its popover lists `LaTeX formula` (sets `state.tool = .latex`), `Laser pointer`
   (`state.tool = .laser`), and a `Ruler` toggle (`state.rulerOn.toggle()`), each a row with its icon (`.latex`,
   `.laser`, `.ruler`) and title. When `state.tool` is `.latex` or `.laser`, the More button shows that tool's icon
   with the active chip (UI_SPEC §5.2). One click on More always opens its popover.
6. **Favourites (inline).** Shown only when `BarLayout.showFavourites` is true AND the tool is pen or highlighter;
   for any other tool an empty frame of the same width keeps the row from shifting (when `showFavourites` is true).
   Content: the first 3 colours of `state.inkPresets` as 18 pt circles, a 1 pt × 18 pt `line` divider, the 3 sizes
   as dots (diameter `4 + 2.2 × size` pt for the pen, `4 + 0.45 × size` pt for the highlighter, capped at 16 pt). The
   colour equal to `state.inkColor` has a 2 pt `ring` outline; the size equal to `state.inkWidth` (within 0.001)
   sits on a `buttonHover` circle. Click a colour → `state.setInkColor`; click a size → `state.setInkWidth`.
7. **Pen and highlighter popover** (`InkPopover`, width 260): a row of all 5 preset colours, a row of the 3 preset
   sizes, a `Width` slider over the tool's range (`penWidthRange` or `highlighterWidthRange`, step from the range)
   with the value as text (`String(format: "%.2f", width)`), a line-style segmented picker with
   `LineStyle.allCases` labelled `Solid`, `Dashed`, `Dash-dot`, `Dotted` (use `label`), and for the pen only a
   segmented `Ball pen` / `Fountain pen` (`state.penType`). Then `ColorPickerView`. Right-click (or ⌃-click) on a
   preset colour or size offers `Set to current` (replaces that preset slot with the current colour / width).
8. **Page chip.** A 36 pt wide text field showing `viewport.currentPage + 1`, then a muted ` / N` label
   (`viewport.pageCount`). Return parses an integer; 1…N calls `goToPage(n - 1)`; anything else puts the current
   number back. The field has a `btn` background, radius 6.
9. **Zoom button.** Shows `"\(viewport.zoomPercent)%"` (monospaced digits, 52 pt wide). Its popover: `−`
   (`zoomOut:`), `+` (`zoomIn:`), `Fit width` (`zoomFitWidth:`; on a whiteboard titled `Fit to content`),
   `100%` (`zoomActualSize:`).
10. **Eraser popover:** a radio group `Whole stroke` (`.stroke`) / `Split stroke` (`.standard`) bound to
    `state.eraserMode`, and a checkbox `Highlighter only` bound to `state.eraserHighlighterOnly`.
    **Select popover:** `Lasso` / `Rectangle` bound to `state.selectLasso`. **Shapes popover:** one row per
    `ShapeOption` in XoppCore's `shapes` array (`XoppCore.shapes`, in `Ink/Shapes.swift`) (labels `Line`, `Arrow`, `Double arrow`, `Rectangle`,
    `Circle`, `Ellipse`, `Coordinate system`, `Spline`), bound to `state.shapeKind`; the chosen row has a checkmark.
11. **File and Share menus** (`BarMenus`, `NSMenu` popped under the button with
    `menu.popUp(positioning: nil, at: NSPoint(x: 0, y: button.bounds.height + 4), in: button)`; items target `nil`
    so the responder chain validates them):
    - File: `New` (`newDocument:`), `New Whiteboard` (`newWhiteboard:`), `Open…` (`openDocument:`), separator,
      `Insert Page After` (`insertPageAfter:`), `Duplicate Page` (`duplicatePage:`), `Delete Page` (`deletePage:`),
      `Paper Style…` (`choosePaperStyle:`), `Layers…` (`showLayers:`), separator, `Find…` (`showFind:`),
      `Hide Toolbar` (`toggleEditorBar:`), separator, `Settings…` (`showSettings:`).
    - Share (UI_SPEC §10 order and hints as each item's `toolTip`): `Share as PDF` (`shareAsPDF:`, tip `Your pages
      with your writing on them`), `Print` (`printDocument:`, `Send your pages to a printer`), `Save a copy`
      (`saveDocumentTo:`, `Keep a backup of this notebook on your device`), `Export for Xournal++`
      (`exportForXournal:`, `The .xopp file`).
12. **Responsive.** `BarLayout.fit(width:)` with the bar's own width: `showFavourites = width >= 1024`,
    `showFind = width >= 720`, `showShare = width >= 680`, `showPageChip = width >= 620`. Read the width with a
    `GeometryReader` around the bar. Nothing may clip or wrap at any width from 560 to 2000 pt.
13. **Hide toolbar.** `EditorState.barHidden` starts from UserDefaults `prefToolbarHidden` (`"1"` = hidden) and
    saves back. `EditorViewController.toggleEditorBar(_:)` toggles it; when hidden the bar container's height
    constraint becomes 0 (the canvas takes the space) and the View menu item reads `Show Toolbar`, else `Hide
    Toolbar` (`validateMenuItem`).
14. **Hosting.** `EditorViewController` owns one `EditorState` and puts `NSHostingView(rootView: EditorBar(...))`
    in `barContainer` (pinned to all four edges). It implements the Tools menu actions:
    `selectPenTool:` → `.pen`, `selectHighlighterTool:` → `.highlighter`, `selectEraserTool:` → `.eraser`,
    `selectShapesTool:` → `.shape`, `selectTextTool:` → `.text`, `selectSelectTool:` → `.select`,
    `selectLaserTool:` → `.laser`, `insertLatex:` → `.latex`, `selectRulerTool:` → toggles `rulerOn`; menu items show
    a checkmark for the active tool (`validateMenuItem`, `item.state = .on`). `goToPage` calls the canvas
    controller's `reveal(page:)`.

## Tests
- `BarLayoutTests`: width 1300 → all four true; 1024 → favourites true; 1023 → favourites false, find true;
  719 → find false, share true; 679 → share false, page chip true; 619 → page chip false.
- `HexColorTests`: `"2f62e6"` → (47,98,230); `"#2F62E6"` → same; `" #2f62e6 "` → same; `"#2f62e"` → nil;
  `"zzzzzz"` → nil; `""` → nil; `"#2f62e6ff"` → nil; `format(Rgba(r: 47, g: 98, b: 230))` → `"#2F62E6"`;
  `format(Rgba(r: 0, g: 0, b: 0))` → `"#000000"`.

## Screenshots (look at every one; fix clipping before the PR)
If card 003's smoke/bench harness has a screenshot option, use it; otherwise add `-kallioShot <out.png>` to
`LaunchArgs`: open the given file like `-kallioSmoke`, set the window content to the size from
`-kallioSize WxH`, force the appearance from `-kallioAppearance light|dark` (`NSApp.appearance`), wait 1.5 s,
render `window.contentView` with `bitmapImageRepForCachingDisplay` + `cacheDisplay`, write the PNG, quit.
Shoot `App/Resources/Sample/doc.xopp` at 1024×700 and 1728×1080, light and dark (4 images), plus one at 1024×700
with the pen popover open (`-kallioOpenPopover pen`), into
`/Volumes/Regular Files/Repos/kallio-qa/reports/phase9-shots/mac/005-*.png`.

## Build and test commands (through the queue; `H`, `DD` from the task message)
1. `KALLIO_DD="$DD" "$H" mac-build scripts/build-mac.sh`
2. `"$H" mac-test xcodebuild -project Xournal.xcodeproj -scheme KallioMac -destination 'platform=macOS'
   -derivedDataPath "$DD" -jobs 4 test -only-testing:KallioMacTests/BarLayoutTests -only-testing:KallioMacTests/HexColorTests -only-testing:KallioMacTests/EditorStateTests`
3. The five screenshots, each one queued command.
4. iPad build: `"$H" ipad-build xcodebuild -project Xournal.xcodeproj -scheme Xournal -destination
   'generic/platform=iOS Simulator' -derivedDataPath "$DD" -jobs 4 -quiet build CODE_SIGNING_ALLOWED=NO`

## Done means
All commands pass, the screenshots show the whole bar unclipped in both themes, one PR `Mac: editor bar and tool
popovers (card 005)` with the screenshot paths in the body, ending with
`🤖 Generated with [Claude Code](https://claude.com/claude-code)`. Don't merge.

## Do not touch
`Mac/Canvas/` (except reading `ViewportState`), `Mac/Sidebar/`, `Packages/`, `App/`, licence files. No drawing.

## Amendments (card check, binding)
C1. **API names.** `KallioIcon.lineWidth(forSide:)` is static. The page-chip background is `KallioPalette.button`
    (the Swift names are `bar, surface, pop, canvasDesk, libraryBackground, ink, muted, button, buttonHover, line,
    accent, onAccent, ring, danger, page`). `Rgba` needs labels: `Rgba(r: 47, g: 98, b: 230)`. Shapes:
    `ForEach(XoppCore.shapes, id: \.id)`. Line styles in this order: `[LineStyle.solid, .dash, .dashdot, .dot]`
    (not `allCases`). `PenType` and `EraserMode` are not `CaseIterable`: list their options explicitly.
    `saveDocumentTo:` is `NSSelectorFromString("saveDocumentTo:")`. Add to `KallioActions`:
    `@objc optional func shareAsPDF(_ sender: Any?)` and `@objc optional func exportForXournal(_ sender: Any?)`.
C2. **EditorState additions** (in `Mac/Document/EditorState.swift`): `func setInkStyle(_ style: LineStyle)`,
    `func setInkPresetColor(at index: Int, _ color: Rgba)`, `func setInkPresetSize(at index: Int, _ size: Double)`
    (each writes the pen or highlighter property by `tool`, so `save()` runs); `var canUndo = false`,
    `var canRedo = false` (card 004 sets them; they stay false here); `var barHidden: Bool { didSet { save() } }`
    loaded in `init` as `string(prefToolbarHidden) == "1"` and saved as `"1"`/`"0"`. `setInkColor` stores
    `opaque(color)`; swatch selection compares `opaque(a) == opaque(b)` (XoppCore `opaque`). Add tests for the three
    setters to `EditorStateTests`. InkPopover binds width and style with `Binding(get:set:)` through these setters.
C3. **Colour picker.** `struct ColorPickerView: View { let color: Rgba; let onPick: (Rgba) -> Void }`: a grid of
    `XoppCore.paletteColors` (20 pt swatches, 1 pt `line` border so White shows in light mode, tooltip = name), a hex
    `TextField` that shows `HexColor.format(color)` and re-syncs when `color` changes, commits on Return through
    `HexColor.parse` (invalid → red border and the old value comes back), and a SwiftUI `ColorPicker("Custom",
    selection:, supportsOpacity: false)` whose value converts with
    `NSColor(c).usingColorSpace(.sRGB)` → `Rgba` (alpha 255); a nil conversion is ignored.
C4. **HexColor** is written from scratch (don't call XoppCore's `hexToColor`, `parseHexInput` or `colorToHex`):
    trim whitespace, drop one optional leading `#`, require exactly 6 ASCII hex digits, format with
    `String(format: "#%02X%02X%02X", r, g, b)`.
C5. **Files also changed:** `Mac/Document/EditorWindowController.swift` (C8, C11), `Mac/Support/LaunchArgs.swift` and
    `Mac/App/AppDelegate.swift` (C10).
C6. **Popover toggle race.** Each tool's `.popover(isPresented:)` uses `Binding(get: { state.tool == tool &&
    state.toolPopoverOpen }, set: { if !$0, state.tool == tool { state.toolPopoverOpen = false;
    lastDismiss = CACurrentMediaTime() } })`; a click on the same active tool within 0.2 s of `lastDismiss` does
    nothing (the outside-click dismissal already closed it). Text has no `.popover`; its button sets
    `state.tool = .text` directly. More and Zoom use their own local `@State` flags; choosing LaTeX or Laser closes
    the More popover; the Ruler row shows `BarIcon(icon: .check)` when `state.rulerOn`.
C7. **Buttons.** `.buttonStyle(.plain)`, `.contentShape(RoundedRectangle(cornerRadius: 8))` over the full 32×32, hover
    via `.onHover`, no hover fill when disabled. Favourites: always render the same view and hide it with
    `.opacity(isInk ? 1 : 0).allowsHitTesting(isInk)` (no guessed placeholder width). Slider: no `step:` argument
    (macOS draws a tick per step); quantise to the range's step in the setter.
C8. **Responder chain.** `EditorWindowController.supplementalTarget(forAction:sender:)` also returns
    `editorViewController` for `toggleEditorBar:` and the tool selectors (`selectPenTool:` … `selectRulerTool:`,
    `insertLatex:`), so they work when focus is in a sidebar or the bar is hidden. `EditorViewController` declares
    `NSMenuItemValidation` explicitly; every tool item gets `state = (matches ? .on : .off)`; `selectRulerTool:` uses
    `rulerOn`. Menu actions set `state.tool` directly (never `click`). Before sending `undo:`/`redo:` from the bar, and
    after the page chip commits or cancels, make the canvas document view first responder again.
C9. **File/Share menus need an AppKit anchor.** A tiny `MenuAnchor: NSViewRepresentable` in `.background` of the
    File and Share buttons gives a weak `NSView` reference; its view overrides `isFlipped { true }` and
    `hitTest(_:) { nil }`. Pop with `menu.popUp(positioning: nil, at: NSPoint(x: 0, y: anchor.bounds.height + 4),
    in: anchor)`.
C10. **Screenshots.** Flags: `-kallioShot <docPath> <out.png>` plus optional `-kallioSize WxH`,
    `-kallioAppearance light|dark`, `-kallioOpenPopover pen`. When `-kallioShot` is present, the untitled window and
    the smoke run are skipped (`applicationShouldOpenUntitledFile` false; `AppDelegate` calls
    `LaunchArgs.runShotIfRequested()` in Debug and Release). Sequence: open the document, `showWindows`, then
    `setContentSize(W×H)` (after showing, because the frame autosave name restores an old size), set
    `NSApp.appearance`, after 0.5 s open the popover if asked, at 2.0 s capture, write, close documents (change
    counts cleared) and terminate. Capture: create the parent folder; draw into a `CGContext` at the backing scale:
    `contentView.layoutSubtreeIfNeeded(); contentView.displayIfNeeded();` render
    `window.contentView!.superview!.layer` (the theme frame, so the title bar is included) with `render(in:)`, then
    composite each visible `window.childWindows` / popover window's `contentView?.superview?.layer` at its offset
    relative to the main window frame. (`cacheDisplay` misses layer-only content and popovers.)
C11. **Layout.** The bar root: `GeometryReader { proxy in HStack(spacing: 0) { left; Spacer(minLength: 8); centre;
    Spacer(minLength: 8); right }.padding(.horizontal, 10).frame(width: proxy.size.width, height: proxy.size.height,
    alignment: .center) }.frame(height: 44)`. Inside each zone use `spacing: 4`, with an 8 pt gap between the tools and
    favourites and between favourites and undo/redo. Set `editorItem.minimumThickness = 560` in
    `EditorWindowController` so the bar is never narrower than 560 pt. Add `BarLayoutTests` cases at 560 (all
    optional items false) and 620 / 680 / 720 (the boundaries turn on).
C12. **Hiding the bar.** `hostingView.sizingOptions = []`, `barContainer.clipsToBounds = true`; keep both the bar
    height constraint and the hairline height constraint; one helper `applyBarHidden()` (called from `viewDidLoad`
    and `toggleEditorBar(_:)`) sets bar height `hidden ? 0 : 44`, hairline `hidden ? 0 : 1`, and `isHidden` on both.
