import AppKit
import XCTest
import XoppCore
@testable import KallioMac

/// Ink through the real controller, canvas and wet view, in a window that is never shown.
final class InkCommitTests: XCTestCase {
    private static let suite = "InkCommitTests"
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

    private func windowPoint(_ x: Double, _ y: Double) -> NSPoint {
        let frame = canvas.pageFrame(0)
        return canvas.documentView.convert(NSPoint(x: frame.minX + x, y: frame.minY + y), to: nil)
    }

    @discardableResult
    private func feed(_ x: Double, _ y: Double, _ phase: InkPhase, at index: Int, pointer: InkPointer = .mouse) -> Bool {
        canvas.ink!.feed(
            locationInWindow: windowPoint(x, y),
            timestamp: 100 + Double(index) / 240,
            pointer: pointer,
            pressure: 0.6,
            phase: phase
        )
    }

    /// Twenty samples, 5 pt apart, along a gentle slope.
    private func draw(from start: CGPoint = CGPoint(x: 60, y: 80), pointer: InkPointer = .mouse) {
        for index in 0..<20 {
            let phase: InkPhase = index == 0 ? .down : (index == 19 ? .up : .move)
            feed(start.x + Double(index) * 5, start.y + Double(index), phase, at: index, pointer: pointer)
        }
    }

    func testAStrokeIsOneElementAndUndoAndRedoWork() throws {
        XCTAssertGreaterThan(try XCTUnwrap(canvas.wetView).canvasWidth, 0)
        XCTAssertEqual(strokes.count, 0)
        XCTAssertFalse(state.canUndo)
        let revision = page.revision

        draw()
        XCTAssertEqual(strokes.count, 1)
        let stroke = try XCTUnwrap(strokes.first)
        XCTAssertEqual(stroke.tool, "pen")
        XCTAssertEqual(stroke.color, state.penColor)
        XCTAssertEqual(stroke.width, state.penWidth)
        XCTAssertEqual(stroke.points.first!.x, 60, accuracy: 0.01)
        XCTAssertEqual(stroke.points.last!.x, 155, accuracy: 0.01)
        XCTAssertGreaterThan(page.revision, revision)
        XCTAssertTrue(state.canUndo)
        XCTAssertFalse(state.canRedo)
        XCTAssertTrue(notebook.isDocumentEdited)
        XCTAssertFalse(canvas.penDown)

        let committed = page.revision
        canvas.documentView.undo(nil)
        XCTAssertEqual(strokes.count, 0)
        XCTAssertGreaterThan(page.revision, committed)
        XCTAssertTrue(state.canRedo)
        XCTAssertFalse(state.canUndo)
        XCTAssertFalse(notebook.isDocumentEdited)

        canvas.documentView.redo(nil)
        XCTAssertEqual(strokes.count, 1)
        XCTAssertTrue(state.canUndo)
        XCTAssertFalse(state.canRedo)
        XCTAssertTrue(notebook.isDocumentEdited)
    }

    func testUndoItemsFollowTheHistory() {
        func enabled(_ action: Selector) -> Bool {
            canvas.documentView.validateMenuItem(NSMenuItem(title: "", action: action, keyEquivalent: ""))
        }
        let undo = #selector(CanvasDocumentView.undo(_:))
        let redo = #selector(CanvasDocumentView.redo(_:))
        XCTAssertFalse(enabled(undo))
        XCTAssertFalse(enabled(redo))
        draw()
        XCTAssertTrue(enabled(undo))
        canvas.ink!.undo()
        XCTAssertFalse(enabled(undo))
        XCTAssertTrue(enabled(redo))
        XCTAssertNil(notebook.undoManager)
    }

    func testAHighlighterStroke() throws {
        state.tool = .highlighter
        draw()
        let stroke = try XCTUnwrap(strokes.first)
        XCTAssertEqual(stroke.tool, "highlighter")
        XCTAssertEqual(stroke.color.a, 0x7f)
        XCTAssertEqual(stroke.color.r, state.highlighterColor.r)
        XCTAssertEqual(stroke.color.g, state.highlighterColor.g)
        XCTAssertEqual(stroke.color.b, state.highlighterColor.b)
        XCTAssertEqual(stroke.width, state.highlighterWidth)
    }

    func testOnlyTheFountainPenUsesTabletPressure() throws {
        draw(pointer: .pen)
        XCTAssertTrue(try XCTUnwrap(strokes.last).points.allSatisfy { $0.z == noPressure })
        state.penType = .fountain
        draw(from: CGPoint(x: 60, y: 200), pointer: .pen)
        XCTAssertTrue(try XCTUnwrap(strokes.last).points.dropLast().allSatisfy { $0.z > 0 })
    }

    func testOtherToolsAndTheDeskAndTheEraserEndDoNotDraw() {
        state.tool = .eraser
        XCTAssertFalse(feed(60, 80, .down, at: 0))
        state.tool = .pen
        XCTAssertFalse(feed(-30, 80, .down, at: 0))
        XCTAssertFalse(canvas.penDown)

        // The eraser end is turned away, so nothing else draws with it, and arms nothing.
        NSEvent.isMouseCoalescingEnabled = true
        XCTAssertFalse(feed(60, 80, .down, at: 0, pointer: .eraser))
        XCTAssertTrue(NSEvent.isMouseCoalescingEnabled)
        XCTAssertFalse(canvas.penDown)
        feed(90, 90, .move, at: 1, pointer: .eraser)
        feed(90, 90, .up, at: 2, pointer: .eraser)
        XCTAssertEqual(strokes.count, 0)
        XCTAssertFalse(state.canUndo)
    }

    func testCoalescingAndThePenDownFreezeAreRestored() {
        feed(60, 80, .down, at: 0)
        XCTAssertFalse(NSEvent.isMouseCoalescingEnabled)
        XCTAssertTrue(canvas.penDown)
        feed(90, 80, .move, at: 1)
        canvas.ink!.cancel()
        XCTAssertTrue(NSEvent.isMouseCoalescingEnabled)
        XCTAssertFalse(canvas.penDown)
        XCTAssertFalse(canvas.wetView!.hasInk)
        XCTAssertEqual(strokes.count, 0)

        draw()
        XCTAssertTrue(NSEvent.isMouseCoalescingEnabled)
        XCTAssertFalse(canvas.penDown)
    }

    func testAScrollOrAZoomCancelsTheStroke() {
        feed(60, 80, .down, at: 0)
        feed(90, 80, .move, at: 1)
        canvas.scroll(to: CGPoint(x: canvas.visibleRect.minX, y: 120))
        XCTAssertFalse(canvas.ink!.isDrawing)
        feed(90, 80, .up, at: 2)
        XCTAssertEqual(strokes.count, 0)

        feed(60, 200, .down, at: 3)
        canvas.zoomIn(nil)
        XCTAssertFalse(canvas.ink!.isDrawing)
        XCTAssertEqual(strokes.count, 0)
    }

    func testToolKeysSwitchToolsAndEndAStroke() throws {
        func key(_ characters: String, code: UInt16 = 0, modifiers: NSEvent.ModifierFlags = []) throws -> NSEvent {
            try XCTUnwrap(NSEvent.keyEvent(
                with: .keyDown, location: .zero, modifierFlags: modifiers, timestamp: 0,
                windowNumber: window.windowNumber, context: nil, characters: characters,
                charactersIgnoringModifiers: characters, isARepeat: false, keyCode: code
            ))
        }
        let expected: [(String, EditorTool)] = [
            ("h", .highlighter), ("e", .eraser), ("s", .select), ("t", .text), ("a", .shape),
            ("l", .laser), ("v", .select), ("p", .pen), ("r", .select),
        ]
        for (characters, tool) in expected {
            canvas.documentView.keyDown(with: try key(characters))
            XCTAssertEqual(state.tool, tool, characters)
        }
        canvas.documentView.keyDown(with: try key("p", modifiers: [.shift]))
        XCTAssertEqual(state.tool, .select)

        state.tool = .pen
        feed(60, 80, .down, at: 0)
        canvas.documentView.keyDown(with: try key("h"))
        XCTAssertFalse(canvas.ink!.isDrawing)
        XCTAssertEqual(strokes.count, 0)
    }

    func testEscapeCancelsADragFromTheMouse() throws {
        func mouse(_ type: NSEvent.EventType, _ x: Double, _ y: Double) throws -> NSEvent {
            try XCTUnwrap(NSEvent.mouseEvent(
                with: type, location: windowPoint(x, y), modifierFlags: [], timestamp: 1,
                windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1
            ))
        }
        canvas.documentView.mouseDown(with: try mouse(.leftMouseDown, 60, 80))
        canvas.documentView.mouseDragged(with: try mouse(.leftMouseDragged, 90, 90))
        XCTAssertTrue(canvas.ink!.isDrawing)
        canvas.documentView.keyDown(with: try XCTUnwrap(NSEvent.keyEvent(
            with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0,
            windowNumber: window.windowNumber, context: nil, characters: "\u{1b}",
            charactersIgnoringModifiers: "\u{1b}", isARepeat: false, keyCode: 53
        )))
        canvas.documentView.mouseUp(with: try mouse(.leftMouseUp, 120, 100))
        XCTAssertEqual(strokes.count, 0)

        // The same events draw when nothing cancels them.
        canvas.documentView.mouseDown(with: try mouse(.leftMouseDown, 60, 80))
        canvas.documentView.mouseDragged(with: try mouse(.leftMouseDragged, 90, 90))
        canvas.documentView.mouseUp(with: try mouse(.leftMouseUp, 120, 100))
        XCTAssertEqual(strokes.count, 1)
    }

    func testAScribbleErasesWhatItCrossesAsOneUndoStep() {
        // One line, then a fast left-right scratch over it.
        draw(from: CGPoint(x: 100, y: 100))
        XCTAssertEqual(strokes.count, 1)
        var index = 0
        feed(110, 100, .down, at: index)
        for pass in 0..<8 {
            for step in 0...10 {
                index += 1
                let along = pass % 2 == 0 ? Double(step) / 10 : 1 - Double(step) / 10
                feed(110 + along * 60, 100 + Double(pass) * 2, .move, at: index)
            }
        }
        feed(110, 116, .up, at: index + 1)
        XCTAssertEqual(strokes.count, 0)
        canvas.ink!.undo()
        XCTAssertEqual(strokes.count, 1)
    }

    func testAStructureStepIsUndoneWithANewLayout() throws {
        let model = notebook.model
        let step = try XCTUnwrap(appendPages(model, makePdfPages(sizes: [(width: 400, height: 300)], firstPdfPage: 0, filename: "a.pdf")))
        canvas.ink!.pushStructure(step, pages: [1])
        XCTAssertEqual(canvas.mount.placements.count, 2)
        XCTAssertTrue(state.canUndo)
        canvas.ink!.undo()
        XCTAssertEqual(canvas.mount.placements.count, 1)
        canvas.ink!.redo()
        XCTAssertEqual(canvas.mount.placements.count, 2)
    }

    func testANewModelStartsAFreshHistory() {
        draw()
        XCTAssertTrue(state.canUndo)
        load(NotebookDocument(model: blankLinedDocument()))
        XCTAssertFalse(state.canUndo)
        draw()
        canvas.ink!.undo()
        XCTAssertEqual(strokes.count, 0)
    }

    func testAWhiteboardGrowsWithoutMovingOrBecomingEdited() {
        load(NotebookDocument(whiteboard: ()))
        let width = notebook.model.pages[0].width
        // Pan to the right edge: the board gets wider and the view stays where it was put.
        let target = CGPoint(x: width - canvas.visibleRect.width, y: 40)
        canvas.scroll(to: target)
        canvas.reveal(page: 0)
        let origin = canvas.visibleRect.origin
        canvas.growBoard()
        XCTAssertGreaterThan(notebook.model.pages[0].width, width)
        XCTAssertEqual(canvas.mount.placements[0].width, notebook.model.pages[0].width)
        XCTAssertEqual(canvas.documentView.frame.width, CGFloat(notebook.model.pages[0].width), accuracy: 1)
        XCTAssertEqual(canvas.visibleRect.minX, origin.x, accuracy: 0.5)
        XCTAssertEqual(canvas.visibleRect.minY, origin.y, accuracy: 0.5)
        XCTAssertFalse(notebook.isDocumentEdited)
    }

    func testTheWindowControllerForwardsUndoToTheCanvas() {
        let controller = EditorWindowController()
        let documentView = controller.editorViewController.canvasViewController.documentView
        for action in [#selector(CanvasDocumentView.undo(_:)), #selector(CanvasDocumentView.redo(_:))] {
            let target = controller.supplementalTarget(forAction: action, sender: nil)
            XCTAssertTrue(target as AnyObject? === documentView)
        }
        XCTAssertNotNil(controller.editorViewController.canvasViewController.ink)
    }

    func testTheWetViewTakesNoClicksAndCoversTheViewport() throws {
        let wet = try XCTUnwrap(canvas.wetView)
        XCTAssertNil(wet.hitTest(NSPoint(x: 100, y: 100)))
        XCTAssertEqual(wet.frame, canvas.scrollView.contentView.frame)
        XCTAssertTrue(wet.superview === canvas.scrollView)
        // Held ink goes into its own view as a bitmap and clears again.
        feed(60, 80, .down, at: 0)
        feed(120, 100, .move, at: 1)
        wet.handOff { context, rect in context.fill(rect) }
        XCTAssertTrue(wet.heldView.hasImage)
        wet.clearHeld()
        XCTAssertFalse(wet.heldView.hasImage)
        canvas.ink!.cancel()
    }

    func testAScribbleRepaintsNonStrokeElementsOnOtherTiles() throws {
        window.setContentSize(NSSize(width: 900, height: 700))
        window.layoutIfNeeded()

        // Put one stroke on tile (0,0) and a text box on tile (1,0) past x = 512.
        draw(from: CGPoint(x: 100, y: 100))
        let ghostText = TextBox(
            kind: .text,
            font: "Sans",
            size: 18,
            color: Rgba(r: 0, g: 0, b: 0),
            matrix: .translation(x: 530, y: 95),
            text: "GHOST"
        )
        let edit = try insertElements(notebook.model, pageIndex: 0, elements: [.text(ghostText)])
        canvas.ink!.push([edit])
        canvas.pageDidChange(0)

        let layers = try XCTUnwrap(canvas.mountedPages[0])
        _ = canvas.renderTilesNow(page: 0, indexes: Array(layers.tiles.records.keys))
        let textTile = try XCTUnwrap(canvas.tileIndexes(
            page: 0,
            intersecting: Box(minX: 530, minY: 95, maxX: 575, maxY: 120)
        ).first)
        let beforeImage = layers.tiles.records[textTile]?.layer.contents as AnyObject?

        var index = 0
        feed(100, 100, .down, at: index)
        for pass in 0..<8 {
            for step in 0...20 {
                index += 1
                let t = pass % 2 == 0 ? Double(step) / 20 : 1 - Double(step) / 20
                feed(100 + t * 470, 106 + Double(pass) * 1.5, .move, at: index)
            }
        }
        feed(100, 120, .up, at: index + 1)

        XCTAssertTrue(editingLayer(page).layer.elements.isEmpty)
        let afterRecord = try XCTUnwrap(layers.tiles.records[textTile])
        XCTAssertEqual(afterRecord.imageRevision, page.revision)
        let afterImage = afterRecord.layer.contents as AnyObject?
        XCTAssertNotNil(afterImage)
        XCTAssertFalse(afterImage === beforeImage, "tile holding erased text must re-render")
    }
}
