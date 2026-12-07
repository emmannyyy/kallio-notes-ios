import XCTest
@testable import XoppSync

private let user = "aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa"

/// In-memory bucket and function. `log` is the order of calls, sync included.
@MainActor
private final class Fake: AccountDeletionBackend, AccountDeletionSync {
    var log: [String] = []
    var role: String? = "student"
    var files: Set<String> = []
    var response = AccountDeletionResponse(status: 200)
    var roleError: Error?
    var listError: Error?
    var removeError: Error?
    var requestError: Error?
    var removeKeepsFiles = false
    var canStop = true
    var removedBatches: [[String]] = []

    func profileRole() async throws -> String? {
        log.append("role")
        if let roleError { throw roleError }
        return role
    }

    func stop() async -> Bool {
        log.append("stop")
        return canStop
    }

    func resume() async {
        log.append("resume")
    }

    func listObjects(path: String, limit: Int, offset: Int) async throws -> [AccountObject] {
        log.append("list \(path.replacingOccurrences(of: user, with: "u")) \(offset)")
        if let listError { throw listError }
        var names: [String: Bool] = [:]
        for file in files where file.hasPrefix(path + "/") {
            let rest = file.dropFirst(path.count + 1).split(separator: "/")
            names[String(rest[0])] = rest.count > 1
        }
        let sorted = names.keys.sorted()
        return sorted.dropFirst(offset).prefix(limit).map { AccountObject(name: $0, isFolder: names[$0] == true) }
    }

    func removeObjects(paths: [String]) async throws {
        log.append("remove \(paths.count)")
        if let removeError { throw removeError }
        removedBatches.append(paths)
        if !removeKeepsFiles { files.subtract(paths) }
    }

    func requestDeletion() async throws -> AccountDeletionResponse {
        log.append("delete")
        if let requestError { throw requestError }
        return response
    }
}

@MainActor
final class AccountDeletionTests: XCTestCase {
    private func run(_ fake: Fake, userId: String = user, pageSize: Int = 100, batchSize: Int = 100) async -> AccountDeletionOutcome {
        await AccountDeletion(userId: userId, backend: fake, sync: fake, pageSize: pageSize, batchSize: batchSize).run()
    }

    private func withFile() -> Fake {
        let fake = Fake()
        fake.files = ["\(user)/n1/1.xopp"]
        return fake
    }

    func testOrderIsRoleStopFilesThenAccount() async {
        let fake = withFile()
        let outcome = await run(fake)
        XCTAssertEqual(outcome, .deleted)
        XCTAssertEqual(fake.log, ["role", "stop", "list u 0", "list u/n1 0", "remove 1", "list u 0", "delete"])
        XCTAssertTrue(fake.files.isEmpty)
    }

    func testListsRecursivelyWithPagingAndRemovesInBatches() async {
        let fake = Fake()
        for note in 0..<5 {
            for file in 0..<3 { fake.files.insert("\(user)/n\(note)/\(file).xopp") }
        }
        fake.files.insert("\(user)/loose.pdf")
        fake.files.insert("bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb/n/1.xopp")
        let outcome = await run(fake, pageSize: 2, batchSize: 5)
        XCTAssertEqual(outcome, .deleted)
        XCTAssertEqual(fake.removedBatches.map(\.count), [5, 5, 5, 1])
        XCTAssertEqual(fake.files, ["bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb/n/1.xopp"])
        XCTAssertTrue(fake.log.contains("list u 2"))
        XCTAssertEqual(fake.log.last, "delete")
    }

    func testNoFilesGoesStraightToTheAccount() async {
        let fake = Fake()
        let outcome = await run(fake)
        XCTAssertEqual(outcome, .deleted)
        XCTAssertEqual(fake.log, ["role", "stop", "list u 0", "delete"])
    }

    func testStaffAreRefusedBeforeAnythingIsTouched() async {
        for role in ["teacher", "admin", " Admin "] {
            let fake = withFile()
            fake.role = role
            let outcome = await run(fake)
            XCTAssertEqual(outcome, .staff)
            XCTAssertEqual(fake.log, ["role"])
            XCTAssertEqual(fake.files.count, 1)
        }
    }

    func testMissingProfileTouchesNothing() async {
        let fake = withFile()
        fake.role = nil
        let outcome = await run(fake)
        XCTAssertEqual(outcome, .noProfile(cloudFilesRemoved: false))
        XCTAssertEqual(fake.log, ["role"])
    }

    func testOfflineAtTheRoleCheckTouchesNothing() async {
        let fake = withFile()
        fake.roleError = URLError(.notConnectedToInternet)
        let outcome = await run(fake)
        XCTAssertEqual(outcome, .unreachable(cloudFilesRemoved: false))
        XCTAssertEqual(fake.log, ["role"])
    }

    func testUnsavedNotebookStopsTheDeletion() async {
        let fake = withFile()
        fake.canStop = false
        let outcome = await run(fake)
        XCTAssertEqual(outcome, .failed(message: "An open notebook couldn't be saved on this iPad.", cloudFilesRemoved: false))
        XCTAssertEqual(fake.log, ["role", "stop", "resume"])
    }

    func testListFailureKeepsTheAccount() async {
        let fake = withFile()
        fake.listError = AccountDeletionError.offline
        let outcome = await run(fake)
        XCTAssertEqual(outcome, .unreachable(cloudFilesRemoved: false))
        XCTAssertFalse(fake.log.contains("delete"))
        XCTAssertEqual(fake.log.last, "resume")
    }

    func testRemoveFailureNeverReachesTheAccount() async {
        let fake = withFile()
        fake.removeError = CloudFailure(message: "Storage said no.")
        let outcome = await run(fake)
        XCTAssertEqual(outcome, .failed(message: "Storage said no.", cloudFilesRemoved: true))
        XCTAssertFalse(fake.log.contains("delete"))
        XCTAssertEqual(fake.log.last, "resume")
    }

    func testFilesThatSurviveARemoveStopTheDeletion() async {
        let fake = withFile()
        fake.removeKeepsFiles = true
        let outcome = await run(fake)
        XCTAssertEqual(outcome, .failed(message: "Some cloud files couldn't be deleted.", cloudFilesRemoved: true))
        XCTAssertFalse(fake.log.contains("delete"))
    }

    func testNetworkFailureAtTheFunctionKeepsTheAccountAndCanRetry() async {
        let fake = withFile()
        fake.requestError = URLError(.timedOut)
        let first = await run(fake)
        XCTAssertEqual(first, .unreachable(cloudFilesRemoved: true))
        XCTAssertEqual(fake.log.last, "resume")
        XCTAssertTrue(accountDeletionReport(first).canRetry)

        fake.requestError = nil
        let second = await run(fake)
        XCTAssertEqual(second, .deleted)
    }

    func testServerStatusCodes() async {
        let cases: [(AccountDeletionResponse, AccountDeletionOutcome)] = [
            (AccountDeletionResponse(status: 401), .signInAgain(cloudFilesRemoved: false)),
            (AccountDeletionResponse(status: 404, message: "Profile not found"), .noProfile(cloudFilesRemoved: false)),
            (AccountDeletionResponse(status: 409, message: "Staff"), .staff),
            (AccountDeletionResponse(status: 500, message: "boom"), .failed(message: "boom", cloudFilesRemoved: false)),
            (AccountDeletionResponse(status: 503), .failed(message: "The server answered 503.", cloudFilesRemoved: false)),
        ]
        for (response, expected) in cases {
            let fake = Fake()
            fake.response = response
            let outcome = await run(fake)
            XCTAssertEqual(outcome, expected)
            XCTAssertEqual(fake.log.last, "resume", "sync resumes after \(response.status)")
        }
    }

    func testExpiredSessionAndUnknownErrorsDoNotLeakText() async {
        let expired = Fake()
        expired.requestError = AccountDeletionError.signInAgain
        let first = await run(expired)
        XCTAssertEqual(first, .signInAgain(cloudFilesRemoved: false))

        struct Leaky: LocalizedError { var errorDescription: String? { "Bearer eyJsecret" } }
        let leaky = Fake()
        leaky.requestError = Leaky()
        let second = await run(leaky)
        XCTAssertEqual(second, .failed(message: "The request failed.", cloudFilesRemoved: false))
    }

    func testABadUserIdListsNothing() async {
        for bad in ["", "local", "../x"] {
            let fake = withFile()
            let outcome = await run(fake, userId: bad)
            XCTAssertNotEqual(outcome, .deleted)
            XCTAssertEqual(fake.log, [])
        }
    }

    func testReports() {
        XCTAssertEqual(accountDeletionReport(.deleted).title, "Your account was deleted")
        XCTAssertEqual(accountDeletionReport(.staff).message, accountStaffMessage)
        XCTAssertFalse(accountDeletionReport(.staff).canRetry)
        XCTAssertTrue(accountDeletionReport(.unreachable(cloudFilesRemoved: false)).message.contains("unchanged"))
        XCTAssertTrue(accountDeletionReport(.unreachable(cloudFilesRemoved: true)).message.contains("already been removed"))
        XCTAssertTrue(accountDeletionWarning(removeLocal: false).contains("stay on this iPad"))
        XCTAssertTrue(accountDeletionWarning(removeLocal: true).contains("removed too"))
    }

    func testNonce() {
        let first = SignInNonce.random()
        XCTAssertEqual(first.count, 32)
        XCTAssertNotEqual(first, SignInNonce.random())
        XCTAssertEqual(
            SignInNonce.sha256("abc"),
            "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad"
        )
    }
}

final class AccountSpaceTests: XCTestCase {
    private var root: URL!

    override func setUpWithError() throws {
        root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: root)
    }

    private func make(_ id: String, title: String, in space: String) throws {
        let directory = LocalDirectory(root: root, spaceId: space)
        let meta = LocalNotebookMeta(
            id: id, title: title, pageCount: 1, createdAt: "2026-01-01T00:00:00.000Z",
            updatedAt: "2026-01-02T00:00:00.000Z", hasBackground: false, missingPdf: nil,
            owner: space, cloudId: id, baseVersion: 3, unsent: true, folderId: "f", starred: true,
            cloudPdfPath: "x/y.pdf"
        )
        try directory.makeNotebook(meta, xopp: Data(title.utf8))
    }

    func testKeepMovesNotebooksToLocalWithoutTheCloudLink() throws {
        try make("n1", title: "Mine", in: user)
        let library = LocalDirectory(root: root, spaceId: user)
        XCTAssertEqual(library.releaseSpaceToLocal(user), 0)

        let local = try LocalDirectory(root: root).list()
        XCTAssertEqual(local.map(\.title), ["Mine"])
        let meta = try XCTUnwrap(local.first)
        XCTAssertNil(meta.owner)
        XCTAssertNil(meta.cloudId)
        XCTAssertNil(meta.baseVersion)
        XCTAssertNil(meta.unsent)
        XCTAssertNil(meta.cloudPdfPath)
        XCTAssertNil(meta.folderId)
        XCTAssertEqual(meta.starred, true)
        XCTAssertFalse(FileManager.default.fileExists(atPath: root.appendingPathComponent(user).path))
    }

    func testKeepNeverOverwritesALocalNotebookWithTheSameId() throws {
        try make("n1", title: "Local one", in: LibrarySpace.local)
        try make("n1", title: "Account one", in: user)
        XCTAssertEqual(LocalDirectory(root: root).releaseSpaceToLocal(user), 0)

        let local = LocalDirectory(root: root)
        XCTAssertEqual(Set(try local.list().map(\.title)), ["Local one", "Account one"])
        XCTAssertEqual(try local.readDocument(id: "n1"), Data("Local one".utf8))
    }

    func testRemoveDeletesOnlyThatAccount() throws {
        try make("n1", title: "Local one", in: LibrarySpace.local)
        try make("n2", title: "Account one", in: user)
        let library = LocalDirectory(root: root)
        try library.removeSpace(user)
        try library.removeSpace(LibrarySpace.local)
        try library.removeSpace("..")

        XCTAssertFalse(FileManager.default.fileExists(atPath: root.appendingPathComponent(user).path))
        XCTAssertEqual(try library.list().map(\.title), ["Local one"])
    }
}
