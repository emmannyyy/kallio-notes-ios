import AppKit
import XCTest
import XoppCore
@testable import KallioMac

/// The canvas in a real (never shown) window: opening zoom, navigation, input coordinates,
/// panning, ⌘-wheel zoom and the responder chain.
final class CanvasBehaviourTests: XCTestCase {
    private var window: NSWindow!
    private var canvas: CanvasViewController!

    override func setUp() {
        super.setUp()
        window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 1200, height: 800),
            styleMask: [.titled],
            backing: .buffered,
            defer: true
        )
        window.isReleasedWhenClosed = false
        canvas = CanvasViewController()
        window.contentViewController = canvas
        window.setContentSize(NSSize(width: 1200, height: 800))
        window.layoutIfNeeded()
    }

    override func tearDown() {
        canvas.unload()
        window.contentViewController = nil
        window = nil
        canvas = nil
        super.tearDown()
    }

    private func load(pages: Int) {
        canvas.load(NotebookDocument(model: milestoneLinedDocument(pageCount: pages)))
    }

    func testOpensAtFitWidthCappedAndNavigates() {
        load(pages: 20)
        XCTAssertEqual(canvas.viewport.zoomPercent, 125)
        XCTAssertEqual(canvas.viewport.currentPage, 0)
        XCTAssertEqual(canvas.visibleRect.minY, 0, accuracy: 0.5)
        // Narrower than the viewport, so the document is centred.
        XCTAssertEqual(canvas.visibleRect.midX, canvas.documentView.frame.midX, accuracy: 1)

        canvas.reveal(page: 10)
        XCTAssertEqual(canvas.visibleRect.minY, canvas.pageFrame(10).minY, accuracy: 0.5)
        XCTAssertEqual(canvas.viewport.currentPage, 10)
        XCTAssertNotNil(canvas.mountedPages[10])
        XCTAssertNil(canvas.mountedPages[0])

        canvas.nextPage(nil)
        XCTAssertEqual(canvas.viewport.currentPage, 11)
        canvas.previousPage(nil)
        canvas.previousPage(nil)
        XCTAssertEqual(canvas.viewport.currentPage, 9)

        canvas.zoomActualSize(nil)
        XCTAssertEqual(canvas.viewport.zoomPercent, 100)
        canvas.zoomIn(nil)
        XCTAssertEqual(canvas.viewport.zoomPercent, 125)
        canvas.zoomOut(nil)
        XCTAssertEqual(canvas.viewport.zoomPercent, 100)
    }

    /// The notebook can arrive before the view has a size; the fit uses the real one.
    func testTheInitialFitWaitsForTheRealViewportSize() {
        // Short enough to need no scroller, which would take width from the fit.
        let wide = documentFromPdf(filename: "wide.pdf", pages: [(width: 1000, height: 500)])
        let early = CanvasViewController()
        early.load(NotebookDocument(model: wide))
        XCTAssertTrue(early.mountedPages.isEmpty)
        window.contentViewController = early
        window.setContentSize(NSSize(width: 1100, height: 800))
        window.layoutIfNeeded()
        XCTAssertEqual(early.viewport.zoomPercent, 110)
        XCTAssertFalse(early.mountedPages.isEmpty)
        early.unload()
    }

    func testAClosedCanvasIsReleased() {
        weak var released: CanvasViewController?
        autoreleasepool {
            let other = CanvasViewController()
            other.loadViewIfNeeded()
            other.view.frame = NSRect(x: 0, y: 0, width: 900, height: 700)
            other.load(NotebookDocument(model: milestoneLinedDocument(pageCount: 3)))
            released = other
        }
        XCTAssertNil(released)
    }

    func testPageItemsAreDisabledAtTheEnds() {
        load(pages: 3)
        func enabled(_ action: Selector) -> Bool {
            canvas.validateMenuItem(NSMenuItem(title: "", action: action, keyEquivalent: ""))
        }
        XCTAssertFalse(enabled(#selector(CanvasViewController.previousPage(_:))))
        XCTAssertFalse(enabled(#selector(CanvasViewController.firstPage(_:))))
        XCTAssertTrue(enabled(#selector(CanvasViewController.nextPage(_:))))
        canvas.lastPage(nil)
        XCTAssertFalse(enabled(#selector(CanvasViewController.nextPage(_:))))
        XCTAssertFalse(enabled(#selector(CanvasViewController.lastPage(_:))))
        XCTAssertTrue(enabled(#selector(CanvasViewController.previousPage(_:))))
    }

    func testFitWidthFillsTheViewWithoutSidewaysScrollingWhenScrollersTakeSpace() {
        canvas.scrollView.scrollerStyle = .legacy
        load(pages: 3)
        canvas.zoomFitWidth(nil)
        canvas.view.layoutSubtreeIfNeeded()
        XCTAssertGreaterThan(canvas.viewport.zoomPercent, 125)
        XCTAssertEqual(canvas.visibleRect.width, canvas.documentView.frame.width, accuracy: 1)
    }

    func testAWhiteboardOpensAtFullSizeFromItsTopLeftCorner() {
        canvas.load(NotebookDocument(whiteboard: ()))
        XCTAssertTrue(canvas.viewport.isWhiteboard)
        XCTAssertEqual(canvas.viewport.zoomPercent, 100)
        XCTAssertEqual(canvas.visibleRect.origin.x, 0, accuracy: 0.5)
        XCTAssertEqual(canvas.visibleRect.origin.y, 0, accuracy: 0.5)
        XCTAssertFalse(canvas.validateMenuItem(
            NSMenuItem(title: "", action: #selector(CanvasViewController.goToPage(_:)), keyEquivalent: "")
        ))
    }

    func testPagePointsAndZoomAroundAPoint() throws {
        load(pages: 3)
        let frame = canvas.pageFrame(0)
        let inWindow = canvas.documentView.convert(NSPoint(x: frame.minX + 100, y: frame.minY + 200), to: nil)
        let hit = try XCTUnwrap(canvas.pagePoint(fromWindow: inWindow))
        XCTAssertEqual(hit.page, 0)
        XCTAssertEqual(hit.point.x, 100, accuracy: 0.01)
        XCTAssertEqual(hit.point.y, 200, accuracy: 0.01)
        // On the desk beside the page.
        let beside = canvas.documentView.convert(NSPoint(x: -20, y: frame.minY + 200), to: nil)
        XCTAssertNil(canvas.pagePoint(fromWindow: beside))
        XCTAssertEqual(canvas.point(fromWindow: beside, onPage: 0).x, -20 - frame.minX, accuracy: 0.01)

        // `setMagnification(_:centeredAt:)` keeps that point where it is on screen.
        let anchor = NSPoint(x: 250, y: 300)
        let before = canvas.documentView.convert(anchor, to: nil)
        canvas.scrollView.setMagnification(3, centeredAt: anchor)
        let after = canvas.documentView.convert(anchor, to: nil)
        XCTAssertEqual(after.x, before.x, accuracy: 2)
        XCTAssertEqual(after.y, before.y, accuracy: 2)
    }

    private func mouse(_ type: NSEvent.EventType, at point: NSPoint) throws -> NSEvent {
        try XCTUnwrap(NSEvent.mouseEvent(
            with: type, location: point, modifierFlags: [], timestamp: 0,
            windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1
        ))
    }

    private func space(_ type: NSEvent.EventType) throws -> NSEvent {
        try XCTUnwrap(NSEvent.keyEvent(
            with: type, location: .zero, modifierFlags: [], timestamp: 0,
            windowNumber: window.windowNumber, context: nil, characters: " ",
            charactersIgnoringModifiers: " ", isARepeat: false, keyCode: 49
        ))
    }

    func testSpaceDragPansWithTheHand() throws {
        load(pages: 5)
        let start = canvas.visibleRect.minY
        canvas.documentView.keyDown(with: try space(.keyDown))
        XCTAssertTrue(canvas.documentView.spaceHeld)
        canvas.documentView.mouseDown(with: try mouse(.leftMouseDown, at: NSPoint(x: 600, y: 200)))
        // The pointer moves up the window by 250 points, so the paper does too.
        canvas.documentView.mouseDragged(with: try mouse(.leftMouseDragged, at: NSPoint(x: 600, y: 450)))
        canvas.documentView.mouseUp(with: try mouse(.leftMouseUp, at: NSPoint(x: 600, y: 450)))
        canvas.documentView.keyUp(with: try space(.keyUp))
        XCTAssertFalse(canvas.documentView.spaceHeld)
        XCTAssertEqual(canvas.visibleRect.minY - start, 250 / 1.25, accuracy: 1)
    }

    func testMiddleButtonDragPans() throws {
        load(pages: 5)
        let start = canvas.visibleRect.minY
        func middle(_ type: CGEventType, y: CGFloat) throws -> NSEvent {
            let event = try XCTUnwrap(CGEvent(
                mouseEventSource: nil, mouseType: type, mouseCursorPosition: .zero, mouseButton: .center
            ))
            event.setIntegerValueField(.mouseEventButtonNumber, value: 2)
            // CGEvent y points down the screen.
            event.location = CGPoint(x: 300, y: y)
            return try XCTUnwrap(NSEvent(cgEvent: event))
        }
        let down = try middle(.otherMouseDown, y: 500)
        let drag = try middle(.otherMouseDragged, y: 375)
        XCTAssertEqual(down.buttonNumber, 2)
        canvas.documentView.otherMouseDown(with: down)
        canvas.documentView.otherMouseDragged(with: drag)
        canvas.documentView.otherMouseUp(with: try middle(.otherMouseUp, y: 375))
        let moved = drag.locationInWindow.y - down.locationInWindow.y
        XCTAssertEqual(moved, 125, accuracy: 0.5)
        XCTAssertEqual(canvas.visibleRect.minY - start, moved / 1.25, accuracy: 1)
    }

    func testCommandScrollWheelZooms() throws {
        load(pages: 3)
        func wheel(_ delta: Int32) throws -> NSEvent {
            let event = try XCTUnwrap(CGEvent(
                scrollWheelEvent2Source: nil, units: .pixel, wheelCount: 1, wheel1: delta, wheel2: 0, wheel3: 0
            ))
            event.flags = .maskCommand
            return try XCTUnwrap(NSEvent(cgEvent: event))
        }
        canvas.scrollView.scrollWheel(with: try wheel(40))
        XCTAssertGreaterThan(canvas.viewport.zoomPercent, 125)
        let zoomed = canvas.viewport.zoomPercent
        canvas.scrollView.scrollWheel(with: try wheel(-40))
        XCTAssertLessThan(canvas.viewport.zoomPercent, zoomed)
    }

    func testMenuActionsReachTheCanvas() {
        // From the focused document view, the responder chain reaches the controller.
        var responder: NSResponder? = canvas.documentView
        while let next = responder, next !== canvas { responder = next.nextResponder }
        XCTAssertTrue(responder === canvas)
        // With the focus elsewhere, the window controller forwards zoom and navigation.
        let controller = EditorWindowController()
        let target = controller.supplementalTarget(
            forAction: #selector(CanvasViewController.zoomIn(_:)), sender: nil
        )
        XCTAssertTrue(target as AnyObject? === controller.editorViewController.canvasViewController)
        XCTAssertTrue(controller.window?.initialFirstResponder === controller.editorViewController.canvasViewController.documentView)
    }
}
