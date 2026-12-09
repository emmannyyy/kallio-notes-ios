import AppKit
import QuartzCore

/// The scrolled content, sized in page points at zoom 1, top-left origin. It draws nothing
/// itself: page layers are added to its backing layer as they come near the viewport.
/// Space-drag and middle-button drag pan; any other left drag goes to the input handlers.
final class CanvasDocumentView: NSView, NSMenuItemValidation {
    private static let spaceKeyCode: UInt16 = 49
    private static let escapeKeyCode: UInt16 = 53
    private static let deleteKeyCode: UInt16 = 51
    private static let forwardDeleteKeyCode: UInt16 = 117
    /// Arrow keys nudge a selection by a page point (ten with Shift).
    private static let nudgeKeys: [UInt16: (x: Double, y: Double)] = [
        123: (-1, 0), 124: (1, 0), 125: (0, 1), 126: (0, -1),
    ]
    /// The iPad's single-key tool shortcuts.
    private static let toolKeys: [String: EditorTool] = [
        "p": .pen, "h": .highlighter, "e": .eraser, "s": .select, "v": .select,
        "r": .select, "t": .text, "a": .shape, "l": .laser,
    ]

    /// Asked in order for each left press; the first to take it gets the drag.
    var inputHandlers: [CanvasInputHandler] = []
    /// Ink input, which also owns undo and redo.
    var ink: InkController?
    /// Text input (card 013): an open box commits on Escape or on a toolbar Undo.
    weak var textTool: TextToolController?
    /// Select-tool input and the window's clipboard: menu actions and context menus forward here.
    var selection: SelectionController?
    var clipboard: MacClipboard = .shared
    var onToolKey: ((EditorTool) -> Void)?
    /// Pointer moves over the canvas, with nil when the pointer leaves it: the eraser ring.
    var onPointerMoved: ((NSPoint?) -> Void)?
    /// The eraser tool is active, so the canvas shows a crosshair instead of the arrow.
    var eraserToolActive = false
    private var activeHandler: CanvasInputHandler?
    private var pointerTracking: NSTrackingArea?

    /// The window moved to a display with another pixel scale.
    var onBackingChange: (() -> Void)?
    private(set) var spaceHeld = false
    /// Window point of the last pan step, while a pan drag is down.
    private var panPoint: NSPoint?

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
        layerContentsRedrawPolicy = .never
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not supported")
    }

    override var isFlipped: Bool { true }
    override var wantsUpdateLayer: Bool { true }
    override func updateLayer() {}
    override var acceptsFirstResponder: Bool { true }

    override func viewDidChangeBackingProperties() {
        super.viewDidChangeBackingProperties()
        onBackingChange?()
    }

    // MARK: Pointer

    /// The whole document, so a pointer that scrolls out of the viewport and back keeps reporting.
    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let pointerTracking { removeTrackingArea(pointerTracking) }
        let area = NSTrackingArea(
            rect: .zero,
            options: [.mouseMoved, .mouseEnteredAndExited, .activeInKeyWindow, .inVisibleRect],
            owner: self,
            userInfo: nil
        )
        addTrackingArea(area)
        pointerTracking = area
    }

    override func mouseMoved(with event: NSEvent) {
        onPointerMoved?(event.locationInWindow)
    }

    override func mouseExited(with event: NSEvent) {
        onPointerMoved?(nil)
    }

    // MARK: Input

    // MARK: Space to pan

    override func keyDown(with event: NSEvent) {
        if event.keyCode == Self.escapeKeyCode, activeHandler != nil {
            cancelActiveInput()
            return
        }
        // Escape while a text box is open (and this view has the keyboard) commits it (TXT-01).
        if event.keyCode == Self.escapeKeyCode, activeHandler == nil, textTool?.isEditing == true {
            textTool?.commit()
            return
        }
        if event.keyCode == Self.escapeKeyCode, selection?.selection != nil {
            selection?.clear()
            return
        }
        // Arrows and Delete always carry .function and .numericPad on macOS; only the menu
        // modifiers mean "not the canvas".
        let menuModifiers = event.modifierFlags.intersection([.command, .control, .option])
        if menuModifiers.isEmpty, event.keyCode == Self.deleteKeyCode || event.keyCode == Self.forwardDeleteKeyCode {
            if selection?.selection != nil {
                selection?.delete()
                return
            }
        }
        if menuModifiers.isEmpty, let nudge = Self.nudgeKeys[event.keyCode], selection?.selection != nil {
            let step = event.modifierFlags.contains(.shift) ? 10.0 : 1.0
            selection?.nudge(dx: nudge.x * step, dy: nudge.y * step)
            return
        }
        if event.modifierFlags.intersection([.command, .control, .option, .shift]).isEmpty,
           let characters = event.charactersIgnoringModifiers,
           let tool = Self.toolKeys[characters], let onToolKey {
            onToolKey(tool)
            return
        }
        guard event.keyCode == Self.spaceKeyCode,
              event.modifierFlags.intersection([.command, .control, .option]).isEmpty else {
            super.keyDown(with: event)
            return
        }
        guard !event.isARepeat else { return }
        setSpaceHeld(true)
    }

    override func keyUp(with event: NSEvent) {
        guard event.keyCode == Self.spaceKeyCode else {
            super.keyUp(with: event)
            return
        }
        setSpaceHeld(false)
    }

    override func resignFirstResponder() -> Bool {
        setSpaceHeld(false)
        return super.resignFirstResponder()
    }

    override func viewWillMove(toWindow newWindow: NSWindow?) {
        super.viewWillMove(toWindow: newWindow)
        if let window {
            NotificationCenter.default.removeObserver(self, name: NSWindow.didResignKeyNotification, object: window)
        }
        if let newWindow {
            NotificationCenter.default.addObserver(
                self,
                selector: #selector(windowDidResignKey),
                name: NSWindow.didResignKeyNotification,
                object: newWindow
            )
        }
    }

    @objc private func windowDidResignKey(_ notification: Notification) {
        // The key-up goes to another window, so forget the key now.
        setSpaceHeld(false)
        cancelActiveInput()
    }

    /// Escape, a scroll or zoom, a tool key, the window losing key: end the drag in progress.
    func cancelActiveInput() {
        guard let handler = activeHandler else { return }
        activeHandler = nil
        handler.cancel()
    }

    private func setSpaceHeld(_ held: Bool) {
        guard held != spaceHeld else { return }
        spaceHeld = held
        // Releasing Space ends a Space-drag; a middle-button drag carries on.
        if !held, NSEvent.pressedMouseButtons & 1 != 0 { panPoint = nil }
        window?.invalidateCursorRects(for: self)
        if held {
            (panPoint == nil ? NSCursor.openHand : NSCursor.closedHand).set()
        } else {
            canvasCursor.set()
        }
    }

    /// The canvas's cursor while no pan is on: a crosshair for the eraser tool, the arrow otherwise.
    private var canvasCursor: NSCursor {
        eraserToolActive ? .crosshair : .arrow
    }

    override func resetCursorRects() {
        addCursorRect(visibleRect, cursor: spaceHeld ? .openHand : canvasCursor)
    }

    // MARK: Pan drags

    override func mouseDown(with event: NSEvent) {
        if spaceHeld {
            beginPan(event)
            return
        }
        activeHandler = inputHandlers.first { $0.mouseDown(event) }
        if activeHandler == nil { super.mouseDown(with: event) }
    }

    override func mouseDragged(with event: NSEvent) {
        if let activeHandler {
            activeHandler.mouseDragged(event)
        } else if panPoint != nil {
            pan(event)
        } else {
            super.mouseDragged(with: event)
        }
    }

    override func mouseUp(with event: NSEvent) {
        if let handler = activeHandler {
            activeHandler = nil
            handler.mouseUp(event)
        } else if panPoint != nil {
            endPan()
        } else {
            super.mouseUp(with: event)
        }
    }

    override func tabletPoint(with event: NSEvent) {
        guard let ink, ink.isDrawing else {
            super.tabletPoint(with: event)
            return
        }
        ink.tabletPoint(event)
    }

    // MARK: Undo and redo

    @objc func undo(_ sender: Any?) {
        // An open text box is not in the history yet: commit it instead of undoing behind it.
        if textTool?.isEditing == true {
            textTool?.commit()
            return
        }
        // UND-03: a lifted sprite's model has not been edited yet, so history must wait.
        guard selection?.hasLiveSprite != true else { return }
        ink?.undo()
        selection?.syncAfterHistoryChange()
    }

    @objc func redo(_ sender: Any?) {
        if textTool?.isEditing == true {
            textTool?.commit()
            return
        }
        guard selection?.hasLiveSprite != true else { return }
        ink?.redo()
        selection?.syncAfterHistoryChange()
    }

    // MARK: Selection and clipboard

    @objc func cut(_ sender: Any?) {
        selection?.cut()
    }

    @objc func copy(_ sender: Any?) {
        selection?.copy()
    }

    @objc func paste(_ sender: Any?) {
        selection?.paste()
    }

    @objc func delete(_ sender: Any?) {
        selection?.delete()
    }

    override func selectAll(_ sender: Any?) {
        selection?.selectAll()
    }

    @objc func duplicate(_ sender: Any?) {
        selection?.duplicate()
    }

    /// The right-click menu: only the commands that apply right now, or no menu at all.
    override func menu(for event: NSEvent) -> NSMenu? {
        let hasSelection = selection?.selection != nil
        let canEditSelection = hasSelection && (selection?.canEditCurrentSelection ?? false)
        let pasteable = (!clipboard.pasteboardChanged && !clipboard.elements.isEmpty)
            || clipboard.hasExternalPasteContent
        let canPaste = pasteable && (selection?.canPasteToCurrentPage ?? false)
        guard hasSelection || canPaste else { return nil }
        let menu = NSMenu(title: "")
        if canEditSelection {
            menu.addItem(menuItem("Cut", #selector(cut(_:))))
        }
        if hasSelection {
            menu.addItem(menuItem("Copy", #selector(copy(_:))))
        }
        if canEditSelection {
            menu.addItem(menuItem("Duplicate", #selector(duplicate(_:))))
        }
        if canPaste {
            menu.addItem(menuItem("Paste", #selector(paste(_:))))
        }
        if canEditSelection {
            menu.addItem(.separator())
            menu.addItem(menuItem("Delete", #selector(delete(_:))))
        }
        return menu
    }

    private func menuItem(_ title: String, _ action: Selector) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: "")
        // The target is explicit, so the command works while the focus is in a sidebar.
        item.target = self
        return item
    }

    func validateMenuItem(_ menuItem: NSMenuItem) -> Bool {
        let hasSelection = selection?.selection != nil
        switch menuItem.action {
        case #selector(undo(_:)): return ink?.canUndo ?? false
        case #selector(redo(_:)): return ink?.canRedo ?? false
        case #selector(copy(_:)):
            return hasSelection
        case #selector(cut(_:)), #selector(delete(_:)), #selector(duplicate(_:)):
            return hasSelection && (selection?.canEditCurrentSelection ?? false)
        case #selector(paste(_:)):
            return (selection?.canPasteToCurrentPage ?? false)
                && ((!clipboard.pasteboardChanged && !clipboard.elements.isEmpty)
                    || clipboard.hasExternalPasteContent)
        case #selector(selectAll(_:)):
            return selection?.canSelectAll ?? false
        default: return true
        }
    }

    override func otherMouseDown(with event: NSEvent) {
        guard event.buttonNumber == 2 else {
            super.otherMouseDown(with: event)
            return
        }
        beginPan(event)
    }

    override func otherMouseDragged(with event: NSEvent) {
        guard event.buttonNumber == 2, panPoint != nil else {
            super.otherMouseDragged(with: event)
            return
        }
        pan(event)
    }

    override func otherMouseUp(with event: NSEvent) {
        guard event.buttonNumber == 2, panPoint != nil else {
            super.otherMouseUp(with: event)
            return
        }
        endPan()
    }

    private func beginPan(_ event: NSEvent) {
        panPoint = event.locationInWindow
        NSCursor.closedHand.set()
    }

    private func pan(_ event: NSEvent) {
        guard let last = panPoint, let scrollView = enclosingScrollView else { return }
        let point = event.locationInWindow
        panPoint = point
        let clip = scrollView.contentView
        let zoom = max(scrollView.magnification, 0.0001)
        var bounds = clip.bounds
        // The paper follows the hand. Window y points up, document y points down.
        bounds.origin.x -= (point.x - last.x) / zoom
        bounds.origin.y += (point.y - last.y) / zoom
        clip.scroll(to: clip.constrainBoundsRect(bounds).origin)
        scrollView.reflectScrolledClipView(clip)
    }

    private func endPan() {
        panPoint = nil
        (spaceHeld ? NSCursor.openHand : canvasCursor).set()
    }
}
