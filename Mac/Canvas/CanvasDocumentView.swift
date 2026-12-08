import AppKit
import QuartzCore

/// The scrolled content, sized in page points at zoom 1, top-left origin. It draws nothing
/// itself: page layers are added to its backing layer as they come near the viewport.
/// Space-drag and middle-button drag pan; a plain left drag is left for the input cards.
final class CanvasDocumentView: NSView {
    private static let spaceKeyCode: UInt16 = 49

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
        guard spaceHeld else {
            super.mouseDown(with: event)
            return
        }
        beginPan(event)
    }

    override func mouseDragged(with event: NSEvent) {
        guard panPoint != nil else {
            super.mouseDragged(with: event)
            return
        }
        pan(event)
    }

    override func mouseUp(with event: NSEvent) {
        guard panPoint != nil else {
            super.mouseUp(with: event)
            return
        }
        endPan()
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
