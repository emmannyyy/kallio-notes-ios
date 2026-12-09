import Foundation
import KallioKit
import XCTest
import XoppCore
import XoppKallio
import XoppSync

private struct Mismatch: Error {
    var detail: String
}

/// Card 105: `doc.xopp` → `doc.kallio` in a notebook folder, the way the app does it.
final class KallioMigrationTests: KallioBridgeTestCase {
    private let fixtures = [
        "images-v4", "images-v5", "latex-multiline", "latex-v4", "latex-v5", "layers", "links", "pages",
        "relative-paths", "strokes", "text-v4", "text-v5", "web-board",
    ]
    private let id = "7e1a0f7c-0d21-4a57-8a6e-3f0a7b1f9d02"

    private func fixtureData(_ name: String) throws -> Data {
        let url = try XCTUnwrap(
            Bundle.module.url(forResource: name, withExtension: "xopp", subdirectory: "Fixtures"),
            name
        )
        return try Data(contentsOf: url)
    }

    private func library(_ name: String, xopp: Data) throws -> LocalDirectory {
        let directory = LocalDirectory(root: folder.appendingPathComponent(name))
        try directory.writeDocument(id: id, data: xopp)
        return directory
    }

    private func exists(_ directory: LocalDirectory, _ name: String) -> Bool {
        FileManager.default.fileExists(atPath: directory.fileURL(id: id, name: name)!.path)
    }

    private func migrate(
        _ directory: LocalDirectory,
        availableBytes: Int64? = nil,
        now: Date = Date()
    ) -> KallioMigrationResult {
        directory.migrateToKallio(
            id: id,
            availableBytes: availableBytes,
            now: now,
            create: { xopp, writing in
                _ = try KallioNotebook.create(at: writing, from: try read(data: xopp), notebookId: id, input: input())
            },
            verify: { xopp, written in
                let reopened = try KallioNotebook.open(written)
                if let detail = KallioVerify.mismatch(original: try read(data: xopp), reopened: reopened.document) {
                    throw Mismatch(detail: detail)
                }
            }
        )
    }

    func testEveryFixtureMigrates() throws {
        for name in fixtures {
            let data = try fixtureData(name)
            let directory = try library(name, xopp: data)
            XCTAssertEqual(migrate(directory), .migrated, name)
            XCTAssertTrue(exists(directory, LocalNotebookName.kallio), name)
            XCTAssertTrue(exists(directory, LocalNotebookName.legacyBackup), name)
            XCTAssertFalse(exists(directory, LocalNotebookName.document), name)
            XCTAssertFalse(exists(directory, LocalNotebookName.kallioWriting), name)
            let kallio = directory.fileURL(id: id, name: LocalNotebookName.kallio)!
            let backup = directory.fileURL(id: id, name: LocalNotebookName.legacyBackup)!
            XCTAssertEqual(try Data(contentsOf: backup), data, "\(name): the original bytes are kept")
            let reopened = try KallioNotebook.open(kallio)
            XCTAssertTrue(KallioVerify.matches(original: try read(data: data), reopened: reopened.document), name)
            XCTAssertEqual(reopened.notebookId, id, name)
            XCTAssertEqual(migrate(directory), .notNeeded, name)
        }
    }

    func testAFailedCreateLeavesTheXopp() throws {
        let data = try fixtureData("strokes")
        let directory = try library("read-only", xopp: data)
        let notebook = directory.fileURL(id: id, name: LocalNotebookName.document)!.deletingLastPathComponent()
        try FileManager.default.setAttributes([.posixPermissions: 0o500], ofItemAtPath: notebook.path)
        defer { try? FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: notebook.path) }
        guard case .failed = migrate(directory) else { return XCTFail("the migration should fail") }
        XCTAssertEqual(try directory.readDocument(id: id), data)
        XCTAssertFalse(exists(directory, LocalNotebookName.kallio))
        XCTAssertFalse(exists(directory, LocalNotebookName.kallioWriting))
        XCTAssertFalse(exists(directory, LocalNotebookName.legacyBackup))
    }

    func testAFailedCheckLeavesTheXopp() throws {
        let data = try fixtureData("strokes")
        let directory = try library("mismatch", xopp: data)
        let result = directory.migrateToKallio(
            id: id,
            availableBytes: nil,
            create: { xopp, writing in
                _ = try KallioNotebook.create(at: writing, from: try read(data: xopp), notebookId: id, input: input())
            },
            verify: { _, _ in throw Mismatch(detail: "forced") }
        )
        guard case .failed(let reason) = result else { return XCTFail("the migration should fail") }
        XCTAssertTrue(reason.contains("forced"), reason)
        XCTAssertEqual(try directory.readDocument(id: id), data)
        XCTAssertFalse(exists(directory, LocalNotebookName.kallio))
        XCTAssertFalse(exists(directory, LocalNotebookName.kallioWriting))
    }

    func testAXoppWrittenDuringTheMigrationWins() throws {
        let directory = try library("changed", xopp: try fixtureData("strokes"))
        let newer = try fixtureData("layers")
        let result = directory.migrateToKallio(
            id: id,
            availableBytes: nil,
            create: { xopp, writing in
                _ = try KallioNotebook.create(at: writing, from: try read(data: xopp), notebookId: id, input: input())
            },
            verify: { _, _ in try directory.writeDocument(id: id, data: newer) }
        )
        guard case .failed = result else { return XCTFail("the migration should fail") }
        XCTAssertEqual(try directory.readDocument(id: id), newer)
        XCTAssertFalse(exists(directory, LocalNotebookName.kallio))
    }

    func testLowSpaceSkips() throws {
        let directory = try library("full", xopp: try fixtureData("strokes"))
        XCTAssertEqual(migrate(directory, availableBytes: 1024), .failed("low-space"))
        XCTAssertTrue(exists(directory, LocalNotebookName.document))
        XCTAssertFalse(exists(directory, LocalNotebookName.kallio))
    }

    func testAHalfWrittenFileFromACrashIsReplaced() throws {
        let directory = try library("crashed", xopp: try fixtureData("strokes"))
        try Data("half".utf8).write(to: directory.fileURL(id: id, name: LocalNotebookName.kallioWriting)!)
        XCTAssertEqual(migrate(directory), .migrated)
    }

    func testVerifyNoticesAMissingStroke() throws {
        let original = try xoppDocument(layers: [strokesXml(3)])
        let url = file()
        _ = try KallioNotebook.create(at: url, from: try xoppDocument(layers: [strokesXml(2)]), notebookId: nil, input: input())
        XCTAssertNotNil(KallioVerify.mismatch(original: original, reopened: try KallioNotebook.open(url).document))
        let moved = file("moved.kallio")
        _ = try KallioNotebook.create(at: moved, from: try xoppDocument(layers: [strokesXml(3, seed: 1)]), notebookId: nil, input: input())
        XCTAssertNotNil(KallioVerify.mismatch(original: original, reopened: try KallioNotebook.open(moved).document))
    }

    func testXoppBytesFromKallio() throws {
        let original = try read(data: try fixtureData("layers"))
        let url = file()
        _ = try KallioNotebook.create(at: url, from: try read(data: try fixtureData("layers")), notebookId: nil, input: input())
        let bytes = try KallioXopp.bytes(fromKallioAt: url)
        assertClose(original, try read(data: bytes))
    }

    /// A page that cannot be read must not become an empty page in a `.xopp`.
    func testXoppBytesRefuseADamagedPage() throws {
        let url = file()
        _ = try KallioNotebook.create(at: url, from: try xoppDocument(layers: [strokesXml(4), strokesXml(4)]), notebookId: nil, input: input())
        let name = "pages/\(try KallioNotebook.open(url).document.pages[1].id).kpage"
        let entry = try XCTUnwrap(try KallioArchive.open(url).entry(name))
        var data = try Data(contentsOf: url)
        data[Int(entry.localHeaderOffset) + 30 + name.utf8.count + Int(entry.compressedSize) / 2] ^= 0xFF
        try data.write(to: url)
        XCTAssertThrowsError(try KallioXopp.bytes(fromKallioAt: url))
    }

    func testOnlyOldBackupsOfReadableNotebooksAreRemoved() throws {
        let data = try fixtureData("strokes")
        let directory = try library("cleanup", xopp: data)
        let day: TimeInterval = 24 * 60 * 60
        XCTAssertEqual(migrate(directory, now: Date()), .migrated)
        let opens: (URL) -> Bool = { (try? KallioNotebook.open($0)) != nil }

        directory.removeExpiredLegacyBackups(now: Date().addingTimeInterval(13 * day), opens: opens)
        XCTAssertTrue(exists(directory, LocalNotebookName.legacyBackup))
        directory.removeExpiredLegacyBackups(now: Date().addingTimeInterval(15 * day), opens: { _ in false })
        XCTAssertTrue(exists(directory, LocalNotebookName.legacyBackup))
        directory.removeExpiredLegacyBackups(now: Date().addingTimeInterval(15 * day), opens: opens)
        XCTAssertFalse(exists(directory, LocalNotebookName.legacyBackup))
        XCTAssertTrue(exists(directory, LocalNotebookName.kallio))
    }
}
