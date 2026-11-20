import XCTest
@testable import XoppSync

final class LocalLayoutTests: XCTestCase {
    func testIdsStayInsideTheLibraryRoot() {
        let root = URL(fileURLWithPath: "/tmp/Notebooks", isDirectory: true)
        XCTAssertFalse(LocalLayout.isSafeId(""))
        XCTAssertFalse(LocalLayout.isSafeId("."))
        XCTAssertFalse(LocalLayout.isSafeId(".."))
        XCTAssertFalse(LocalLayout.isSafeId("a/b"))
        XCTAssertFalse(LocalLayout.isSafeId("a\\b"))
        XCTAssertFalse(LocalLayout.isSafeId("a\nb"))
        XCTAssertNil(LocalLayout.notebookDirectory(root: root, id: ".."))
        XCTAssertNil(LocalLayout.notebookDirectory(root: root, id: "../escape"))
        XCTAssertNil(LocalLayout.file(LocalNotebookName.document, root: root, id: "a/b"))
        XCTAssertNil(LocalLayout.file("../doc.xopp", root: root, id: "abc"))

        let directory = LocalLayout.notebookDirectory(root: root, id: "abc")
        XCTAssertEqual(directory?.lastPathComponent, "abc")
        XCTAssertEqual(directory?.deletingLastPathComponent().standardizedFileURL, root.standardizedFileURL)
        let document = LocalLayout.file(LocalNotebookName.document, root: root, id: "abc")
        XCTAssertEqual(document?.lastPathComponent, "doc.xopp")
        XCTAssertEqual(document?.deletingLastPathComponent().lastPathComponent, "abc")
    }

    func testMetaRoundTripAndMigrationId() throws {
        let meta = LocalNotebookMeta(
            id: "n1",
            title: "Marked script",
            pageCount: 3,
            createdAt: "2026-11-20T00:00:00Z",
            updatedAt: "2026-11-20T01:00:00Z",
            hasBackground: true,
            missingPdf: "paper.pdf"
        )
        let data = try LocalLayout.encodeMeta(meta)
        XCTAssertEqual(try LocalLayout.decodeMeta(data), meta)
        let without = LocalNotebookMeta(
            id: "n2", title: "Untitled", pageCount: 1,
            createdAt: "t", updatedAt: "t", hasBackground: false, missingPdf: nil
        )
        XCTAssertEqual(try LocalLayout.decodeMeta(try LocalLayout.encodeMeta(without)), without)
        XCTAssertThrowsError(try LocalLayout.decodeMeta(Data("nope".utf8))) { error in
            XCTAssertEqual(error as? LocalLayoutError, .badMeta)
        }
        XCTAssertEqual(LocalLayout.migrationId(taken: []), "migrated-current")
        XCTAssertEqual(LocalLayout.migrationId(taken: ["migrated-current"]), "migrated-current-2")
        XCTAssertEqual(
            LocalLayout.migrationId(taken: ["migrated-current", "migrated-current-2"]),
            "migrated-current-3"
        )
        XCTAssertFalse(LocalLayout.timestamp(Date(timeIntervalSince1970: 0)).isEmpty)
    }

    func testALateOrEmptySaveDoesNotCount() {
        let bytes = Data([0x1f, 0x8b])
        XCTAssertTrue(SaveCommit.mayWrite(sequence: 3, landed: 2, newest: 3, bytes: bytes))
        XCTAssertFalse(SaveCommit.mayWrite(sequence: 2, landed: 2, newest: 2, bytes: bytes))
        XCTAssertFalse(SaveCommit.mayWrite(sequence: 3, landed: 2, newest: 4, bytes: bytes))
        XCTAssertFalse(SaveCommit.mayWrite(sequence: 3, landed: 2, newest: 3, bytes: Data()))
        XCTAssertTrue(SaveCommit.clearsDirty(writtenGeneration: 5, currentGeneration: 5))
        XCTAssertFalse(SaveCommit.clearsDirty(writtenGeneration: 5, currentGeneration: 6))
    }

    func testDirectoryWritesAtomicallyAndMigratesTheLegacyFolder() throws {
        let fm = FileManager.default
        let root = fm.temporaryDirectory.appendingPathComponent("local-layout-\(UUID().uuidString)", isDirectory: true)
        defer { try? fm.removeItem(at: root) }
        let store = LocalDirectory(root: root)
        let meta = LocalNotebookMeta(
            id: "notebook-1",
            title: "Untitled",
            pageCount: 1,
            createdAt: "2026-11-20T00:00:00Z",
            updatedAt: "2026-11-20T00:00:00Z",
            hasBackground: false,
            missingPdf: nil
        )
        try store.makeNotebook(meta, xopp: Data("one".utf8))
        XCTAssertEqual(try store.readDocument(id: meta.id), Data("one".utf8))
        try store.writeDocument(id: meta.id, data: Data("two".utf8))
        XCTAssertEqual(try store.readDocument(id: meta.id), Data("two".utf8))
        let writing = try XCTUnwrap(store.fileURL(id: meta.id, name: LocalNotebookName.writing))
        XCTAssertFalse(fm.fileExists(atPath: writing.path))
        XCTAssertThrowsError(try store.writeDocument(id: meta.id, data: Data())) { error in
            XCTAssertEqual(error as? LocalLayoutError, .empty)
        }
        XCTAssertEqual(try store.readDocument(id: meta.id), Data("two".utf8))
        XCTAssertThrowsError(try store.writeDocument(id: "../nope", data: Data("x".utf8)))

        try store.updateListing(
            id: meta.id,
            title: "Renamed",
            pageCount: 4,
            updatedAt: "2026-11-20T02:00:00Z",
            hasBackground: false,
            missingPdf: "slides.pdf"
        )
        let listed = try store.list()
        XCTAssertEqual(listed.map(\.id), [meta.id])
        XCTAssertEqual(listed[0].title, "Renamed")
        XCTAssertEqual(listed[0].pageCount, 4)
        XCTAssertEqual(listed[0].missingPdf, "slides.pdf")
        XCTAssertEqual(listed[0].createdAt, meta.createdAt)

        let junk = root.appendingPathComponent("not-a-notebook", isDirectory: true)
        try fm.createDirectory(at: junk, withIntermediateDirectories: true)
        XCTAssertEqual(try store.list().map(\.id), [meta.id])

        let legacy = fm.temporaryDirectory.appendingPathComponent("legacy-\(UUID().uuidString)", isDirectory: true)
        try fm.createDirectory(at: legacy, withIntermediateDirectories: true)
        try Data("xopp".utf8).write(to: legacy.appendingPathComponent(LocalNotebookName.document))
        try Data("%PDF".utf8).write(to: legacy.appendingPathComponent(LocalNotebookName.background))
        let moved = try XCTUnwrap(store.migrateLegacy(at: legacy, now: "2026-11-20T03:00:00Z", id: "migrated-current"))
        XCTAssertEqual(moved.hasBackground, true)
        XCTAssertEqual(try store.readDocument(id: "migrated-current"), Data("xopp".utf8))
        XCTAssertTrue(store.hasBackground(id: "migrated-current"))
        XCTAssertFalse(fm.fileExists(atPath: legacy.path))
        let ids = Set(try store.list().map(\.id))
        XCTAssertTrue(ids.contains("migrated-current"))
        XCTAssertTrue(ids.contains(meta.id))
    }
}
