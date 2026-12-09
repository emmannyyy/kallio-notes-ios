import AppKit
import XCTest
import XoppCore
@testable import KallioMac

/// Text boxes through the real controller, canvas and overlay, in a window that is never shown.
final class TextToolTests: XCTestCase {
    private static let suite = "TextToolTests"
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
    private var tool: TextToolController { canvas.textTool! }
    private var texts: [TextBox] {
        editingLayer(page).layer.elements.compactMap { element in
            if case .text(let box) = element { return box }
            return nil
        }
    }
    private var elementCount: Int { editingLayer(page).layer.elements.count }

    func testEmptyNewBoxCommitsNothing() {
        tool.open(page: 0, x: 100, y: 100)
        XCTAssertTrue(tool.isEditing)
        tool.commit()
        XCTAssertFalse(tool.isEditing)
        XCTAssertEqual(elementCount, 0)
        XCTAssertFalse(state.canUndo)
        XCTAssertFalse(notebook.isDocumentEdited)
    }

    func testCreateTextBoxCommitsAndUndoes() throws {
        let revision = page.revision
        tool.open(page: 0, x: 100, y: 120)
        tool.setTextForTest("Hello\nWorld")
        tool.commit()

        XCTAssertEqual(texts.count, 1)
        let box = try XCTUnwrap(texts.first)
        XCTAssertEqual(box.text, "Hello\nWorld")
        XCTAssertEqual(box.font, "Sans")
        XCTAssertEqual(box.size, 12)
        XCTAssertEqual(box.color, black)
        XCTAssertEqual(box.matrix.x, 100, accuracy: 0.001)
        XCTAssertEqual(box.matrix.y, 120, accuracy: 0.001)
        XCTAssertGreaterThan(page.revision, revision)
        XCTAssertTrue(state.canUndo)

        canvas.ink!.undo()
        XCTAssertEqual(elementCount, 0)
        canvas.ink!.redo()
        XCTAssertEqual(texts.count, 1)
    }

    func testReopenExistingTextBoxEditAndClearToDelete() throws {
        tool.open(page: 0, x: 100, y: 120)
        tool.setTextForTest("First")
        tool.commit()
        XCTAssertEqual(texts.count, 1)

        tool.open(page: 0, x: 105, y: 125)
        XCTAssertTrue(tool.isEditing)
        XCTAssertEqual(tool.editorText, "First")
        tool.setTextForTest("Second")
        tool.commit()
        XCTAssertEqual(texts.count, 1)
        XCTAssertEqual(texts.first?.text, "Second")

        tool.open(page: 0, x: 105, y: 125)
        XCTAssertEqual(tool.editorText, "Second")
        tool.setTextForTest("")
        tool.commit()
        XCTAssertEqual(elementCount, 0)

        canvas.ink!.undo()
        XCTAssertEqual(texts.count, 1)
        XCTAssertEqual(texts.first?.text, "Second")
    }

    func testRestyleWhileEditingAppliesToCommittedBox() throws {
        tool.open(page: 0, x: 100, y: 100)
        tool.setTextForTest("Styled")
        state.textFont = "Arial Bold"
        state.setTextSize(24)
        state.setTextColor(Rgba(r: 255, g: 0, b: 0))
        tool.commit()

        let box = try XCTUnwrap(texts.first)
        XCTAssertEqual(box.font, "Arial Bold")
        XCTAssertEqual(box.size, 24)
        XCTAssertEqual(box.color, Rgba(r: 255, g: 0, b: 0))
    }

    func testWrapHandleClampingAndBakeTextWraps() throws {
        tool.open(page: 0, x: 100, y: 100)
        tool.setWrap(10)
        XCTAssertEqual(tool.editorWrap, 24, accuracy: 0.001, "clamped to 2 x the 12 pt size")
        tool.setWrap(5000)
        XCTAssertLessThanOrEqual(tool.editorWrap, page.width - 100)
        tool.setWrap(120)
        XCTAssertEqual(tool.editorWrap, 120, accuracy: 0.001)

        tool.setTextForTest("one two three four five six seven eight")
        tool.commit()

        let box = try XCTUnwrap(texts.first)
        XCTAssertTrue(box.text.contains("\n"), "the wrap is baked in as newlines")
        XCTAssertNil(box.wrap, "a file without wrap widths stores none")
    }

    func testSwitchingToolCommitsOpenEditor() {
        state.tool = .text
        tool.open(page: 0, x: 100, y: 100)
        tool.setTextForTest("Auto")
        state.tool = .pen
        XCTAssertFalse(tool.isEditing)
        XCTAssertEqual(texts.first?.text, "Auto")
    }

    func testEditorStatePersistsTextPreferences() {
        state.textFont = "Arial Bold"
        state.setTextSize(24)
        state.setTextColor(Rgba(r: 255, g: 0, b: 0))

        let again = EditorState(defaults: UserDefaults(suiteName: Self.suite)!)
        XCTAssertEqual(again.textFont, "Arial Bold")
        XCTAssertEqual(again.textSize, 24)
        XCTAssertEqual(again.textColor, Rgba(r: 255, g: 0, b: 0))
    }

    func testWrapHandleDragUsesDocumentCoordinates() throws {
        tool.open(page: 0, x: 100, y: 100)
        tool.setTextForTest("one two three four five six seven eight")
        tool.setWrap(120)
        XCTAssertEqual(tool.editorWrap, 120, accuracy: 0.001)

        let handle = try XCTUnwrap(canvas.documentView.subviews.compactMap { $0 as? MacTextWrapHandle }.first)
        let startDoc = NSPoint(x: handle.frame.midX, y: handle.frame.midY)
        func mouseEvent(_ type: NSEvent.EventType, dx: CGFloat) throws -> NSEvent {
            let docPoint = NSPoint(x: startDoc.x + dx, y: startDoc.y)
            let windowPoint = canvas.documentView.convert(docPoint, to: nil)
            return try XCTUnwrap(NSEvent.mouseEvent(
                with: type,
                location: windowPoint,
                modifierFlags: [],
                timestamp: 1,
                windowNumber: window.windowNumber,
                context: nil,
                eventNumber: 0,
                clickCount: 1,
                pressure: 1
            ))
        }

        handle.mouseDown(with: try mouseEvent(.leftMouseDown, dx: 0))
        handle.mouseDragged(with: try mouseEvent(.leftMouseDragged, dx: 25))
        XCTAssertEqual(tool.editorWrap, 145, accuracy: 1.0)
        handle.mouseDragged(with: try mouseEvent(.leftMouseDragged, dx: 55))
        XCTAssertEqual(tool.editorWrap, 175, accuracy: 1.0)
        handle.mouseUp(with: try mouseEvent(.leftMouseUp, dx: 55))
    }
}
