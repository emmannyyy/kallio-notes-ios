import Foundation
import XCTest
import XoppCore
import XoppKallio
@testable import XoppSync

/// Card 105: a notebook folder with `doc.kallio`.
final class LocalLayoutKallioTests: XCTestCase {
    private var root: URL!
    private var directory: LocalDirectory!
    private let id = "0b8f6c3e-6a1c-4c55-9d1a-0d5a3f6b2c11"

    override func setUpWithError() throws {
        root = FileManager.default.temporaryDirectory.appendingPathComponent("local-kallio-" + UUID().uuidString)
        directory = LocalDirectory(root: root)
        try FileManager.default.createDirectory(at: file("x").deletingLastPathComponent(), withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: root)
    }

    private func file(_ name: String) -> URL {
        directory.fileURL(id: id, name: name)!
    }

    private func exists(_ name: String) -> Bool {
        FileManager.default.fileExists(atPath: file(name).path)
    }

    private func makeKallio(title: String, pages: Int = 1, bookmarkLast: String? = nil) throws {
        let sizes = (0..<pages).map { _ in (width: 200.0, height: 300.0) }
        let document = documentFromPdf(filename: "paper.pdf", pages: sizes)
        let bookmarks = bookmarkLast.map { [document.pages[pages - 1].id: $0] } ?? [:]
        _ = try KallioNotebook.create(
            at: file(LocalNotebookName.kallio),
            from: document,
            notebookId: id,
            input: KallioSaveInput(title: title, bookmarks: bookmarks, generator: "tests")
        )
    }

    private func xopp() throws -> Data {
        try write(blankLinedDocument())
    }

    func testListAcceptsKallioOnly() throws {
        try makeKallio(title: "Biology", pages: 3)
        XCTAssertFalse(exists(LocalNotebookName.meta))
        let metas = try directory.list()
        XCTAssertEqual(metas.map(\.id), [id])
        XCTAssertEqual(metas.first?.title, "Biology")
        XCTAssertEqual(metas.first?.pageCount, 3)
        XCTAssertEqual(metas.first?.hasBackground, false)
        XCTAssertTrue(exists(LocalNotebookName.meta))
    }

    func testListKeepsADamagedKallioVisible() throws {
        try Data("not a zip".utf8).write(to: file(LocalNotebookName.kallio))
        XCTAssertEqual(try directory.list().map(\.title), ["Notebook"])
    }

    func testListIgnoresAHalfWrittenMigration() throws {
        try Data("half".utf8).write(to: file(LocalNotebookName.kallioWriting))
        XCTAssertEqual(try directory.list(), [])
    }

    func testKallioWinsOverXopp() throws {
        try directory.writeDocument(id: id, data: try xopp())
        XCTAssertEqual(directory.documentKind(id: id), .xopp)
        try makeKallio(title: "Wins", pages: 2)
        XCTAssertEqual(directory.documentKind(id: id), .kallio)
        XCTAssertEqual(directory.documentFile(id: id)?.lastPathComponent, "doc.kallio")
        XCTAssertEqual(try directory.list().first?.pageCount, 2)
    }

    func testStaleAfterCloudWrite() throws {
        try makeKallio(title: "Old", bookmarkLast: "Intro")
        let old = try Data(contentsOf: file(LocalNotebookName.kallio))
        XCTAssertEqual(directory.kallioBookmarks(id: id)?.map(\.label), ["Intro"])

        let cloud = try xopp()
        try directory.writeSupersedingDocument(id: id, data: cloud)
        XCTAssertEqual(directory.documentKind(id: id), .xopp)
        XCTAssertEqual(try directory.readDocument(id: id), cloud)
        XCTAssertEqual(try Data(contentsOf: file(LocalNotebookName.kallioStale)), old)
        XCTAssertFalse(exists(LocalNotebookName.kallio))

        XCTAssertTrue(directory.restoreSetAsideKallio(id: id))
        XCTAssertEqual(directory.documentKind(id: id), .kallio)
        XCTAssertEqual(try Data(contentsOf: file(LocalNotebookName.kallio)), old)
        XCTAssertFalse(exists(LocalNotebookName.document))
        XCTAssertFalse(exists(LocalNotebookName.kallioStale))
    }

    /// An old `.stale` must never replace a newer notebook.
    func testRestoreLeavesALiveKallioAlone() throws {
        try Data("older".utf8).write(to: file(LocalNotebookName.kallioStale))
        try makeKallio(title: "Current")
        let current = try Data(contentsOf: file(LocalNotebookName.kallio))
        try directory.writeDocument(id: id, data: try xopp())
        XCTAssertFalse(directory.restoreSetAsideKallio(id: id))
        XCTAssertEqual(try Data(contentsOf: file(LocalNotebookName.kallio)), current)
        XCTAssertTrue(exists(LocalNotebookName.document))
    }

    func testASecondCloudWriteReplacesTheOlderStale() throws {
        try Data("older".utf8).write(to: file(LocalNotebookName.kallioStale))
        try makeKallio(title: "Newer")
        let newer = try Data(contentsOf: file(LocalNotebookName.kallio))
        try directory.writeSupersedingDocument(id: id, data: try xopp())
        XCTAssertEqual(try Data(contentsOf: file(LocalNotebookName.kallioStale)), newer)
    }

    func testFlatKallioNotebookMovesIntoTheLocalSpace() throws {
        let flat = root.appendingPathComponent("flat-one", isDirectory: true)
        try FileManager.default.createDirectory(at: flat, withIntermediateDirectories: true)
        try Data("k".utf8).write(to: flat.appendingPathComponent(LocalNotebookName.kallio))
        directory.migrateFlatNotebooks()
        XCTAssertEqual(directory.documentKind(id: "flat-one"), .kallio)
    }

    /// A writer with an older view of the file must not append to it or compact from it.
    func testHasMovedOn() throws {
        try makeKallio(title: "Old")
        let url = file(LocalNotebookName.kallio)
        let first = try KallioNotebook.open(url)
        XCTAssertFalse(KallioManifestReader.hasMovedOn(url, from: first.archive))
        // Bytes left by an interrupted save are not another save.
        let handle = try FileHandle(forWritingTo: url)
        try handle.seekToEnd()
        try handle.write(contentsOf: Data(repeating: 0, count: 64))
        try handle.close()
        XCTAssertFalse(KallioManifestReader.hasMovedOn(url, from: first.archive))

        let second = try KallioNotebook.open(url)
        _ = try second.planSave(KallioSaveInput(title: "Newer", generator: "tests"))?.write()
        XCTAssertTrue(KallioManifestReader.hasMovedOn(url, from: first.archive))
    }

    func testRoomToMigrate() {
        let floor: Int64 = 50 * 1024 * 1024
        XCTAssertTrue(LocalDirectory.hasRoomToMigrate(available: nil, xoppBytes: 10, pdfBytes: 10))
        XCTAssertTrue(LocalDirectory.hasRoomToMigrate(available: floor + 40, xoppBytes: 10, pdfBytes: 10))
        XCTAssertFalse(LocalDirectory.hasRoomToMigrate(available: floor + 39, xoppBytes: 10, pdfBytes: 10))
    }
}
