import XCTest
@testable import KallioMac

final class DocumentTitleTests: XCTestCase {
    func testNotebookNameStripsKnownExtensions() {
        XCTAssertEqual(DocumentTitle.notebookName("Lecture 3.xopp"), "Lecture 3")
        XCTAssertEqual(DocumentTitle.notebookName("Old.XOJ"), "Old")
        XCTAssertEqual(DocumentTitle.notebookName("Maths.v2.kallio"), "Maths.v2")
        XCTAssertEqual(DocumentTitle.notebookName("Handout.pdf"), "Handout")
    }

    func testNotebookNameLeavesOtherNamesAlone() {
        XCTAssertEqual(DocumentTitle.notebookName("Untitled"), "Untitled")
        XCTAssertEqual(DocumentTitle.notebookName("notes.txt"), "notes.txt")
    }

    func testWindowTitle() {
        XCTAssertEqual(DocumentTitle.windowTitle("Lecture 3.xopp"), "Lecture 3 — Kallio Notes")
        XCTAssertEqual(DocumentTitle.windowTitle("Untitled"), "Untitled — Kallio Notes")
    }
}
