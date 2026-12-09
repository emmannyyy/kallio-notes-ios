import AppKit
import XCTest
import XoppCore
@testable import KallioMac

/// The eraser through the real canvas and controller, in a window that is never shown.
final class EraserControllerTests: XCTestCase {
    private static let suite = "EraserControllerTests"
    private var window: NSWindow!
    private var canvas: CanvasViewController!
    private var state: EditorState!
    private var notebook: NotebookDocument!

    override func setUp() {
        super.setUp()
        UserDefaults.standard.removePersistentDomain(forName: Self.suite)
        state = EditorState(defaults: UserDefaults(suiteName: Self.suite)!)
        window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 800, height: 600),
            styleMask: [.titled],
            backing: .buffered,
            defer: true
        )
        window.isReleasedWhenClosed = false
        canvas = CanvasViewController()
        window.contentViewController = canvas
        window.setContentSize(NSSize(width: 800, height: 600))
        canvas.attachInput(state: state)
        window.layoutIfNeeded()
        load(NotebookDocument(model: blankLinedDocument()))
    }

    override func tearDown() {
        canvas.unload()
        window.contentViewController = nil
        window = nil
        canvas = nil
        state = nil
        notebook = nil
        UserDefaults.standard.removePersistentDomain(forName: Self.suite)
        super.tearDown()
    }

    private func load(_ document: NotebookDocument) {
        notebook = document
        canvas.load(document)
        window.layoutIfNeeded()
    }

    private var page: Page { notebook.model.pages[0] }
    private var strokes: [Stroke] { editingLayer(page).layer.elements.compactMap(\.stroke) }

    // MARK: Helpers

    /// A straight stroke of `count` points `step` apart, starting at `start`.
    @discardableResult
    private func addStroke(
        from start: CGPoint,
        count: Int = 20,
        step: CGPoint = CGPoint(x: 15, y: 0),
        tool: String = "pen",
        width: Double = 0.85
    ) throws -> Stroke {
        let points = (0..<count).map { index in
            StrokePoint(
                x: Double(start.x) + Double(index) * Double(step.x),
                y: Double(start.y) + Double(index) * Double(step.y),
                z: noPressure
            )
        }
        let stroke = Stroke(tool: tool, color: Rgba(r: 40, g: 40, b: 120), width: width, points: points)
        _ = try insertStroke(notebook.model, pageIndex: 0, stroke: stroke)
        return stroke
    }

    /// The eraser's own path, in page points: one drag from the first point to the last.
    @discardableResult
    private func erase(_ points: [CGPoint], pointer: InkPointer = .mouse) -> Bool {
        let eraser = canvas.eraser!
        let took = eraser.feed(page: 0, points: [points[0]], phase: .down, pointer: pointer)
        for point in points.dropFirst() {
            eraser.feed(page: 0, points: [point], phase: .move)
        }
        eraser.feed(page: 0, points: [], phase: .up)
        return took
    }

    private func windowPoint(_ x: Double, _ y: Double) -> NSPoint {
        let frame = canvas.pageFrame(0)
        return canvas.documentView.convert(NSPoint(x: frame.minX + x, y: frame.minY + y), to: nil)
    }

    private func mouse(_ type: NSEvent.EventType, _ x: Double, _ y: Double) throws -> NSEvent {
        try XCTUnwrap(NSEvent.mouseEvent(
            with: type, location: windowPoint(x, y), modifierFlags: [], timestamp: 1,
            windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1
        ))
    }

    /// Presses through the document view's handler chain and says whether the eraser took it.
    private func eraserTookPress(at point: CGPoint, tool: EditorTool) throws -> Bool {
        state.tool = tool
        canvas.documentView.mouseDown(with: try mouse(.leftMouseDown, Double(point.x), Double(point.y)))
        return canvas.eraser!.isErasing
    }

    // MARK: Tests

    func testAWholeStrokeComesOffAsOneUndoStep() throws {
        state.tool = .eraser
        for y in [100.0, 200.0, 300.0] { try addStroke(from: CGPoint(x: 60, y: y)) }
        XCTAssertEqual(strokes.count, 3)
        XCTAssertFalse(canvas.ink!.canUndo)
        XCTAssertEqual(canvas.eraser!.width, 8.5, accuracy: 0.001)

        erase([CGPoint(x: 200, y: 200)])
        XCTAssertEqual(strokes.count, 2)
        XCTAssertTrue(strokes.allSatisfy { $0.points.allSatisfy { $0.y < 150 || $0.y > 250 } })
        XCTAssertTrue(canvas.ink!.canUndo)
        XCTAssertTrue(notebook.isDocumentEdited)

        canvas.ink!.undo()
        XCTAssertEqual(strokes.count, 3)
        XCTAssertEqual(strokes.map(\.points.count), [20, 20, 20])
        XCTAssertEqual(try XCTUnwrap(strokes[1].points.first).x, 60, accuracy: 0.001)
    }

    func testASplitStrokeLeavesTwoPieces() throws {
        state.tool = .eraser
        state.eraserMode = .standard
        try addStroke(from: CGPoint(x: 40, y: 100), count: 20, step: CGPoint(x: 5, y: 0))
        XCTAssertEqual(strokes.count, 1)

        erase([CGPoint(x: 87.5, y: 100)])
        XCTAssertEqual(strokes.count, 2)
        XCTAssertLessThan(strokes.reduce(0) { $0 + $1.points.count }, 20)
        XCTAssertTrue(canvas.ink!.canUndo)
        canvas.ink!.undo()
        XCTAssertEqual(strokes.count, 1)
        XCTAssertEqual(strokes[0].points.count, 20)
    }

    func testHighlighterOnlyErasesTheHighlighter() throws {
        state.tool = .eraser
        state.eraserHighlighterOnly = true
        try addStroke(from: CGPoint(x: 80, y: 200))
        try addStroke(from: CGPoint(x: 200, y: 120), step: CGPoint(x: 0, y: 10), tool: "highlighter", width: 8.5)
        XCTAssertEqual(strokes.count, 2)

        // The pen and the highlighter cross at one point: only the highlighter goes.
        erase([CGPoint(x: 200, y: 200)])
        XCTAssertEqual(strokes.count, 1)
        XCTAssertEqual(strokes.first?.tool, "pen")
        XCTAssertTrue(canvas.ink!.canUndo)
    }

    func testADragOverEmptyPaperPushesNothing() throws {
        state.tool = .eraser
        try addStroke(from: CGPoint(x: 60, y: 60))
        XCTAssertFalse(canvas.ink!.canUndo)

        erase([CGPoint(x: 420, y: 700), CGPoint(x: 440, y: 720)])
        XCTAssertEqual(strokes.count, 1)
        XCTAssertFalse(canvas.ink!.canUndo)
    }

    func testTheTabletEraserEndErasesWithThePenTool() throws {
        state.tool = .pen
        for y in [100.0, 200.0, 300.0] { try addStroke(from: CGPoint(x: 60, y: y)) }
        XCTAssertEqual(strokes.count, 3)

        XCTAssertTrue(erase([CGPoint(x: 200, y: 300)], pointer: .eraser))
        XCTAssertEqual(strokes.count, 2)
        XCTAssertTrue(canvas.ink!.canUndo)
    }

    func testTheEraserTakesTheEraserToolOnlyOnAPage() throws {
        // The pen's press on a page is the pen's.
        XCTAssertFalse(try eraserTookPress(at: CGPoint(x: 200, y: 200), tool: .pen))
        canvas.documentView.cancelActiveInput()

        // A press on the desk is nobody's: it never erases page 0.
        XCTAssertFalse(try eraserTookPress(at: CGPoint(x: -80, y: 200), tool: .eraser))
        XCTAssertFalse(canvas.penDown)

        XCTAssertTrue(try eraserTookPress(at: CGPoint(x: 200, y: 200), tool: .eraser))
        XCTAssertTrue(canvas.penDown)
        canvas.documentView.mouseUp(with: try mouse(.leftMouseUp, 200, 200))
        XCTAssertFalse(canvas.penDown)
    }
}
