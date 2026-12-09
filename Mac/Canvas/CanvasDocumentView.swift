import AppKit
import QuartzCore

/// The scrolled content, sized in page points at zoom 1, top-left origin. It draws nothing
/// itself: page layers are added to its backing layer as they come near the viewport.
/// Space-drag and middle-button drag pan; any other left drag goes to the input handlers.
final class CanvasDocumentView: NSView, NSMenuItemValidation {
    private static let spaceKeyCode: UInt16 = 49
    private static let escapeKeyCode: UInt16 = 53
    /// The iPad's single-key tool shortcuts.
    private static let toolKeys: [String: EditorTool] = [
        "p": .pen, "h": .highlighter, "e": .eraser, "s": .select, "v": .select,
        "r": .select, "t": .text, "a": .shape, "l": .laser,
    ]

    /// Asked in order for each left press; the first to take it gets the drag.
    var inputHandlers: [CanvasInputHandler] = []
    /// Ink input, which also owns undo and redo.
    var ink: InkController?
    var onToolKey: ((EditorTool) -> Void)?
    private var activeHandler: CanvasInputHandler?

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

    // MARK: Space to pan

    override func keyDown(with event: NSEvent) {
        if event.keyCode == Self.escapeKeyCode, let handler = activeHandler {
            handler.cancel()
            activeHandler = nil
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
        activeHandler?.cancel()
        activeHandler = nil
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
            NSCursor.arrow.set()
        }
    }

    override func resetCursorRects() {
        if spaceHeld {
            addCursorRect(visibleRect, cursor: .openHand)
        }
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
        ink?.undo()
    }

    @objc func redo(_ sender: Any?) {
        ink?.redo()
    }

    func validateMenuItem(_ menuItem: NSMenuItem) -> Bool {
        switch menuItem.action {
        case #selector(undo(_:)): return ink?.canUndo ?? false
        case #selector(redo(_:)): return ink?.canRedo ?? false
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
        (spaceHeld ? NSCursor.openHand : NSCursor.arrow).set()
    }
}
