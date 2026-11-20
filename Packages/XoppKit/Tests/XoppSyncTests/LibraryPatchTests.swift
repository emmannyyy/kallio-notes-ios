import XCTest
@testable import XoppSync

final class LibraryPatchTests: XCTestCase {
    func testWritesLibraryColumnsAndNeverTheVersion() {
        let row = notebookMetaUpdate(NotebookLibraryPatch(
            title: .set("Quiz"),
            folderId: .set(nil),
            starred: .set(true),
            thumbPath: .set("uid/id/thumb.webp"),
            openedAt: .set("2026-11-19T01:00:00.000Z"),
            trashedAt: .set(nil),
            updatedAt: .set("2026-11-19T02:00:00.000Z")
        ))
        XCTAssertEqual(row, [
            "title": .string("Quiz"),
            "folder_id": .null,
            "starred": .bool(true),
            "thumb_path": .string("uid/id/thumb.webp"),
            "opened_at": .string("2026-11-19T01:00:00.000Z"),
            "trashed_at": .null,
            "updated_at": .string("2026-11-19T02:00:00.000Z"),
        ])
        XCTAssertNil(row["version"])
    }

    func testOmitsColumnsTheCallerDidNotSet() {
        XCTAssertEqual(notebookMetaUpdate(NotebookLibraryPatch(starred: .set(false))), ["starred": .bool(false)])
        XCTAssertEqual(
            folderMetaUpdate(FolderPatch(parentId: .set(nil), color: .set("#4c8dff"))),
            ["parent_id": .null, "color": .string("#4c8dff")]
        )
    }

    func testPatchMetaLeavesTheVersionAlone() throws {
        let store = InMemoryStore(notebooks: [
            NotebookMeta(
                id: "n", ownerId: "owner", title: "Old", xoppPath: "p", pdfPath: nil,
                pageCount: 1, updatedAt: "t", createdAt: "t", version: 4
            ),
        ])
        let updated = try store.patchMeta(id: "n", patch: NotebookLibraryPatch(title: .set("New"), starred: .set(true)))
        XCTAssertEqual(updated?.version, 4)
        XCTAssertEqual(updated?.title, "New")
        XCTAssertEqual(updated?.starred, true)
    }
}
