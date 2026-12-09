import XCTest
import XoppCore
import XoppKallio
@testable import KallioMac

final class NotesLibraryTests: XCTestCase {
    private var root: URL!
    private var defaults: UserDefaults!
    private var library: NotesLibrary!

    override func setUpWithError() throws {
        try super.setUpWithError()
        let folder = FileManager.default.temporaryDirectory
            .appendingPathComponent("NotesLibraryTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)

        let suite = "NotesLibraryTests-\(UUID().uuidString)"
        let userDefaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        userDefaults.removePersistentDomain(forName: suite)

        root = folder
        defaults = userDefaults
        library = NotesLibrary(defaults: userDefaults)

        addTeardownBlock {
            try? FileManager.default.removeItem(at: folder)
            userDefaults.removePersistentDomain(forName: suite)
        }
    }

    // MARK: - Helpers

    @discardableResult
    private func makeFile(_ name: String) throws -> URL {
        let url = root.appendingPathComponent(name)
        try Data("notebook".utf8).write(to: url)
        return url
    }

    @discardableResult
    private func makeFolder(_ name: String) throws -> URL {
        let url = root.appendingPathComponent(name, isDirectory: true)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: false)
        return url
    }

    private func items(in folder: URL? = nil) throws -> [NotesItem] {
        try library.children(of: folder ?? root)
    }

    private func notebookItem(named name: String, in folder: URL? = nil) throws -> NotesItem {
        let found = try items(in: folder).first { $0.kind == .notebook && $0.name == name }
        return try XCTUnwrap(found, "no notebook named \(name)")
    }

    private func folderItem(named name: String, in folder: URL? = nil) throws -> NotesItem {
        let found = try items(in: folder).first { $0.kind == .folder && $0.name == name }
        return try XCTUnwrap(found, "no folder named \(name)")
    }

    private func canonical(_ url: URL?) -> String? {
        url?.resolvingSymlinksInPath().standardizedFileURL.path
    }

    // MARK: - Listing

    func testListingShowsFoldersThenNotebooks() throws {
        try library.setRoot(root, create: true)
        try makeFile("b.xopp")
        try makeFile("a.XOPP")
        try makeFile("Week 10.kallio")
        try makeFile("Week 2.xopp")
        try makeFile("notes.txt")
        try makeFile(".hidden.xopp")
        try makeFolder("Zeta")
        try makeFolder("alpha")

        let listed = try items()

        XCTAssertEqual(listed.map(\.name), ["alpha", "Zeta", "a", "b", "Week 2", "Week 10"])
        XCTAssertEqual(listed.map(\.kind), [.folder, .folder, .notebook, .notebook, .notebook, .notebook])
    }

    // MARK: - Unique names

    func testUniqueURLNumbering() throws {
        try library.setRoot(root, create: true)

        XCTAssertEqual(
            library.uniqueURL(in: root, base: "Untitled", ext: "xopp").lastPathComponent,
            "Untitled.xopp"
        )

        try makeFile("Untitled.xopp")
        XCTAssertEqual(
            library.uniqueURL(in: root, base: "Untitled", ext: "xopp").lastPathComponent,
            "Untitled 2.xopp"
        )

        // An existing name counts whichever way its letters go.
        try FileManager.default.removeItem(at: root.appendingPathComponent("Untitled.xopp"))
        try makeFile("untitled.xopp")
        XCTAssertEqual(
            library.uniqueURL(in: root, base: "Untitled", ext: "xopp").lastPathComponent,
            "Untitled 2.xopp"
        )

        XCTAssertEqual(
            library.uniqueURL(in: root, base: "New Folder", ext: nil).lastPathComponent,
            "New Folder"
        )
        try makeFolder("New Folder")
        XCTAssertEqual(
            library.uniqueURL(in: root, base: "New Folder", ext: nil).lastPathComponent,
            "New Folder 2"
        )
    }

    // MARK: - Creating

    func testCreateNotebookWritesAOnePageNotebook() throws {
        try library.setRoot(root, create: true)

        let first = try library.createNotebook(in: root, whiteboard: false)
        XCTAssertEqual(first.lastPathComponent, "Untitled.kallio")
        XCTAssertTrue(FileManager.default.fileExists(atPath: first.path))
        XCTAssertEqual(try KallioNotebook.open(first).document.pages.count, 1)

        let second = try library.createNotebook(in: root, whiteboard: false)
        XCTAssertEqual(second.lastPathComponent, "Untitled 2.kallio")

        let board = try library.createNotebook(in: root, whiteboard: true)
        XCTAssertEqual(board.lastPathComponent, "Whiteboard.kallio")
        let opened = try KallioNotebook.open(board).document
        XCTAssertEqual(opened.pages.count, 1)
        XCTAssertTrue(opened.isWhiteboard)
    }

    // MARK: - Renaming

    func testRename() throws {
        try library.setRoot(root, create: true)
        try makeFile("Untitled.xopp")

        let untitled = try notebookItem(named: "Untitled")
        let renamed = try library.rename(untitled, to: "  Lecture 3 ")
        XCTAssertEqual(renamed.lastPathComponent, "Lecture 3.xopp")
        XCTAssertTrue(FileManager.default.fileExists(atPath: root.appendingPathComponent("Lecture 3.xopp").path))

        let lecture = try notebookItem(named: "Lecture 3")
        XCTAssertThrowsError(try library.rename(lecture, to: "")) { error in
            XCTAssertEqual(error as? NotesError, .emptyName)
        }
        XCTAssertThrowsError(try library.rename(lecture, to: "a/b")) { error in
            XCTAssertEqual(error as? NotesError, .invalidName)
        }

        try makeFile("Other.xopp")
        XCTAssertThrowsError(try library.rename(lecture, to: "Other")) { error in
            XCTAssertEqual(error as? NotesError, .nameTaken)
        }

        let lowercased = try library.rename(lecture, to: "lecture 3")
        XCTAssertEqual(lowercased.lastPathComponent, "lecture 3.xopp")
        let names = try FileManager.default.contentsOfDirectory(atPath: root.path)
        XCTAssertTrue(names.contains("lecture 3.xopp"))
        XCTAssertFalse(names.contains("Lecture 3.xopp"))
    }

    // MARK: - Moving

    func testMove() throws {
        try library.setRoot(root, create: true)
        let folder = try makeFolder("F")
        try makeFolder("F/G")
        try makeFile("Lecture 3.xopp")

        let lecture = try notebookItem(named: "Lecture 3")
        let outside = URL(fileURLWithPath: "/tmp", isDirectory: true)
        XCTAssertThrowsError(try library.move(lecture, into: outside)) { error in
            XCTAssertEqual(error as? NotesError, .notInsideRoot)
        }

        let moved = try library.move(lecture, into: folder)
        XCTAssertEqual(moved.lastPathComponent, "Lecture 3.xopp")
        XCTAssertEqual(canonical(moved.deletingLastPathComponent()), canonical(folder))
        XCTAssertTrue(FileManager.default.fileExists(atPath: moved.path))
        XCTAssertFalse(FileManager.default.fileExists(atPath: root.appendingPathComponent("Lecture 3.xopp").path))

        // A name clash in the target gets a number.
        try makeFile("Lecture 3.xopp")
        let again = try notebookItem(named: "Lecture 3")
        let movedAgain = try library.move(again, into: folder)
        XCTAssertEqual(movedAgain.lastPathComponent, "Lecture 3 2.xopp")

        // A folder cannot go inside itself or a descendant.
        let container = try folderItem(named: "F")
        let descendant = folder.appendingPathComponent("G", isDirectory: true)
        XCTAssertThrowsError(try library.move(container, into: descendant)) { error in
            XCTAssertEqual(error as? NotesError, .moveIntoSelf)
        }
    }

    // MARK: - Trashing

    func testTrashRemovesTheItemAndReportsWhereItWent() throws {
        try library.setRoot(root, create: true)
        let url = try makeFile("Lecture 3.xopp")
        let lecture = try notebookItem(named: "Lecture 3")

        var trashed: URL?
        addTeardownBlock {
            if let trashed { try? FileManager.default.removeItem(at: trashed) }
        }

        trashed = try library.trash(lecture)
        XCTAssertNotNil(trashed)
        XCTAssertFalse(FileManager.default.fileExists(atPath: url.path))
    }

    func testCloseForTrashSkipsCompactionAndCoordinatedTrashCleansUp() throws {
        try library.setRoot(root, create: true)
        let savedCache = NotebookDocument.pdfCacheRoot
        let cache = root.appendingPathComponent("pdf-cache", isDirectory: true)
        NotebookDocument.pdfCacheRoot = cache
        addTeardownBlock { NotebookDocument.pdfCacheRoot = savedCache }

        let url = try library.createNotebook(in: root, whiteboard: false)
        let document = try NotebookDocument(contentsOf: url, ofType: NotebookDocument.kallioType)
        document.closeForTrash()

        var trashed: URL?
        addTeardownBlock {
            if let trashed { try? FileManager.default.removeItem(at: trashed) }
        }
        let item = try notebookItem(named: "Untitled")
        trashed = try library.trash(item)
        XCTAssertNotNil(trashed)
        XCTAssertFalse(FileManager.default.fileExists(atPath: url.path))
        let remaining = try FileManager.default.contentsOfDirectory(atPath: root.path)
            .filter { $0 != "pdf-cache" }
        XCTAssertTrue(remaining.isEmpty)
    }

    // MARK: - Root

    func testSetRootCreatesAndPersistsTheFolder() throws {
        let target = root.appendingPathComponent("Kallio Notes", isDirectory: true)
        XCTAssertFalse(FileManager.default.fileExists(atPath: target.path))

        try library.setRoot(target, create: true)
        var isDirectory: ObjCBool = false
        XCTAssertTrue(FileManager.default.fileExists(atPath: target.path, isDirectory: &isDirectory))
        XCTAssertTrue(isDirectory.boolValue)
        XCTAssertEqual(canonical(library.root), canonical(target))

        let readBack = NotesLibrary(defaults: defaults)
        XCTAssertEqual(canonical(readBack.root), canonical(target))

        // A stored folder that no longer exists is not a root any more.
        try FileManager.default.removeItem(at: target)
        XCTAssertNil(NotesLibrary(defaults: defaults).root)
    }
}
