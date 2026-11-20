import XCTest
@testable import XoppSync

final class RowMappingTests: XCTestCase {
    func testNullsMatchTheWebRow() throws {
        let row = try decodeNotebook("""
        {
          "id": "abc",
          "owner_id": "uid",
          "title": null,
          "xopp_path": null,
          "pdf_path": null,
          "page_count": null,
          "updated_at": "2026-11-18T01:00:00+00:00",
          "created_at": "2026-11-18T00:00:00+00:00",
          "version": 3
        }
        """)
        let meta = notebookMeta(from: row)
        XCTAssertEqual(meta.title, "Untitled")
        XCTAssertEqual(meta.xoppPath, "")
        XCTAssertNil(meta.pdfPath)
        XCTAssertEqual(meta.pageCount, 0)
        XCTAssertNil(meta.folderId)
        XCTAssertFalse(meta.starred)
        XCTAssertNil(meta.thumbPath)
        XCTAssertNil(meta.openedAt)
        XCTAssertNil(meta.trashedAt)
        XCTAssertEqual(meta.version, 3)
        XCTAssertEqual(meta.ownerId, "uid")
    }

    func testBlankTitleAndPresentLibraryFields() throws {
        let row = try decodeNotebook("""
        {
          "id": "abc",
          "owner_id": "uid",
          "title": "  Hello  ",
          "xopp_path": "uid/abc/1.xopp",
          "pdf_path": "",
          "page_count": 2,
          "updated_at": "2026-11-18T01:00:00.000Z",
          "created_at": "2026-11-18T00:00:00.000Z",
          "version": 1,
          "folder_id": null,
          "starred": null,
          "thumb_path": null,
          "opened_at": "2026-11-18T02:00:00+00:00",
          "trashed_at": null
        }
        """)
        let meta = notebookMeta(from: row)
        XCTAssertEqual(meta.title, "Hello")
        XCTAssertEqual(meta.xoppPath, "uid/abc/1.xopp")
        XCTAssertEqual(meta.pdfPath, "")
        XCTAssertNil(meta.folderId)
        XCTAssertFalse(meta.starred)
        XCTAssertNil(meta.thumbPath)
        XCTAssertEqual(meta.openedAt, "2026-11-18T02:00:00+00:00")
        XCTAssertNil(meta.trashedAt)
    }

    func testWhitespaceOnlyTitleIsUntitled() throws {
        let row = try decodeNotebook("""
        {
          "id": "abc",
          "owner_id": "uid",
          "title": "  \u{00a0}  ",
          "xopp_path": "",
          "pdf_path": null,
          "page_count": 0,
          "updated_at": "t",
          "created_at": "t",
          "version": 1,
          "starred": true,
          "folder_id": "folder"
        }
        """)
        XCTAssertEqual(notebookMeta(from: row).title, "Untitled")
        XCTAssertTrue(notebookMeta(from: row).starred)
        XCTAssertEqual(notebookMeta(from: row).folderId, "folder")
    }

    func testFolderNullName() throws {
        let data = Data("""
        {"id":"f","owner_id":"uid","parent_id":null,"name":"  ","color":null,"created_at":"c","updated_at":"u"}
        """.utf8)
        let folder = folderMeta(from: try JSONDecoder().decode(FolderRow.self, from: data))
        XCTAssertEqual(folder.name, "Untitled")
        XCTAssertNil(folder.parentId)
        XCTAssertNil(folder.color)
    }

    func testInsertSendsSnakeCaseNulls() {
        let meta = NotebookMeta(
            id: "abc",
            ownerId: "uid",
            title: "Hello",
            xoppPath: "uid/abc/1.xopp",
            pdfPath: nil,
            pageCount: 2,
            updatedAt: "u",
            createdAt: "c",
            version: 1
        )
        let fields = notebookInsertFields(meta)
        XCTAssertEqual(fields["owner_id"], .string("uid"))
        XCTAssertEqual(fields["xopp_path"], .string("uid/abc/1.xopp"))
        XCTAssertEqual(fields["pdf_path"], .null)
        XCTAssertEqual(fields["page_count"], .int(2))
        XCTAssertEqual(fields["folder_id"], .null)
        XCTAssertEqual(fields["starred"], .bool(false))
        XCTAssertEqual(fields["thumb_path"], .null)
        XCTAssertEqual(fields["opened_at"], .null)
        XCTAssertEqual(fields["trashed_at"], .null)
        XCTAssertEqual(Set(fields.keys).count, 14)
    }

    func testContentUpdateLeavesLibraryColumnsOut() {
        let fields = notebookContentFields(NotebookPatch(
            title: "Hello",
            xoppPath: "p",
            pdfPath: nil,
            pageCount: 1,
            version: 4,
            updatedAt: "now"
        ))
        XCTAssertEqual(Set(fields.keys), ["title", "xopp_path", "pdf_path", "page_count", "version", "updated_at"])
        XCTAssertEqual(fields["pdf_path"], .null)
        XCTAssertEqual(fields["version"], .int(4))
    }

    func testEmptySettingsAreNotUsable() {
        XCTAssertFalse(usableSupabaseSettings(host: "", anonKey: "publishable-test"))
        XCTAssertFalse(usableSupabaseSettings(host: "example.supabase.co", anonKey: ""))
        XCTAssertFalse(usableSupabaseSettings(host: "$(SUPABASE_HOST)", anonKey: "publishable-test"))
        XCTAssertFalse(usableSupabaseSettings(host: "example.supabase.co", anonKey: "<anon>"))
        XCTAssertFalse(usableSupabaseSettings(host: "https://example.supabase.co", anonKey: "publishable-test"))
        XCTAssertTrue(usableSupabaseSettings(host: "example.supabase.co", anonKey: "publishable-test"))
    }

    func testAccessRoleJSON() {
        XCTAssertEqual(accessRole(fromJSON: Data("null".utf8)), nil)
        XCTAssertEqual(accessRole(fromJSON: Data("\"\"".utf8)), "")
        XCTAssertEqual(accessRole(fromJSON: Data("\"student\"".utf8)), "student")
        XCTAssertNil(accessRole(fromJSON: Data("12".utf8)))
    }

    private func decodeNotebook(_ json: String) throws -> NotebookRow {
        try JSONDecoder().decode(NotebookRow.self, from: Data(json.utf8))
    }
}
