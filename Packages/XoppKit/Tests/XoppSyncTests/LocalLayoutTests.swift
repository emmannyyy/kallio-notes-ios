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

    func testOldMetaStillDecodesAndAMissingMetaIsRebuilt() throws {
        let onlyId = #"{"id":"kept"}"#.data(using: .utf8)!
        let decoded = try LocalLayout.decodeMeta(onlyId)
        XCTAssertEqual(decoded.id, "kept")
        XCTAssertEqual(decoded.schemaVersion, 1)
        XCTAssertEqual(decoded.title, "Notebook")
        XCTAssertEqual(decoded.pageCount, 0)
        XCTAssertNil(decoded.owner)
        XCTAssertNil(decoded.unsent)

        let withOwner = LocalNotebookMeta(
            id: "n", title: "T", pageCount: 1,
            createdAt: "2026-11-20T00:00:00Z", updatedAt: "2026-11-20T00:00:00Z",
            hasBackground: false, missingPdf: nil,
            owner: "user-1", unsent: true, byteSize: 12
        )
        let again = try LocalLayout.decodeMeta(try LocalLayout.encodeMeta(withOwner))
        XCTAssertEqual(again.owner, "user-1")
        XCTAssertEqual(again.unsent, true)
        XCTAssertEqual(again.byteSize, 12)

        let fm = FileManager.default
        let root = fm.temporaryDirectory.appendingPathComponent("local-missing-\(UUID().uuidString)", isDirectory: true)
        defer { try? fm.removeItem(at: root) }
        let store = LocalDirectory(root: root)
        let id = "no-meta"
        let folder = try XCTUnwrap(store.fileURL(id: id, name: LocalNotebookName.document)).deletingLastPathComponent()
        try fm.createDirectory(at: folder, withIntermediateDirectories: true)
        let doc = folder.appendingPathComponent(LocalNotebookName.document)
        try Data("xopp".utf8).write(to: doc)
        try Data("%PDF".utf8).write(to: folder.appendingPathComponent(LocalNotebookName.background))
        try Data("nope".utf8).write(to: folder.appendingPathComponent(LocalNotebookName.meta))
        let listed = try store.list()
        XCTAssertEqual(listed.map(\.id), [id])
        XCTAssertEqual(listed[0].title, "Notebook")
        XCTAssertEqual(listed[0].hasBackground, true)
        XCTAssertEqual(try store.readDocument(id: id), Data("xopp".utf8))
        let repaired = try store.readMeta(id: id)
        XCTAssertEqual(repaired.id, id)
    }

    func testLegacyMigrationIsIdempotentWhenMetaWasWrittenFirst() throws {
        let fm = FileManager.default
        let root = fm.temporaryDirectory.appendingPathComponent("local-mig-\(UUID().uuidString)", isDirectory: true)
        let legacy = fm.temporaryDirectory.appendingPathComponent("legacy-partial-\(UUID().uuidString)", isDirectory: true)
        defer {
            try? fm.removeItem(at: root)
            try? fm.removeItem(at: legacy)
        }
        let store = LocalDirectory(root: root)
        let id = LocalLayout.newNotebookId()
        XCTAssertEqual(id, id.lowercased())
        let meta = LocalNotebookMeta(
            id: id, title: "Notebook", pageCount: 0,
            createdAt: "2026-11-20T00:00:00Z", updatedAt: "2026-11-20T00:00:00Z",
            hasBackground: false, missingPdf: nil
        )
        try store.writeMeta(meta)
        try fm.createDirectory(at: legacy, withIntermediateDirectories: true)
        try Data("body".utf8).write(to: legacy.appendingPathComponent(LocalNotebookName.document))
        let moved = try XCTUnwrap(store.migrateLegacy(at: legacy, now: "2026-11-20T04:00:00Z", id: id))
        XCTAssertEqual(moved.id, id)
        XCTAssertEqual(try store.readDocument(id: id), Data("body".utf8))
        XCTAssertNil(try store.migrateLegacy(at: legacy, now: "2026-11-20T04:00:00Z", id: id))
        XCTAssertEqual(try store.list().map(\.id), [id])
    }

    func testAccountsSeeOnlyTheirOwnSubtree() throws {
        let fm = FileManager.default
        let root = fm.temporaryDirectory.appendingPathComponent("local-space-\(UUID().uuidString)", isDirectory: true)
        defer { try? fm.removeItem(at: root) }
        let store = LocalDirectory(root: root)
        let local = LocalNotebookMeta(
            id: "local-note", title: "Mine", pageCount: 1,
            createdAt: "t", updatedAt: "t", hasBackground: false, missingPdf: nil
        )
        try store.makeNotebook(local, xopp: Data("a".utf8))
        store.useSpace("account-1")
        XCTAssertEqual(try store.list().map(\.id), [])
        let theirs = LocalNotebookMeta(
            id: "cloud-note", title: "Theirs", pageCount: 1,
            createdAt: "t", updatedAt: "t", hasBackground: false, missingPdf: nil, owner: "account-1"
        )
        try store.makeNotebook(theirs, xopp: Data("b".utf8))
        XCTAssertEqual(try store.list().map(\.id), ["cloud-note"])
        store.useSpace(nil)
        XCTAssertEqual(try store.list().map(\.id), ["local-note"])
        XCTAssertEqual(try store.readDocument(id: "local-note"), Data("a".utf8))
    }

    func testPinnedDirectoryKeepsWritingAfterTheParentSwitchesSpace() throws {
        let fm = FileManager.default
        let root = fm.temporaryDirectory.appendingPathComponent("local-pin-\(UUID().uuidString)", isDirectory: true)
        defer { try? fm.removeItem(at: root) }
        let store = LocalDirectory(root: root)
        let pinned = store.pinned()
        let id = "same-note"
        let meta = LocalNotebookMeta(
            id: id, title: "Mine", pageCount: 1,
            createdAt: "t", updatedAt: "t", hasBackground: false, missingPdf: nil
        )
        try pinned.makeNotebook(meta, xopp: Data("local".utf8))
        store.useSpace("account-1")
        pinned.useSpace("account-1")
        try pinned.writeDocument(id: id, data: Data("still-local".utf8))
        XCTAssertEqual(pinned.spaceId, LibrarySpace.local)
        XCTAssertEqual(try pinned.readDocument(id: id), Data("still-local".utf8))
        XCTAssertEqual(try store.list().map(\.id), [])
        let account = LocalNotebookMeta(
            id: id, title: "Theirs", pageCount: 1,
            createdAt: "t", updatedAt: "t", hasBackground: false, missingPdf: nil, owner: "account-1"
        )
        try store.makeNotebook(account, xopp: Data("account".utf8))
        XCTAssertEqual(try store.readDocument(id: id), Data("account".utf8))
        XCTAssertEqual(try pinned.readDocument(id: id), Data("still-local".utf8))
        store.useSpace(nil)
        XCTAssertEqual(try store.readDocument(id: id), Data("still-local".utf8))
    }

    func testUppercaseUUIDFolderIsRenamedAndFlatNotebooksMoveIntoLocal() throws {
        let fm = FileManager.default
        let root = fm.temporaryDirectory.appendingPathComponent("local-case-\(UUID().uuidString)", isDirectory: true)
        defer { try? fm.removeItem(at: root) }
        let store = LocalDirectory(root: root)
        let upper = UUID().uuidString
        XCTAssertNotEqual(upper, upper.lowercased())
        let flat = root.appendingPathComponent(upper, isDirectory: true)
        try fm.createDirectory(at: flat, withIntermediateDirectories: true)
        try Data("flat".utf8).write(to: flat.appendingPathComponent(LocalNotebookName.document))
        store.migrateFlatNotebooks()
        XCTAssertFalse(fm.fileExists(atPath: flat.path))
        XCTAssertEqual(try store.readDocument(id: upper), Data("flat".utf8))
        store.migrateIdCase()
        XCTAssertEqual(try store.readDocument(id: upper.lowercased()), Data("flat".utf8))
        XCTAssertEqual(try store.list().map(\.id), [upper.lowercased()])
        let meta = try store.readMeta(id: upper.lowercased())
        XCTAssertEqual(meta.id, upper.lowercased())
    }

    func testResetDoesNotTouchTheRealNotebooksRoot() throws {
        let fm = FileManager.default
        let base = fm.temporaryDirectory.appendingPathComponent("roots-\(UUID().uuidString)", isDirectory: true)
        defer { try? fm.removeItem(at: base) }
        let real = LibraryRoots.notebooksRoot(applicationSupport: base, uiTest: false)
        let test = LibraryRoots.notebooksRoot(applicationSupport: base, uiTest: true)
        try fm.createDirectory(at: real, withIntermediateDirectories: true)
        try fm.createDirectory(at: test, withIntermediateDirectories: true)
        let keep = real.appendingPathComponent("keep.txt")
        try Data("real".utf8).write(to: keep)
        try Data("temp".utf8).write(to: test.appendingPathComponent("temp.txt"))

        XCTAssertFalse(LibraryRoots.resetIfTestRoot(activeRoot: real, realRoot: real))
        XCTAssertEqual(try Data(contentsOf: keep), Data("real".utf8))
        XCTAssertTrue(fm.fileExists(atPath: test.path))

        XCTAssertTrue(LibraryRoots.resetIfTestRoot(activeRoot: test, realRoot: real))
        XCTAssertFalse(fm.fileExists(atPath: test.path))
        XCTAssertEqual(try Data(contentsOf: keep), Data("real".utf8))
        XCTAssertNil(LibraryRoots.resetTarget(activeRoot: real, realRoot: real))
    }

    func testShareNameImportGuardAndTimestamps() {
        XCTAssertEqual(ShareFileName.xopp("Week 3: demand/supply"), "Week 3- demand-supply.xopp")
        XCTAssertEqual(ShareFileName.sanitized("  "), "Notebook")
        XCTAssertEqual(ShareFileName.sanitized(String(repeating: "a", count: 90)).count, 80)
        XCTAssertEqual(ShareFileName.pdf("slides/paper.pdf"), "paper.pdf")
        XCTAssertEqual(ShareFileName.pdf(nil), "background.pdf")
        XCTAssertEqual(
            ImportGuard.message(byteCount: ImportGuard.maxCompressedBytes + 1, availableBytes: nil),
            "That notebook is too large to open on this iPad."
        )
        XCTAssertEqual(
            ImportGuard.message(byteCount: 100, availableBytes: 50, extraBytes: 60),
            "This iPad does not have enough free space to open that file."
        )
        XCTAssertNil(ImportGuard.message(byteCount: 100, availableBytes: 500, extraBytes: 60))
        XCTAssertTrue(ImportCleanup.isDisposable(
            path: "/tmp/Inbox/a.xopp",
            inbox: "/tmp/Inbox",
            temporary: "/var/folders/t"
        ))
        XCTAssertFalse(ImportCleanup.isDisposable(
            path: "/Users/me/Notebooks/a.xopp",
            inbox: "/tmp/Inbox",
            temporary: "/var/folders/t"
        ))
        XCTAssertTrue(LocalLayout.isNewer("2026-11-20T00:00:00.500000+00:00", than: "2026-11-20T00:00:00Z"))
        XCTAssertFalse(LocalLayout.isNewer("2026-11-20T00:00:00Z", than: "2026-11-20T00:00:00.500000+00:00"))
        let ticket = SaveHandoff.filed(SaveTicket(sequence: 1, generation: 4, bytes: Data()), bytes: Data("gz".utf8))
        XCTAssertEqual(ticket.bytes, Data("gz".utf8))
        XCTAssertEqual(ticket.generation, 4)
    }

    func testShareStagingCopiesAwayFromTheStoreFile() throws {
        let fm = FileManager.default
        let root = fm.temporaryDirectory.appendingPathComponent("share-\(UUID().uuidString)", isDirectory: true)
        defer { try? fm.removeItem(at: root) }
        let doc = root.appendingPathComponent("doc.xopp")
        let pdf = root.appendingPathComponent("background.pdf")
        try fm.createDirectory(at: root, withIntermediateDirectories: true)
        try Data("xopp".utf8).write(to: doc)
        try Data("%PDF".utf8).write(to: pdf)
        let folder = try ShareStaging.folder(tmp: root)
        let urls = try ShareStaging.stage(
            title: "Marked: script",
            document: doc,
            pdfSource: pdf,
            pdfFileName: "dir/paper.pdf",
            in: folder
        )
        XCTAssertEqual(urls.map(\.lastPathComponent), ["Marked- script.xopp", "paper.pdf"])
        XCTAssertNotEqual(urls[0].standardizedFileURL, doc.standardizedFileURL)
        XCTAssertEqual(try Data(contentsOf: urls[0]), Data("xopp".utf8))
        XCTAssertEqual(try Data(contentsOf: urls[1]), Data("%PDF".utf8))
        ShareStaging.removeShareTree(tmp: root)
        XCTAssertFalse(fm.fileExists(atPath: root.appendingPathComponent("Share").path))
    }
}
