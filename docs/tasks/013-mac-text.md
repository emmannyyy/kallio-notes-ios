# 013 — Mac text boxes: inline editor, fonts, sizes, wrap handle, popover

Phase 9, Lead M. Needs card 004 (PR #147: `CanvasInputHandler`, `InkController.push`, `CanvasViewController.repaint`) and card 005 (PR #140: `EditorBar`, `ColorPickerView`) merged. M1 scope: `TXT-01`…`TXT-06` (`FEATURE_CATALOGUE.md`). Port of the iPad's `App/Tools/TextToolController.swift` and `App/Tools/TextEditorOverlay.swift` to AppKit (`NSTextView`) + SwiftUI (`TextPopover`).

> **The "Amendments" section at the end of this card overrides any rule above that it contradicts.**

## Shared rules (read first)
- Clean-room rule: read only this repo's current working tree, the files named here, the hub specs (`kallio-qa/PHASE9.md`, `kallio-qa/UI_SPEC.md`, `kallio-qa/FEATURE_CATALOGUE.md`, `kallio-qa/briefs/phase9-mac-design.md`) and public Apple documentation. Never open Xournal++ or Rnote source, the `kallio-notes-macos`, `-linux`, `-windows` forks, any folder named `kallio-qa/wt/macos*`, `wt/linux*`, `wt/windows*`, `wt/ios*`, or `~/Desktop/All Repos/xournal-ios`. Never read git history before commit `f164ddf`.
- Work only in your clone. Branch from `origin/master`. Every build, test and app run goes through `"/Volumes/Regular Files/Repos/kallio-qa/bin/kallio-heavy" <label> <command...>` in the foreground, with `-test-timeouts-enabled YES -default-test-execution-time-allowance 60` on `xcodebuild test` and `perl -e 'alarm 900; exec @ARGV' …` around runs. DerivedData under `kallio-qa/tmp/`.
- `project.yml` + `xcodegen generate` whenever files are added/removed (never hand-edit `Xournal.xcodeproj`). No licence files, no secrets, commit only your paths, no `git stash`.
- Don't touch `Packages/` at all, `Mac/Sidebar/`, `Mac/Settings/`, `Mac/Document/NotebookDocument*.swift`, `Mac/Document/EditorWindowController.swift`, `Mac/Canvas/InkController.swift`. If the SSD (`/Volumes/Regular Files`) stops responding, stop and report; don't retry in a loop.

## Reference files to read first (current working tree)
- `App/Tools/TextToolController.swift` (`TextFonts`, session state, open/reopen/commit/restyle, wrap width)
- `App/Tools/TextEditorOverlay.swift` (TextKit 1 setup, `textEditorMetrics`, `attributes`, `TextWrapHandle`)
- `Packages/XoppKit/Sources/XoppCore/Edit/Objects.swift` (`placedText`, `revisedText`, `usesWrap`)
- `Packages/XoppKit/Sources/XoppCore/Edit/DocumentEdits.swift` (`insertElements`, `replaceElement`)
- `Packages/XoppKit/Sources/XoppCore/Geometry/HitTest.swift` (`hitTest`)
- `Packages/XoppKit/Sources/XoppRender/Text/TextMeasure.swift` (`measureTextBox`, `textEditorMetrics`, `bakeTextWraps`)
- `Packages/XoppKit/Sources/XoppRender/Text/TextPainter.swift` (exact baseline & line height)
- `Mac/Canvas/CanvasViewController.swift`, `CanvasDocumentView.swift`, `Mac/Document/EditorState.swift`, `Mac/Document/EditorViewController.swift`, `Mac/Toolbar/EditorBar.swift`, `Mac/Toolbar/InkPopover.swift`, `Mac/Toolbar/ColorPickerView.swift`

## Files
| File | What |
|---|---|
| `Mac/Tools/TextEditorOverlay.swift` | TextKit 1 `NSTextView` overlay + `MacTextWrapHandle` on `documentView` |
| `Mac/Tools/TextToolController.swift` | `TextFonts` + `final class TextToolController: CanvasInputHandler` |
| `Mac/Toolbar/TextPopover.swift` | SwiftUI popover (font picker, size chips/slider, `ColorPickerView`) |
| `Mac/Toolbar/EditorBar.swift` | replace `.text` `default` case in `tool(...)` with `toolButton(.text, ...) { TextPopover(state: state) }` |
| `Mac/Document/EditorViewController.swift` | add `.text` to `EditorTool.popoverTools` |
| `Mac/Document/EditorState.swift` | add `textFont`, `textSize`, `textColor` (persisted in `defaults`) |
| `Mac/Canvas/CanvasViewController.swift` | attach `textTool`, wire `inputHandlers`, commit on tool change / `unload` / `reloadLayout` / `viewWillDisappear` |
| `MacTests/TextToolTests.swift` | unit tests for create, reopen, edit, delete-when-cleared, wrap handle/baking, undo/redo, tool switch commit, `TXT-06` |

## Types and signatures
```swift
// Mac/Tools/TextToolController.swift
enum TextFonts {
    static let families = ["Sans", "Sans Bold", "Arial", "Arial Bold", "Serif", "Bradley Hand Bold"]
    static let sizes = [12.0, 18, 24, 36]
    static let `default` = "Sans"
    static let defaultSize = 12.0
    static func label(_ family: String) -> String // "Bradley Hand Bold" -> "Hand"
}

final class TextToolController: CanvasInputHandler {
    private(set) var isEditing = false
    var editorText: String { get }
    var editorWrap: Double { get } // -1 when nil or not editing
    init(canvas: CanvasViewController, state: EditorState)
    func mouseDown(_ event: NSEvent) -> Bool
    func mouseDragged(_ event: NSEvent)
    func mouseUp(_ event: NSEvent)
    func cancel()
    func commit()
    func closeWithoutCommit()
    func relayout()
    /// Test / programmatic entry (in page points on `page`).
    func open(page: Int, x: Double, y: Double)
    func setTextForTest(_ text: String)
    func setWrap(_ width: Double)
}
```

## Behaviour (numbered rules)
1. **EditorState text preferences:**
   - Add to `EditorState`:
     - `var textFont: String { didSet { save() } }` (default `"Sans"`, persisted under `"kallio.mac.textFont"`).
     - `var textSize: Double { didSet { save() } }` (default `12.0`, persisted under `"kallio.mac.textSize"`, clamped to `8...72`).
     - `var textColor: Rgba { didSet { save() } }` (default `black`, persisted via `formatXoppColor` / `parseHexInput` or `HexColor` under `"kallio.mac.textColor"`).
   - Add helper `func setTextColor(_ color: Rgba)` setting `textColor = opaque(color)` and `func setTextSize(_ size: Double)` clamping to `8...72`.
   - Observe `textFont`, `textSize`, `textColor` in `TextToolController` (via re-arming `withObservationTracking`) and call `restyle()` whenever `isEditing` is true and any of those three changes.
2. **Input & focus (`TXT-01`, `TXT-02`, `TXT-06`):**
   - `CanvasViewController.attachInput`: create `textTool = TextToolController(canvas: self, state: state)` and include it in `documentView.inputHandlers` AFTER `eraser` and `selection` and BEFORE `ink`.
   - Observe `state.tool` via re-arming `withObservationTracking`: when `state.tool != .text`, call `textTool?.commit()`.
   - When `TextToolController.mouseDown` receives a click while `state.tool == .text`:
     - If `isEditing`, first commit the current box (`commit()`).
     - Locate `(page, point)` via `canvas.pagePoint(fromWindow: event.locationInWindow)`; if nil (click on desk) return `false` (leaving the previous box committed).
     - Return `true`, and on `mouseDown` (or `mouseUp` if click) open at `(page, x, y)`. (Opening directly on `mouseDown` ensures immediate typing and matches tapping on iPad; `mouseDragged`/`mouseUp` are no-ops once `mouseDown` handled it.)
   - **Reopening existing text (`TXT-02`):** query `editingLayer(pageModel)` and `hitTest(layer.elements, x, y, measure: measureTextBox, slop: 10 / max(Double(canvas.scrollView.magnification), 0.15))`. If hit >= 0 and `case .text(let box) = layer.elements[hit]`, `box.kind == .text`:
     - Update `state.textFont = box.font`, `state.textSize = box.size`, `state.textColor = box.color`.
     - Start editing session with `index = hit`, `kept = box`, `wrap = box.wrap`, and `overlay.present(text: box.text, ...)`.
   - **New box:** if nothing hits, start session with `index = nil`, `kept = nil`, `wrap = nil`, and `overlay.present(text: "", ...)`.
   - **Read-only guard:** if `canvas.notebook?.isReadOnly == true` (once card 010 merges), `mouseDown` returns `false` and does not open the editor.
3. **TextKit 1 `NSTextView` overlay & coordinate space (`TextEditorOverlay`):**
   - Build explicitly with **TextKit 1** (`NSTextStorage` + `NSLayoutManager` + `NSTextContainer`) so line spacing and baseline metrics match `TextPainter` (do NOT use `NSTextView(frame:)` default TextKit 2 constructor).
   - Host `overlay` (and `MacTextWrapHandle`) as subviews of `canvas.documentView` (which is `isFlipped = true`, zoom-1 page coordinates — `NSScrollView` magnification zooms and scrolls them automatically!).
   - Place `overlay` at `(pageFrame.minX + session.x, pageFrame.minY + session.y)` in `documentView`, sized to `(metrics.width + 8, metrics.height + gap + 4)` where `metrics = textEditorMetrics(font: state.textFont, size: state.textSize, text: currentText, wrap: session.wrap)`.
   - Font & attributes: `let font = NSFont(name: metrics.postScriptName, size: state.textSize) ?? NSFont.systemFont(ofSize: state.textSize)`; `let gap = max(0, metrics.ascent - Double(font.ascender))`; set `textContainerInset = NSSize(width: 0, height: gap)` (or override `textContainerOrigin` to `NSPoint(x: 0, y: gap)` so bottom padding doesn't shift); set `paragraphStyle.lineSpacing` from `max(0, metrics.lineHeight - Double(layoutManager.defaultLineHeight(for: font)))`, `lineBreakMode = wrap != nil ? .byWordWrapping : .byClipping`.
   - Appearance: `drawsBackground = true`, `backgroundColor = NSColor.white.withAlphaComponent(0.92)` (paper stays white in dark mode), `insertionPointColor = NSColor` of `textColor`, `textContainer?.lineFragmentPadding = 0`, `isAutomaticQuoteSubstitutionEnabled = false`, `isAutomaticDashSubstitutionEnabled = false`, `isAutomaticSpellingCorrectionEnabled = false`, `isRichText = false`, `usesFontPanel = false`.
   - Focus (`TXT-06`): `present(...)` makes `overlay` visible and calls `window?.makeFirstResponder(overlay)`. Because `overlay` is `NSTextView` (`NSText`), while it is first responder:
     - `p`, `h`, `e`, `s`, `v`, `r`, `t`, `a`, `l`, Space, arrows, Backspace/Delete type and edit inside `overlay` (never reaching `CanvasDocumentView`).
     - `⌘A`, `⌘C`, `⌘X`, `⌘V`, `⌘Z`, `⇧⌘Z` operate inside `overlay` (`EditorWindowController` skips `NSText`).
     - `Escape` (`cancelOperation(_:)`) or `⌘Return` (handle in `keyDown`) commits the text box and restores first responder to `canvas.documentView`. Plain `Return` inserts a newline.
4. **Right-edge wrap handle (`MacTextWrapHandle`, `TXT-05`):**
   - Visible on the right edge of `overlay` while editing (`height = max(24, metrics.height)`, centred at `overlay.frame.maxX`), drawn as a slim accent pill (`KallioPalette.accent`) with white border and `NSCursor.resizeLeftRight` cursor rect.
   - Dragging horizontally updates `setWrap(width)`, clamped to `[state.textSize * 2, max(state.textSize * 2, page.width - session.x)]` rounded to whole points.
   - `overlay.setWrap(next)` switches `textContainer` between `.byWordWrapping` (`width = next + 0.5`) and `.byClipping` (large width), re-computes `metrics`, updates `overlay` frame and handle position.
5. **Commit & undo (`TXT-01`, `TXT-02`, `TXT-05`):**
   - Read-only or empty-new-box (`session.index == nil` and `typed.isEmpty`) → closes overlay without writing or pushing to history.
   - Wrap baking (`TXT-05`): `let keepWrap = session.wrap != nil && usesWrap(model)`; if `let wrap = session.wrap, !typed.isEmpty, !(keepWrap && (session.kept?.justify ?? false))` call `typed = bakeTextWraps(font: state.textFont, size: state.textSize, text: typed, wrap: wrap)`. Pass `wrap: keepWrap ? session.wrap : nil` to `revisedText` or `TextBox`.
   - Existing box (`session.index != nil, let kept = session.kept`): compute `next = revisedText(kept, text: typed, font: state.textFont, size: state.textSize, color: state.textColor, wrap: wrap)`. If unchanged, do nothing; if `typed.isEmpty` (`next == nil`), `replaceElement(..., next: nil)` deletes the box in one undo step.
   - New box (`!typed.isEmpty`): `placedText(...)` + `insertElements`.
   - Capture `beforeRevision = model.pages[session.page].revision`, push `[edit]` via `canvas.ink?.push([edit])`, compute `box` of old (`session.kept`) and/or new element (`elementBox(..., measure: measureTextBox)`), and call `canvas.repaint` (or `renderTilesNow` for intersecting tiles + `pageDidChange`), then return first responder to `canvas.documentView`.
   - Commit on: `state.tool` leaving `.text`, `CanvasViewController.unload()`, `reloadLayout()`, `viewWillDisappear()`. Do NOT leave `overlay` visible after `unload()`.
   - Calling `cancel()` or `closeWithoutCommit()` drops the overlay without committing (used when `undo()` or Escape-cancel is not desired — note: Escape in `TextEditorOverlay` commits per `TXT-01`!).
6. **Popover (`Mac/Toolbar/TextPopover.swift`, `EditorBar.swift`, `EditorViewController.swift`):**
   - Add `.text` to `EditorTool.popoverTools` in `EditorViewController.swift`.
   - In `EditorBar.swift`: replace `default:` Text button with `case .text: toolButton(tool, icon: icon, help: help) { TextPopover(state: state) }`.
   - `TextPopover`:
     - Font picker (menu `Picker("Font", selection: $state.textFont)` over `TextFonts.families`, labelled with `TextFonts.label(family)`).
     - Size preset buttons (`12`, `18`, `24`, `36`) highlighted when equal to `state.textSize`, plus `Slider` (`8...72`, step `1`, showing current integer size `pt`).
     - `Divider()` + `ColorPickerView(color: state.textColor) { state.setTextColor($0) }`.
   - Note: `TextPopover` uses `@Bindable var state: EditorState` so `EditorBar.tool(...)` only passes `state: state`.

## Tests (`MacTests/TextToolTests.swift`)
- Use an unshown `NSWindow` like `InkCommitTests` and an isolated `UserDefaults` suite.
- `testEmptyNewBoxCommitsNothing`: `open(page: 0, x: 100, y: 100)`, `commit()` → 0 elements, `state.canUndo == false`.
- `testCreateTextBoxCommitsAndUndoes`: `open(page: 0, x: 100, y: 120)`, `setTextForTest("Hello\nWorld")`, `commit()` → 1 `.text` element at `(100, 120)` with `font == "Sans"`, `size == 12`, `color == black`, `page.revision` incremented; `ink.undo()` → 0 elements; `ink.redo()` → 1 element.
- `testReopenExistingTextBoxEditAndClearToDelete`: create box `"First"`, click inside its bounds via `open(page: 0, x: 105, y: 125)` → `isEditing == true`, `editorText == "First"`; edit to `"Second"` + `commit()` → still 1 element with `"Second"`; reopen and set text `""` + `commit()` → 0 elements; `ink.undo()` restores `"Second"`.
- `testRestyleWhileEditingAppliesToCommittedBox`: `open`, `setTextForTest("Styled")`, change `state.textFont = "Arial Bold"`, `state.setTextSize(24)`, `state.setTextColor(Rgba(r: 255, g: 0, b: 0))`, `commit()` → committed box has `font == "Arial Bold"`, `size == 24`, red colour.
- `testWrapHandleClampingAndBakeTextWraps`: `open(page: 0, x: 100, y: 100)`, `setWrap(10)` → clamped to `>= 24` (`2 * 12`); `setWrap(5000)` → clamped to `<= page.width - 100`; `setWrap(120)` with `"one two three four five six seven eight"`, `commit()` → `text` contains `"\n"` from `bakeTextWraps`, `wrap == nil` when `usesWrap == false`.
- `testSwitchingToolCommitsOpenEditor`: `state.tool = .text`, `open`, `setTextForTest("Auto")`, set `state.tool = .pen` → `isEditing == false` and element `"Auto"` is committed.
- `testEditorStatePersistsTextPreferences`: change `textFont`, `textSize`, `textColor`, create a second `EditorState(defaults:)` with the same suite → reads back the same values.

## Build and test commands (through the queue; `H`, `DD` from the task message)
1. `KALLIO_DD="$DD" "$H" mac-build scripts/build-mac.sh`
2. `"$H" mac-test perl -e 'alarm 900; exec @ARGV' xcodebuild -project Xournal.xcodeproj -scheme KallioMac -destination 'platform=macOS' -derivedDataPath "$DD" -jobs 4 test -test-timeouts-enabled YES -default-test-execution-time-allowance 60 -only-testing:KallioMacTests/TextToolTests -only-testing:KallioMacTests/EditorStateTests -only-testing:KallioMacTests/InkCommitTests`
3. iPad build: `"$H" ipad-build xcodebuild -project Xournal.xcodeproj -scheme Xournal -destination 'generic/platform=iOS Simulator' -derivedDataPath "$DD" -jobs 4 -quiet build CODE_SIGNING_ALLOWED=NO`
4. Popover screenshots (`-kallioOpenPopover text`, 1024×700 light and dark) into `/Volumes/Regular Files/Repos/kallio-qa/reports/phase9-shots/mac/013-text-{light,dark}.png` and inspect them for clipping.

## Done means
All build/test commands pass, screenshots are inspected and unclipped, one PR `Mac: text boxes and popover (card 013)` ending with `🤖 Generated with [Claude Code](https://claude.com/claude-code)`. Don't merge.

## Do not touch
`Packages/` at all, `Mac/Sidebar/`, `Mac/Settings/`, `Mac/Document/NotebookDocument*.swift`, `Mac/Document/EditorWindowController.swift`, `Mac/Canvas/InkController.swift`, licence files.

## Amendments (card check, binding)
K1. **Files also changed:** `Mac/Canvas/CanvasDocumentView.swift` (add `weak var textTool: TextToolController?`, commit open text box on Escape in `keyDown` if `activeHandler == nil && textTool?.isEditing == true`, and commit/guard before `undo(_:)`/`redo(_:)` if toolbar Undo is clicked while editing). Expose `private(set) var textTool: TextToolController?` on `CanvasViewController`.
K2. **Layer z-order above `MacPageLayers` (critical).** Because `mountedLayers(_:)` appends `MacPageLayers.root` to `documentView.layer` AFTER `attachInput`, `overlay` and `wrapHandle` MUST set `wantsLayer = true` with `layer?.zPosition = 200` (`overlay`) and `201` (`wrapHandle`) (re-applied in `present(...)` / `placeWrapHandle()`), keeping them above pages (`0`) and Card 012's selection sprite (`100`).
K3. **TextKit 1 `NSTextView` traps (critical).**
    - Construct `NSTextStorage` + `NSLayoutManager` + `NSTextContainer(size: NSSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude))` with `widthTracksTextView = false`, `heightTracksTextView = false`, `lineFragmentPadding = 0`, `isHorizontallyResizable = false`, `isVerticallyResizable = false`.
    - Set `allowsUndo = true` (programmatic `NSTextView` defaults to `false`, which breaks `⌘Z`/`⇧⌘Z` inside the box!) and `importsGraphics = false`; call `undoManager?.removeAllActions()` in `present(...)` and `close()`.
    - Set `textContainerInset = .zero` and override `textContainerOrigin` to return `NSPoint(x: 0, y: topGap)` (do NOT use `textContainerInset.height`, which adds bottom inset).
    - When `wrap == nil`, reset `textContainer?.size = NSSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)` and `lineBreakMode = .byClipping` (do NOT keep a small initial width).
    - Set `appearance = NSAppearance(named: .aqua)` so paper-white styling and selection highlights stay readable in dark mode; draw a subtle 1 pt accent border (`1 / zoom`) so an empty box is visible on white paper.
    - In `textDidChange(_:)`, only call `textStorage.beginEditing() / setAttributes / endEditing()` when `!hasMarkedText()` (preserves IME composition), while still recomputing `metrics` and calling `onChange`.
K4. **Focus & restyle rules (`TXT-04`, `TXT-06`).**
    - Do NOT commit in `resignFirstResponder()`, `textDidEndEditing(_:)`, or `windowDidResignKey` — interacting with `TextPopover` (font menu, size slider, hex input) or the custom `NSColorPanel` steals first responder/key window while restyling.
    - `restyle()` must update attributes/metrics/frame in place (preserving `selectedRange` and `undoManager`) WITHOUT calling `makeFirstResponder(overlay)`.
    - In `commit()`, restore first responder to `canvas.documentView` only when `overlay.window?.firstResponder === overlay`.
    - In `open(page:x:y:)`, update `state.textFont`/`textSize`/`textColor` BEFORE setting `isEditing = true` (no redundant `restyle()` calls on reopen), and gate only `mouseDown` (not programmatic `open`) on `state.tool == .text`.
K5. **Synchronous `EditorState` observation & persistence.**
    - Persist `textFont` (default `"Sans"`, fallback `"Sans"` if empty), `textSize` (default `12.0`, clamped `8...72` in `init` and `setTextSize`), and `textColor` (default `black`, via `colorToHex` / `storedColor`).
    - Add synchronous callbacks on `EditorState` instead of `withObservationTracking`: `func onToolChange(_ handler: @escaping (EditorTool) -> Void)` (fired from `tool.didSet` when `tool != oldValue`) and `@ObservationIgnored var onTextStyleChange: (() -> Void)?` (fired from `textFont`/`textSize`/`textColor` `didSet` when `!loading`). This ensures `testSwitchingToolCommitsOpenEditor` and `testRestyleWhileEditingAppliesToCommittedBox` pass synchronously with no RunLoop pump.
K6. **`MacTextWrapHandle` zoom scaling & drag math.**
    - Scale handle hit width (`20 / zoom`), visual pill width (`6 / zoom`), corner radius (`3 / zoom`), and border (`1.5 / zoom`) inversely by `max(Double(canvas.scrollView.magnification), 0.15)` in `relayout()`, and call `textTool?.relayout()` on `boundsDidChange` / `onWheelZoom` / `magnifyDidEnd`.
    - Compute drag width in `documentView` coordinates (`documentView.convert(event.locationInWindow, from: nil).x - startDocX + startWrap`, no `/ zoom` division, never in the handle's own moving frame). Keep `acceptsFirstResponder == false` on the handle and override `resetCursorRects()` for `.resizeLeftRight`.
K7. **Repaint ordering, structural-reload safety & `isReadOnly`.**
    - Add/reuse the exact Card 012 signatures on `CanvasViewController`: `tileIndexes(page:intersecting:)` and `repaint(page:boxes:fromRevision:)` (stamping untouched tiles and rendering intersecting tiles synchronously, without calling `pageDidChange`). Capture `beforeRevision` and `oldBox` BEFORE mutating the model, call `canvas.repaint(page:boxes:fromRevision:)` (including `oldBox` when text is cleared to delete!) FIRST, and THEN call `canvas.ink?.push([edit])`.
    - Store `weak var pageRef: Page?` in `Session`; in `commit()`, verify `model.pages.indices.contains(session.page) && model.pages[session.page] === session.pageRef` before writing (otherwise `closeWithoutCommit()`, preventing writes to the wrong page on `reloadLayout()` after page delete/reorder).
    - Use `canvas.isReadOnly` (defaulting `false` until Card 010 merges, matching Card 012 J8) instead of referencing `canvas.notebook?.isReadOnly` directly.
K8. **`TextPopover`, `EditorBar` & Shots.**
    - Omit `step: 1` on `Slider(value: sizeBinding, in: 8...72)` and snap `$0.rounded()` in `sizeBinding.set` (avoids 65 macOS tick marks, matching `InkPopover.swift`).
    - If `state.textFont` is not in `TextFonts.families` (e.g. reopened from an external `.xopp`), include it in the `Picker` options list so SwiftUI has a valid tag.
    - Use `.padding(12)` and `.fixedSize(horizontal: false, vertical: true)` on `TextPopover`.
    - Remove the now-unused `private func selectText()` in `EditorBar.swift` when replacing the `default:` `.text` branch.
    - Exact screenshot invocation uses `-kallioShot App/Resources/Sample/doc.xopp "/Volumes/Regular Files/Repos/kallio-qa/reports/phase9-shots/mac/013-text-light.png" -kallioSize 1024x700 -kallioAppearance light -kallioOpenPopover text` (and `dark`).
