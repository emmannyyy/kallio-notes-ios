import XCTest
@testable import XoppSync

final class LibraryLogicTests: XCTestCase {
    private let physics = folder(id: "physics", name: "Physics", color: "#4c8dff")
    private lazy var year = folder(id: "y2025", name: "2025", parentId: "physics")
    private let chem = folder(id: "chem", name: "Chemistry")

    private var folders: [FolderMeta] {
        [year, chem, physics]
    }

    func testSortsByModifiedNameAndCreated() {
        let docs = [
            note(id: "b", title: "beta", updatedAt: "2026-11-02T00:00:00.000Z", createdAt: "2026-11-03T00:00:00.000Z", folderId: "physics"),
            note(id: "a", title: "Alpha", updatedAt: "2026-11-05T00:00:00.000Z", createdAt: "2026-11-01T00:00:00.000Z"),
            note(id: "c", title: "alpha two", updatedAt: "2026-11-04T00:00:00.000Z", createdAt: "2026-11-04T00:00:00.000Z", folderId: "chem"),
        ]
        let browse = LibraryViewQuery(section: .browse, folderId: nil, query: "", sort: .modified)
        XCTAssertEqual(notebooksForView(docs, browse).map(\.id), ["a"])
        XCTAssertEqual(notebooksForView(docs, LibraryViewQuery(section: .browse, folderId: nil, query: "alpha", sort: .name)).map(\.id), ["a", "c"])
        XCTAssertEqual(notebooksForView(docs, LibraryViewQuery(section: .browse, folderId: nil, query: "alpha", sort: .created)).map(\.id), ["c", "a"])
    }

    func testSearchSkipsTrash() {
        let docs = [
            note(id: "b", title: "beta", updatedAt: "2026-11-02T00:00:00.000Z", createdAt: "2026-11-03T00:00:00.000Z", folderId: "physics"),
            note(id: "a", title: "Alpha", updatedAt: "2026-11-05T00:00:00.000Z", createdAt: "2026-11-01T00:00:00.000Z"),
            note(id: "c", title: "alpha two", updatedAt: "2026-11-04T00:00:00.000Z", createdAt: "2026-11-04T00:00:00.000Z", folderId: "chem"),
            note(id: "t", title: "Alpha old", folderId: "physics", trashedAt: "2026-11-10T00:00:00.000Z"),
        ]
        let found = notebooksForView(docs, LibraryViewQuery(section: .browse, folderId: "physics", query: "alpha", sort: .name))
        XCTAssertEqual(found.map(\.id), ["a", "c"])
    }

    func testListsRecentsFavouritesAndOneFolder() {
        let rows = [
            note(id: "recent", title: "Recent", updatedAt: "2026-11-01T00:00:00.000Z", openedAt: "2026-11-19T01:00:00.000Z"),
            note(id: "older", title: "Older", updatedAt: "2026-11-19T00:00:00.000Z", openedAt: "2026-11-18T01:00:00.000Z"),
            note(id: "star", title: "Star", folderId: "chem", starred: true),
            note(id: "inside", title: "Inside", folderId: "physics"),
        ]
        XCTAssertEqual(notebooksForView(rows, LibraryViewQuery(section: .recents, folderId: nil, query: "", sort: .modified)).map(\.id), ["recent", "older"])
        XCTAssertEqual(notebooksForView(rows, LibraryViewQuery(section: .favourites, folderId: nil, query: "", sort: .name)).map(\.id), ["star"])
        XCTAssertEqual(notebooksForView(rows, LibraryViewQuery(section: .browse, folderId: "physics", query: "", sort: .name)).map(\.id), ["inside"])
        XCTAssertEqual(foldersForView(folders, LibraryViewQuery(section: .browse, folderId: nil, query: "", sort: .name)).map(\.id), ["chem", "physics"])
    }

    func testFolderTreeIgnoresACycle() {
        let loop = folder(id: "loop", name: "Loop", parentId: "child")
        let child = folder(id: "child", name: "Child", parentId: "loop")
        let tree = folderTree(folders + [loop, child])
        XCTAssertEqual(tree.map(\.folder.id), ["chem", "physics"])
        XCTAssertEqual(tree[1].children.map(\.folder.id), ["y2025"])
        XCTAssertFalse(tree.contains { $0.folder.id == "loop" })
    }

    func testBreadcrumbAndMoveRules() {
        XCTAssertEqual(breadcrumb(folders, folderId: "y2025").map(\.name), ["Documents", "Physics", "2025"])
        XCTAssertEqual(breadcrumb(folders, folderId: nil).map(\.name), ["Documents"])
        XCTAssertEqual(breadcrumb(folders, folderId: "missing").map(\.name), ["Documents"])
        XCTAssertFalse(canMoveFolder(folders, folderId: "physics", parentId: "y2025"))
        XCTAssertTrue(canMoveFolder(folders, folderId: "physics", parentId: nil))
        XCTAssertTrue(canMoveFolder(folders, folderId: "y2025", parentId: "chem"))
        XCTAssertFalse(canMoveFolder(folders, folderId: "physics", parentId: "physics"))
    }

    func testDeletingAFolderMovesItsContentsUp() {
        let docs = [
            note(id: "in", title: "In", folderId: "physics"),
            note(id: "nested", title: "Nested", folderId: "y2025"),
            note(id: "out", title: "Out", folderId: "chem"),
        ]
        XCTAssertEqual(planFolderDelete(folders, docs, folderId: "physics"), FolderDeletePlan(
            parentId: nil, notebookIds: ["in"], folderIds: ["y2025"]
        ))
        XCTAssertEqual(folderItemCount(folderId: "physics", folders: folders, notebooks: docs), 2)
    }

    func testTrashOlderThanThirtyDaysIsPurged() throws {
        let now = try XCTUnwrap(parseUTC("2026-11-19T00:00:00.000Z"))
        let nowMs = now.timeIntervalSince1970 * 1000
        let exact = iso(Date(timeIntervalSince1970: (nowMs - trashRetentionMs) / 1000))
        let older = iso(Date(timeIntervalSince1970: (nowMs - trashRetentionMs - 1) / 1000))
        let ids = expiredTrashIds([
            (id: "keep", trashedAt: exact),
            (id: "drop", trashedAt: older),
            (id: "fresh", trashedAt: "2026-11-18T00:00:00.000Z"),
            (id: "live", trashedAt: nil),
        ], nowMs: nowMs)
        XCTAssertEqual(ids, ["drop"])
    }

    func testThumbnailThrottle() {
        XCTAssertTrue(thumbDue(lastCaptureMs: nil, nowMs: 1_000, reason: "save"))
        XCTAssertTrue(thumbDue(lastCaptureMs: 0, nowMs: 1, reason: "first"))
        XCTAssertTrue(thumbDue(lastCaptureMs: 1_000, nowMs: 1_001, reason: "leave"))
        XCTAssertFalse(thumbDue(lastCaptureMs: 0, nowMs: thumbMinIntervalMs - 1, reason: "save"))
        XCTAssertTrue(thumbDue(lastCaptureMs: 0, nowMs: thumbMinIntervalMs, reason: "save"))
    }

    func testFormatLibraryDate() {
        let now = local(2026, 11, 19, 15, 0)
        XCTAssertEqual(formatLibraryDate(iso(local(2026, 11, 19, 14, 2)), now: now), "Today 14:02")
        XCTAssertEqual(formatLibraryDate(iso(local(2026, 11, 18, 9, 0)), now: now), "Yesterday")
        XCTAssertEqual(formatLibraryDate(iso(local(2026, 11, 12, 9, 0)), now: now), "12 Nov")
        XCTAssertEqual(formatLibraryDate("not-a-date", now: now), "")
    }

    func testMergeKeepsCloudRowsAndLocalOnlyNotebooks() {
        let cloud = [note(id: "cloud", title: "Cloud")]
        let localOnly = LocalNotebookMeta(
            id: "local", title: "On this iPad", pageCount: 2,
            createdAt: "2026-11-01T00:00:00.000Z", updatedAt: "2026-11-02T00:00:00.000Z",
            hasBackground: false, missingPdf: nil
        )
        let same = LocalNotebookMeta(
            id: "cloud", title: "stale local title", pageCount: 1,
            createdAt: "2026-11-01T00:00:00.000Z", updatedAt: "2026-11-01T00:00:00.000Z",
            hasBackground: false, missingPdf: nil,
            cloudId: "cloud", baseVersion: 3
        )
        let merged = mergeLibraryRows(cloud: cloud, local: [localOnly, same])
        XCTAssertEqual(Set(merged.map(\.id)), ["cloud", "local"])
        XCTAssertEqual(merged.first { $0.id == "cloud" }?.title, "Cloud")
        XCTAssertEqual(merged.first { $0.id == "local" }?.version, 0)
        let preview = libraryRowsForSpace(cloud + [note(id: "other", title: "Other")], spaceId: "local", previewOwnerId: "owner")
        XCTAssertEqual(preview.map(\.id).sorted(), ["cloud", "other"])
        XCTAssertEqual(libraryRowsForSpace(cloud, spaceId: "someone", previewOwnerId: "owner").count, 0)
    }
}

private func folder(id: String, name: String, parentId: String? = nil, color: String? = nil) -> FolderMeta {
    FolderMeta(
        id: id, ownerId: "owner", parentId: parentId, name: name, color: color,
        createdAt: "2026-11-01T00:00:00.000Z", updatedAt: "2026-11-01T00:00:00.000Z"
    )
}

private func note(
    id: String,
    title: String,
    updatedAt: String = "2026-11-18T00:00:00.000Z",
    createdAt: String = "2026-11-01T00:00:00.000Z",
    folderId: String? = nil,
    starred: Bool = false,
    openedAt: String? = nil,
    trashedAt: String? = nil
) -> NotebookMeta {
    NotebookMeta(
        id: id, ownerId: "owner", title: title, xoppPath: "", pdfPath: nil, pageCount: 1,
        updatedAt: updatedAt, createdAt: createdAt, version: 1, folderId: folderId,
        starred: starred, openedAt: openedAt, trashedAt: trashedAt
    )
}

private func local(_ year: Int, _ month: Int, _ day: Int, _ hour: Int, _ minute: Int) -> Date {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = TimeZone.current
    return calendar.date(from: DateComponents(year: year, month: month, day: day, hour: hour, minute: minute))!
}

private func iso(_ date: Date) -> String {
    let formatter = ISO8601DateFormatter()
    formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
    formatter.timeZone = TimeZone(secondsFromGMT: 0)
    return formatter.string(from: date)
}

private func parseUTC(_ text: String) -> Date? {
    let formatter = ISO8601DateFormatter()
    formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
    return formatter.date(from: text)
}
