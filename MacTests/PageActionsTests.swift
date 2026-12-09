import XCTest
import XoppCore
@testable import KallioMac

/// Card 007: `PageActions` applies each page command to the model and records exactly one
/// undo step through the recording `push`.
final class PageActionsTests: XCTestCase {
    private var pushes: [(step: StructureStep, pages: [Int])] = []

    override func setUp() {
        super.setUp()
        pushes = []
    }

    private func actions(_ document: XoppDocument, history: History) -> PageActions {
        PageActions(model: document) { [self] step, pages in
            history.pushStructure(step, document: document, pages: pages)
            pushes.append((step, pages))
        }
    }

    /// A blank booklet with three blank lined pages.
    private func threePages() throws -> XoppDocument {
        let document = blankLinedDocument()
        _ = try insertBlankPage(document, 1, like: 0)
        _ = try insertBlankPage(document, 2, like: 0)
        return document
    }

    func testInsertAfterAddsOnePageAndUndoRestoresThree() throws {
        let document = try threePages()
        let history = History()
        let pageActions = actions(document, history: history)
        XCTAssertEqual(document.pages.count, 3)

        let shown = try pageActions.run(.insertAfter, at: 0)

        XCTAssertEqual(shown, 1)
        XCTAssertEqual(document.pages.count, 4)
        XCTAssertEqual(pushes.count, 1)
        XCTAssertEqual(pushes.first?.pages, [])
        _ = history.undo(document)
        XCTAssertEqual(document.pages.count, 3)
    }

    func testInsertBeforeAddsOnePageAtTheIndex() throws {
        let document = try threePages()
        let pageActions = actions(document, history: History())

        let shown = try pageActions.run(.insertBefore, at: 2)

        XCTAssertEqual(shown, 2)
        XCTAssertEqual(document.pages.count, 4)
        XCTAssertEqual(pushes.count, 1)
    }

    func testDuplicateCopiesLayersAndElements() throws {
        let document = try threePages()
        let pageActions = actions(document, history: History())
        let source = document.pages[1]

        let shown = try pageActions.run(.duplicate, at: 1)

        XCTAssertEqual(shown, 2)
        XCTAssertEqual(document.pages.count, 4)
        XCTAssertEqual(
            document.pages[2].layers.map(\.elements.count),
            source.layers.map(\.elements.count)
        )
        XCTAssertEqual(document.pages[2].layers.count, source.layers.count)
    }

    func testDeleteTheOnlyPageDoesNothing() throws {
        let document = blankLinedDocument()
        let pageActions = actions(document, history: History())

        XCTAssertNil(try pageActions.run(.delete, at: 0))
        XCTAssertTrue(pushes.isEmpty)
        XCTAssertEqual(document.pages.count, 1)
    }

    func testDeleteReportsThePageToShow() throws {
        let document = try threePages()
        let pageActions = actions(document, history: History())

        XCTAssertEqual(try pageActions.run(.delete, at: 2), 1)
        XCTAssertEqual(document.pages.count, 2)
        XCTAssertEqual(pushes.count, 1)
    }

    func testMoveUpOfTheFirstPageDoesNothingAndMoveDownSwapsObjects() throws {
        let document = try threePages()
        let pageActions = actions(document, history: History())
        let first = document.pages[0]

        XCTAssertNil(try pageActions.run(.moveUp, at: 0))
        XCTAssertTrue(pushes.isEmpty)

        XCTAssertEqual(try pageActions.run(.moveDown, at: 0), 1)
        XCTAssertTrue(document.pages[1] === first)
        XCTAssertEqual(pushes.count, 1)
    }

    func testMovePagesAsAGapIndexFollowsXoppCore() throws {
        let document = try threePages()
        _ = try insertBlankPage(document, 3, like: 0)
        XCTAssertEqual(document.pages.count, 4)
        let before = document.pages
        let pageActions = actions(document, history: History())

        let shown = pageActions.move([0, 2], to: 3)

        XCTAssertEqual(shown, 1)
        XCTAssertTrue(document.pages[0] === before[1])
        XCTAssertTrue(document.pages[1] === before[0])
        XCTAssertTrue(document.pages[2] === before[2])
        XCTAssertTrue(document.pages[3] === before[3])
        XCTAssertEqual(pushes.count, 1)
        XCTAssertEqual(pushes.first?.pages, [])
    }

    func testDeleteSeveralPagesIsOneStep() throws {
        let document = try threePages()
        _ = try insertBlankPage(document, 3, like: 0)
        let pageActions = actions(document, history: History())

        let shown = pageActions.delete([0, 1])

        XCTAssertEqual(shown, 0)
        XCTAssertEqual(document.pages.count, 2)
        XCTAssertEqual(pushes.count, 1)
    }

    func testSetPaperChangesOnceAndPushesThatPage() throws {
        let document = try threePages()
        let pageActions = actions(document, history: History())
        let color = templateColors[0].id

        XCTAssertTrue(try pageActions.setPaper(at: 0, style: "graph", color: color, size: nil))
        XCTAssertEqual(pushes.count, 1)
        XCTAssertEqual(pushes.first?.pages, [0])
        guard case .solid(_, let style, _) = document.pages[0].background else {
            return XCTFail("page 0 is not solid paper")
        }
        XCTAssertEqual(style, "graph")

        XCTAssertFalse(try pageActions.setPaper(at: 0, style: "graph", color: color, size: nil))
        XCTAssertEqual(pushes.count, 1)
    }

    func testDuplicateAndSetPaperRefuseDamagedPages() throws {
        let damaged = Page(
            lazyId: "00000000-0000-4000-8000-000000000099",
            width: 595.275591,
            height: 841.889764,
            background: .solid(color: white, style: "plain", config: ""),
            backgroundNode: XmlElement(name: "background"),
            loader: FailingPageLoader()
        )
        let document = XoppDocument(
            creator: "PageActionsTests",
            fileversion: 4,
            title: "Damaged",
            pages: [damaged],
            xml: XmlDocument(declaration: nil, root: XmlElement(name: "xournal"))
        )
        let pageActions = actions(document, history: History())

        XCTAssertNil(try pageActions.run(.duplicate, at: 0))
        XCTAssertFalse(try pageActions.setPaper(at: 0, style: "graph", color: templateColors[0].id, size: nil))
        XCTAssertEqual(document.pages.count, 1)
        XCTAssertNotNil(document.pages[0].damage)
        XCTAssertTrue(pushes.isEmpty)
    }
}

private final class FailingPageLoader: PageContentLoader {
    func loadLayers(for page: Page) throws -> [Layer] {
        struct CorruptError: Error {}
        throw CorruptError()
    }
}
