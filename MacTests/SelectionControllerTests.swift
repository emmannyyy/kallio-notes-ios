import AppKit
import XCTest
import XoppCore
import XoppRender
@testable import KallioMac

/// Selection through the real controller, canvas and overlays, in a window that is never shown.
final class SelectionControllerTests: XCTestCase {
    private static let suite = "SelectionControllerTests"
    private var window: NSWindow!
    private var canvas: CanvasViewController!
    private var state: EditorState!
    private var notebook: NotebookDocument!
    private var board: NSPasteboard!
    private var clipboard: MacClipboard!

    override func setUp() {
        super.setUp()
        UserDefaults.standard.removePersistentDomain(forName: Self.suite)
        state = EditorState(defaults: UserDefaults(suiteName: Self.suite)!)
        // Never the system pasteboard: a unique one is released in tearDown.
        board = NSPasteboard.withUniqueName()
        clipboard = MacClipboard(pasteboard: board)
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
        canvas.attachInput(state: state, clipboard: clipboard)
        window.layoutIfNeeded()
        notebook = NotebookDocument(model: blankLinedDocument())
        canvas.load(notebook)
        window.layoutIfNeeded()
        state.tool = .select
        addStrokes()
    }

    override func tearDown() {
        canvas.unload()
        window.contentViewController = nil
        window = nil
        canvas = nil
        state = nil
        notebook = nil
        clipboard = nil
        board.releaseGlobally()
        board = nil
        UserDefaults.standard.removePersistentDomain(forName: Self.suite)
        super.tearDown()
    }

    // MARK: Fixtures

    private var page: Page { notebook.model.pages[0] }

    private var strokes: [Stroke] {
        page.layers[0].elements.compactMap(\.stroke)
    }

    /// Three separate short strokes at (50,50)–(80,80), (150,150)–(180,180), (300,300)–(330,330).
    private func addStrokes() {
        let runs: [(CGPoint, CGPoint)] = [
            (CGPoint(x: 50, y: 50), CGPoint(x: 80, y: 80)),
            (CGPoint(x: 150, y: 150), CGPoint(x: 180, y: 180)),
            (CGPoint(x: 300, y: 300), CGPoint(x: 330, y: 330)),
        ]
        for (start, end) in runs {
            let stroke = Stroke(
                tool: "pen",
                color: Rgba(r: 0, g: 0, b: 0),
                width: 2,
                points: [
                    StrokePoint(x: start.x, y: start.y, z: noPressure),
                    StrokePoint(x: end.x, y: end.y, z: noPressure),
                ]
            )
            _ = try? insertElements(notebook.model, pageIndex: 0, elements: [.stroke(stroke)])
        }
    }

    private func windowPoint(_ x: Double, _ y: Double) -> NSPoint {
        let frame = canvas.pageFrame(0)
        return canvas.documentView.convert(NSPoint(x: frame.minX + x, y: frame.minY + y), to: nil)
    }

    private func mouse(_ type: NSEvent.EventType, _ x: Double, _ y: Double) throws -> NSEvent {
        try XCTUnwrap(NSEvent.mouseEvent(
            with: type, location: windowPoint(x, y), modifierFlags: [], timestamp: 1,
            windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1,
            pressure: 1
        ))
    }

    private func key(_ code: UInt16, modifiers: NSEvent.ModifierFlags = []) throws -> NSEvent {
        try XCTUnwrap(NSEvent.keyEvent(
            with: .keyDown, location: .zero, modifierFlags: modifiers, timestamp: 0,
            windowNumber: window.windowNumber, context: nil, characters: "",
            charactersIgnoringModifiers: "", isARepeat: false, keyCode: code
        ))
    }

    private func selectionBox() throws -> Box {
        let selection = try XCTUnwrap(canvas.selection?.selection)
        let boxes = selection.indexes.compactMap { index -> Box? in
            guard page.layers.indices.contains(selection.layerIndex),
                  page.layers[selection.layerIndex].elements.indices.contains(index) else { return nil }
            return elementBox(page.layers[selection.layerIndex].elements[index], measure: measureTextBox)
        }
        return try XCTUnwrap(unionBox(boxes))
    }

    // MARK: Selecting

    func testRectangleAndLassoSelectAndTapFallback() throws {
        canvas.selection?.feedDrag(
            page: 0, from: CGPoint(x: 40, y: 40), to: CGPoint(x: 200, y: 200), lasso: false
        )
        XCTAssertEqual(try XCTUnwrap(canvas.selection?.selection).indexes.count, 2)

        canvas.selection?.feedDrag(
            page: 0, from: CGPoint(x: 280, y: 280), to: CGPoint(x: 350, y: 350), lasso: true
        )
        let lasso = try XCTUnwrap(canvas.selection?.selection)
        XCTAssertEqual(lasso.indexes, [2])

        // A click (no travel) with nothing enclosed falls back to the element under the point.
        canvas.selection?.feedDrag(
            page: 0, from: CGPoint(x: 165, y: 165), to: CGPoint(x: 165, y: 165), lasso: false
        )
        XCTAssertEqual(try XCTUnwrap(canvas.selection?.selection).indexes, [1])
    }

    // MARK: Move

    func testMoveLiftsSpriteWithZeroTileRendersAndOneUndoStep() throws {
        canvas.selection?.feedDrag(
            page: 0, from: CGPoint(x: 40, y: 40), to: CGPoint(x: 100, y: 100), lasso: false
        )
        XCTAssertEqual(try XCTUnwrap(canvas.selection?.selection).indexes, [0])
        let before = try XCTUnwrap(strokes.first)
        XCTAssertEqual(before.points.first?.x, 50)
        XCTAssertEqual(before.points.first?.y, 50)

        canvas.selection?.feedMove(
            page: 0, from: CGPoint(x: 65, y: 65), to: CGPoint(x: 105, y: 90)
        )
        let after = try XCTUnwrap(strokes.first)
        XCTAssertEqual(after.points.first?.x ?? 0, 90, accuracy: 0.001)
        XCTAssertEqual(after.points.first?.y ?? 0, 75, accuracy: 0.001)
        XCTAssertEqual(canvas.selection?.rendersDuringDrag, 0)
        XCTAssertEqual(canvas.selection?.passes, 2)
        XCTAssertFalse(try XCTUnwrap(canvas.selection).hasLiveSprite)
        XCTAssertTrue(canvas.ink!.canUndo)

        canvas.ink!.undo()
        let restored = try XCTUnwrap(strokes.first)
        XCTAssertEqual(restored.points.first?.x ?? 0, 50, accuracy: 0.001)
        XCTAssertEqual(restored.points.first?.y ?? 0, 50, accuracy: 0.001)
    }

    // MARK: Resize

    func testResizeWithAndWithoutKeepWidth() throws {
        canvas.selection?.feedDrag(
            page: 0, from: CGPoint(x: 40, y: 40), to: CGPoint(x: 100, y: 100), lasso: false
        )
        let box = try selectionBox()
        let doubled = CGPoint(
            x: box.minX + (box.maxX - box.minX) * 2,
            y: box.minY + (box.maxY - box.minY) * 2
        )
        canvas.selection?.feedResize(page: 0, handleId: "se", to: doubled)
        XCTAssertEqual(try XCTUnwrap(strokes.first).width, 4, accuracy: 0.001)
        XCTAssertTrue(canvas.ink!.canUndo)

        canvas.ink!.undo()
        XCTAssertEqual(try XCTUnwrap(strokes.first).width, 2, accuracy: 0.001)

        state.selectKeepWidth = true
        let restoredBox = try selectionBox()
        let doubledAgain = CGPoint(
            x: restoredBox.minX + (restoredBox.maxX - restoredBox.minX) * 2,
            y: restoredBox.minY + (restoredBox.maxY - restoredBox.minY) * 2
        )
        canvas.selection?.feedResize(page: 0, handleId: "se", to: doubledAgain)
        XCTAssertEqual(try XCTUnwrap(strokes.first).width, 2, accuracy: 0.001)
    }

    // MARK: Rotate

    func testRotate15DegreeSnapAndUndo() throws {
        canvas.selection?.feedDrag(
            page: 0, from: CGPoint(x: 40, y: 40), to: CGPoint(x: 100, y: 100), lasso: false
        )
        canvas.selection?.feedRotate(page: 0, radians: 1.56)
        let rotated = try XCTUnwrap(strokes.first)
        // 90° about (65, 65): (50, 50) becomes (80, 50).
        XCTAssertEqual(rotated.points.first?.x ?? 0, 80, accuracy: 0.5)
        XCTAssertEqual(rotated.points.first?.y ?? 0, 50, accuracy: 0.5)

        canvas.ink!.undo()
        let restored = try XCTUnwrap(strokes.first)
        XCTAssertEqual(restored.points.first?.x ?? 0, 50, accuracy: 0.5)
        XCTAssertEqual(restored.points.first?.y ?? 0, 50, accuracy: 0.5)
    }

    // MARK: Clipboard and nudging

    func testCopyCutPasteDuplicateDeleteAndArrowNudge() throws {
        canvas.selection?.feedDrag(
            page: 0, from: CGPoint(x: 40, y: 40), to: CGPoint(x: 100, y: 100), lasso: false
        )
        canvas.selection?.copy()
        XCTAssertEqual(clipboard.elements.count, 1)

        canvas.selection?.paste()
        XCTAssertEqual(page.layers[0].elements.count, 4)
        let pasted = try XCTUnwrap(canvas.selection?.selection)
        XCTAssertEqual(pasted.indexes.count, 1)
        XCTAssertEqual(strokes[pasted.indexes[0]].points.first?.x ?? 0, 62, accuracy: 0.001)
        XCTAssertEqual(strokes[pasted.indexes[0]].points.first?.y ?? 0, 62, accuracy: 0.001)

        canvas.selection?.duplicate()
        XCTAssertEqual(page.layers[0].elements.count, 5)

        let selected = try XCTUnwrap(canvas.selection?.selection)
        let index = try XCTUnwrap(selected.indexes.first)
        let xBefore = try XCTUnwrap(strokes[index].points.first?.x)
        canvas.documentView.keyDown(with: try key(124))
        XCTAssertEqual(try XCTUnwrap(strokes[index].points.first?.x), xBefore + 1, accuracy: 0.001)

        canvas.documentView.keyDown(with: try key(124, modifiers: [.shift]))
        XCTAssertEqual(try XCTUnwrap(strokes[index].points.first?.x), xBefore + 11, accuracy: 0.001)

        canvas.selection?.cut()
        XCTAssertEqual(page.layers[0].elements.count, 4)
        canvas.ink!.undo()
        XCTAssertEqual(page.layers[0].elements.count, 5)

        // A tap picks only the original stroke, not the two nearby pasted copies.
        canvas.selection?.feedDrag(
            page: 0, from: CGPoint(x: 50, y: 50), to: CGPoint(x: 50, y: 50), lasso: false
        )
        XCTAssertEqual(try XCTUnwrap(canvas.selection?.selection).indexes, [0])
        canvas.selection?.delete()
        XCTAssertEqual(page.layers[0].elements.count, 4)
        canvas.ink!.undo()
        XCTAssertEqual(page.layers[0].elements.count, 5)
    }

    func testRecolorAndRestyleWidth() throws {
        canvas.selection?.feedDrag(
            page: 0, from: CGPoint(x: 40, y: 40), to: CGPoint(x: 100, y: 100), lasso: false
        )
        canvas.selection?.recolor(Rgba(r: 255, g: 0, b: 0))
        XCTAssertEqual(try XCTUnwrap(strokes.first).color, Rgba(r: 255, g: 0, b: 0, a: 255))
        canvas.ink!.undo()

        canvas.selection?.restyleWidth(3.5)
        XCTAssertEqual(try XCTUnwrap(strokes.first).width, 3.5, accuracy: 0.001)
        canvas.ink!.undo()
        XCTAssertEqual(try XCTUnwrap(strokes.first).width, 2, accuracy: 0.001)
    }

    // MARK: Cancelling

    func testCancelDuringLiftRestoresTilesAndModel() throws {
        canvas.selection?.feedDrag(
            page: 0, from: CGPoint(x: 40, y: 40), to: CGPoint(x: 100, y: 100), lasso: false
        )
        let original = try XCTUnwrap(try XCTUnwrap(strokes.first).points.first)
        canvas.documentView.mouseDown(with: try mouse(.leftMouseDown, 65, 65))
        canvas.documentView.mouseDragged(with: try mouse(.leftMouseDragged, 105, 90))
        let selection = try XCTUnwrap(canvas.selection)
        XCTAssertTrue(selection.hasLiveSprite)
        XCTAssertEqual(selection.rendersDuringDrag, 0)

        selection.cancel()
        XCTAssertFalse(selection.hasLiveSprite)
        let restored = try XCTUnwrap(try XCTUnwrap(strokes.first).points.first)
        XCTAssertEqual(restored.x, original.x, accuracy: 0.001)
        XCTAssertEqual(restored.y, original.y, accuracy: 0.001)
        XCTAssertFalse(canvas.ink!.canUndo)
        XCTAssertFalse(canvas.penDown)
    }

    func testScalingPastDoubledSelectionRepaintsExpandedTiles() throws {
        window.setContentSize(NSSize(width: 900, height: 900))
        window.layoutIfNeeded()
        canvas.pageDidChange(0)

        let layers = try XCTUnwrap(canvas.mountedPages[0])
        _ = canvas.renderTilesNow(page: 0, indexes: Array(layers.tiles.records.keys))
        let targetTile = try XCTUnwrap(canvas.tileIndexes(
            page: 0,
            intersecting: Box(minX: 540, minY: 600, maxX: 560, maxY: 620)
        ).first)
        let beforeImage = layers.tiles.records[targetTile]?.layer.contents as AnyObject?

        canvas.selection?.feedDrag(
            page: 0, from: CGPoint(x: 40, y: 40), to: CGPoint(x: 100, y: 100), lasso: false
        )
        canvas.selection?.feedResize(page: 0, handleId: "se", to: CGPoint(x: 560, y: 650))

        let updatedRecord = try XCTUnwrap(layers.tiles.records[targetTile])
        XCTAssertEqual(updatedRecord.imageRevision, page.revision)
        let afterImage = updatedRecord.layer.contents as AnyObject?
        XCTAssertNotNil(afterImage)
        XCTAssertFalse(afterImage === beforeImage, "far tile must re-render rather than keep its pre-scale image")
    }
}
