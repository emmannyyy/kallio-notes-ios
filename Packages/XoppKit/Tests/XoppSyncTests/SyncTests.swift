import XCTest
@testable import XoppSync

final class SyncTests: XCTestCase {
    private let owner = "11111111-1111-4111-8111-111111111111"
    private let other = "22222222-2222-4222-8222-222222222222"
    private var seq = 0

    func testPlanInsertsAFirstSaveAndAMissingRow() {
        XCTAssertEqual(planCloudSave(baseVersion: 0, serverVersion: nil), .insert)
        XCTAssertEqual(planCloudSave(baseVersion: 0, serverVersion: 4), .insert)
        XCTAssertEqual(planCloudSave(baseVersion: 2, serverVersion: nil), .insert)
    }

    func testPlanUpdatesOnlyTheVersionWeEdited() {
        XCTAssertEqual(planCloudSave(baseVersion: 3, serverVersion: 3), .update(nextVersion: 4))
        XCTAssertEqual(planCloudSave(baseVersion: 3, serverVersion: 5), .copy)
    }

    func testTitleFromFilenameStripsTheExtension() {
        XCTAssertEqual(titleFromFilename("Marked script.xopp"), "Marked script")
        XCTAssertEqual(titleFromFilename("old.XOJ"), "old")
        XCTAssertEqual(titleFromFilename("Worksheet 3.pdf"), "Worksheet 3")
        XCTAssertEqual(titleFromFilename("EXAM.PDF"), "EXAM")
        XCTAssertEqual(titleFromFilename("  "), "Untitled")
    }

    func testConflictCopyTitleAvoidsCollisions() {
        XCTAssertEqual(conflictCopyTitle("Marked"), "Marked (copy)")
        XCTAssertEqual(conflictCopyTitle("Marked (copy)"), "Marked (copy)")
        XCTAssertEqual(conflictCopyTitle("Marked", taken: ["Marked (copy)"]), "Marked (copy 2)")
        XCTAssertTrue(conflictMessage("Marked (copy)").contains("Marked (copy)"))
    }

    func testUploadsThePdfOnceThenOnlyANewXoppVersion() throws {
        let store = InMemoryStore()
        let id = newId()
        let pdf = bytes("pdf-v1")
        let first = try saveCloudNotebook(store: store, request: SaveRequest(
            notebookId: id, baseVersion: 0, title: "Script", pageCount: 4,
            xopp: bytes("xopp-1"), pdf: pdf, pdfName: "paper.pdf", ownerId: owner,
            now: "2026-11-18T01:00:00.000Z"
        ), newId: newId)
        XCTAssertEqual(first.status, .saved)
        XCTAssertEqual(first.notebook.version, 1)
        XCTAssertEqual(first.notebook.pdfPath, try pdfObjectPath(ownerId: owner, notebookId: id))
        XCTAssertEqual(store.files[try xoppObjectPath(ownerId: owner, notebookId: id, version: 1)], bytes("xopp-1"))
        XCTAssertEqual(store.files[try pdfObjectPath(ownerId: owner, notebookId: id)], pdf)

        let second = try saveCloudNotebook(store: store, request: SaveRequest(
            notebookId: id, baseVersion: 1, title: "Script", pageCount: 4,
            xopp: bytes("xopp-2"), pdf: bytes("pdf-should-not-replace"), pdfName: "paper.pdf", ownerId: owner,
            now: "2026-11-18T02:00:00.000Z"
        ), newId: newId)
        XCTAssertEqual(second.status, .saved)
        XCTAssertEqual(second.notebook.version, 2)
        XCTAssertEqual(second.notebook.xoppPath, try xoppObjectPath(ownerId: owner, notebookId: id, version: 2))
        XCTAssertEqual(store.files[try xoppObjectPath(ownerId: owner, notebookId: id, version: 1)], bytes("xopp-1"))
        XCTAssertEqual(store.files[try xoppObjectPath(ownerId: owner, notebookId: id, version: 2)], bytes("xopp-2"))
        XCTAssertEqual(store.files[try pdfObjectPath(ownerId: owner, notebookId: id)], pdf)
        XCTAssertEqual(store.notebooks[id]?.pdfPath, try pdfObjectPath(ownerId: owner, notebookId: id))
    }

    func testConflictKeepsTheServerRowAndInsertsACopy() throws {
        let id = newId()
        let original = meta(id: id, version: 4, title: "Script", xoppPath: try xoppObjectPath(ownerId: owner, notebookId: id, version: 4))
        let store = InMemoryStore(notebooks: [original])
        store.files[original.xoppPath] = bytes("theirs")
        let outcome = try saveCloudNotebook(store: store, request: SaveRequest(
            notebookId: id, baseVersion: 3, title: "Script", pageCount: 2,
            xopp: bytes("mine"), pdf: bytes("bg"), pdfName: "paper.pdf", ownerId: owner,
            now: "2026-11-18T03:00:00.000Z"
        ), newId: newId)
        XCTAssertEqual(outcome.status, .conflictCopy)
        XCTAssertEqual(outcome.previousId, id)
        XCTAssertEqual(outcome.notebook.title, "Script (copy)")
        XCTAssertEqual(outcome.notebook.version, 1)
        XCTAssertNotEqual(outcome.notebook.id, id)
        XCTAssertEqual(store.notebooks[id], original)
        XCTAssertEqual(store.files[original.xoppPath], bytes("theirs"))
        XCTAssertEqual(store.files[outcome.notebook.xoppPath], bytes("mine"))
        XCTAssertEqual(store.files[outcome.notebook.pdfPath!], bytes("bg"))
    }

    func testALostConditionalUpdateDoesNotReplaceTheOldObject() throws {
        let id = newId()
        let original = meta(id: id, version: 1, xoppPath: try xoppObjectPath(ownerId: owner, notebookId: id, version: 1))
        let store = InMemoryStore(notebooks: [original])
        store.files[original.xoppPath] = bytes("acked")
        let racing = RacingStore(inner: store)
        let outcome = try saveCloudNotebook(store: racing, request: SaveRequest(
            notebookId: id, baseVersion: 1, title: "Script", pageCount: 1,
            xopp: bytes("race"), pdf: nil, pdfName: nil, ownerId: owner,
            now: "2026-11-18T04:00:00.000Z"
        ), newId: newId)
        XCTAssertEqual(outcome.status, .conflictCopy)
        XCTAssertEqual(store.notebooks[id]?.version, 7)
        XCTAssertEqual(store.notebooks[id]?.xoppPath, original.xoppPath)
        XCTAssertEqual(store.files[original.xoppPath], bytes("acked"))
        XCTAssertEqual(store.files[try xoppObjectPath(ownerId: owner, notebookId: id, version: 2)], bytes("race"))
        XCTAssertEqual(store.files[outcome.notebook.xoppPath], bytes("race"))
        XCTAssertNotEqual(outcome.notebook.id, id)
    }

    func testDoesNotUpdateANotebookOwnedBySomeoneElse() throws {
        let id = newId()
        let store = InMemoryStore(notebooks: [meta(id: id, version: 1, ownerId: other)])
        let outcome = try saveCloudNotebook(store: store, request: SaveRequest(
            notebookId: id, baseVersion: 1, title: "Script", pageCount: 1,
            xopp: bytes("nope"), pdf: nil, pdfName: nil, ownerId: owner
        ), newId: newId)
        XCTAssertEqual(outcome.status, .conflictCopy)
        XCTAssertEqual(store.notebooks[id]?.ownerId, other)
        XCTAssertEqual(store.notebooks[id]?.version, 1)
    }

    func testQueueReplacesBytesAndKeepsTheFirstBaseVersion() {
        let first = enqueueSave([], item(1, pdf: bytes("pdf"), pdfName: "a.pdf"))
        let second = enqueueSave(first, item(2, baseVersion: 9, title: "Script edited"))
        XCTAssertEqual(second.count, 1)
        XCTAssertEqual(second[0].baseVersion, 2)
        XCTAssertEqual(second[0].pageCount, 2)
        XCTAssertEqual(second[0].title, "Script edited")
        XCTAssertEqual(second[0].xopp, bytes("xopp-2"))
        XCTAssertEqual(second[0].pdf, bytes("pdf"))
        XCTAssertEqual(second[0].pdfName, "a.pdf")
    }

    func testQueueDropsTheOldestPastTheLimit() {
        var queue: [QueuedSave] = []
        for i in 0..<5 {
            queue = enqueueSave(queue, item(i, localKey: "k\(i)", notebookId: nil), limit: 3)
        }
        XCTAssertEqual(queue.map(\.localKey), ["k2", "k3", "k4"])
    }

    func testCacheKeepsAPdfOnlyOnTheNewestNotebook() {
        let older = CachedNotebook(
            id: "a", title: "A", version: 1, pageCount: 1, updatedAt: "t",
            xopp: bytes("a"), pdf: bytes("pdf-a"), pdfName: "a.pdf",
            pdfPath: "11111111-1111-4111-8111-111111111111/a/background.pdf", cachedAt: "1"
        )
        let newer = CachedNotebook(
            id: "b", title: "A", version: 1, pageCount: 1, updatedAt: "t",
            xopp: bytes("b"), pdf: bytes("pdf-b"), pdfName: "b.pdf", pdfPath: older.pdfPath, cachedAt: "2"
        )
        let third = CachedNotebook(
            id: "c", title: "A", version: 1, pageCount: 1, updatedAt: "t",
            xopp: bytes("c"), pdf: bytes("pdf-c"), pdfName: "a.pdf", pdfPath: older.pdfPath, cachedAt: "3"
        )
        var cache = rememberNotebook([], older, notebooks: 2, pdfs: 1)
        cache = rememberNotebook(cache, newer, notebooks: 2, pdfs: 1)
        cache = rememberNotebook(cache, third, notebooks: 2, pdfs: 1)
        XCTAssertEqual(cache.map(\.id), ["c", "b"])
        XCTAssertEqual(cache[0].pdf, bytes("pdf-c"))
        XCTAssertNil(cache[1].pdf)
    }

    func testDrainSendsACreateThenTheNewerPayload() throws {
        let store = InMemoryStore()
        let id = "33333333-3333-4333-8333-0000000000ab"
        let sent = QueuedSave(
            localKey: id, notebookId: id, baseVersion: 0, title: "Script", pageCount: 1,
            xopp: bytes("first"), pdf: bytes("bg"), pdfName: "paper.pdf", enqueuedAt: "t1"
        )
        var newer = sent
        newer.xopp = bytes("second")
        newer.pageCount = 2
        newer.enqueuedAt = "t2"
        newer.pdf = nil
        let drained = runQueuedSaves(store: store, queue: [sent, newer], ownerId: owner, newId: newId, onLine: true)
        XCTAssertFalse(drained.offline)
        XCTAssertNil(drained.error)
        XCTAssertTrue(drained.queue.isEmpty)
        XCTAssertEqual(drained.outcomes.map { $0.notebook.version }, [1, 2])
        XCTAssertEqual(store.notebooks[id]?.version, 2)
        XCTAssertEqual(store.files[try pdfObjectPath(ownerId: owner, notebookId: id)], bytes("bg"))
        XCTAssertEqual(store.files[try xoppObjectPath(ownerId: owner, notebookId: id, version: 1)], bytes("first"))
        XCTAssertEqual(store.files[try xoppObjectPath(ownerId: owner, notebookId: id, version: 2)], bytes("second"))
    }

    func testDrainStopsOnANetworkError() {
        let store = InMemoryStore()
        let failing = FailingUpload(inner: store)
        let a = item(1, localKey: "a", notebookId: nil)
        let b = item(2, localKey: "b", notebookId: nil)
        let drained = runQueuedSaves(store: failing, queue: [a, b], ownerId: owner, newId: newId, onLine: true)
        XCTAssertTrue(drained.offline)
        XCTAssertEqual(drained.outcomes.count, 0)
        XCTAssertEqual(drained.queue.map(\.localKey), ["a", "b"])
    }

    func testDrainDoesNotCallTheStoreWhileOffline() {
        let store = CountingStore()
        let drained = runQueuedSaves(store: store, queue: [item(1)], ownerId: owner, newId: newId, onLine: false)
        XCTAssertEqual(store.calls, 0)
        XCTAssertTrue(drained.offline)
        XCTAssertEqual(drained.queue.count, 1)
    }

    func testSettleKeepsANewerEditOnTheConflictCopy() throws {
        let id = "33333333-3333-4333-8333-0000000000ac"
        let copy = "33333333-3333-4333-8333-0000000000ad"
        let sent = item(1, localKey: id, notebookId: id, enqueuedAt: "t1")
        let newer = item(2, localKey: id, notebookId: id, enqueuedAt: "t2")
        let outcome = SaveOutcome(
            status: .conflictCopy,
            notebook: meta(id: copy, version: 1, title: "Script (copy)", pdfPath: try pdfObjectPath(ownerId: owner, notebookId: copy)),
            previousId: id,
            message: "kept"
        )
        let left = settleQueue([sent, newer], sent: sent, outcome: outcome)
        XCTAssertEqual(left.count, 1)
        XCTAssertEqual(left[0].notebookId, copy)
        XCTAssertEqual(left[0].baseVersion, 1)
        XCTAssertNil(left[0].pdf)
    }

    func testOfflineErrorClassification() {
        XCTAssertFalse(isOfflineError(CloudFailure(message: "permission denied"), onLine: true))
        XCTAssertTrue(isOfflineError(CloudFailure(message: "Failed to fetch"), onLine: true))
        XCTAssertTrue(isOfflineError(CloudFailure(message: "Load failed", transport: true), onLine: true))
        XCTAssertTrue(isOfflineError(CloudFailure(message: "permission denied"), onLine: false))
    }

    func testAnOlderSequenceIsDroppedAfterANewerSaveLands() {
        let sequencer = SaveSequencer()
        let first = sequencer.capture(bytes: bytes("one"), generation: 1)
        let second = sequencer.capture(bytes: bytes("two"), generation: 2)
        XCTAssertTrue(sequencer.land(second))
        XCTAssertFalse(sequencer.land(first))
        XCTAssertEqual(sequencer.landedSequence, second.sequence)
        XCTAssertEqual(second.bytes, bytes("two"))
    }

    private func newId() -> String {
        seq += 1
        return String(format: "33333333-3333-4333-8333-%012x", seq)
    }

    private func bytes(_ text: String) -> Data {
        Data(text.utf8)
    }

    private func meta(
        id: String,
        version: Int,
        title: String = "Notes",
        ownerId: String? = nil,
        xoppPath: String? = nil,
        pdfPath: String? = nil
    ) -> NotebookMeta {
        NotebookMeta(
            id: id,
            ownerId: ownerId ?? owner,
            title: title,
            xoppPath: xoppPath ?? "\(owner)/\(id)/\(max(version, 1)).xopp",
            pdfPath: pdfPath,
            pageCount: 1,
            updatedAt: "2026-11-18T00:00:00.000Z",
            createdAt: "2026-11-18T00:00:00.000Z",
            version: version
        )
    }

    private func item(
        _ n: Int,
        localKey: String? = nil,
        notebookId: String? = "33333333-3333-4333-8333-000000000001",
        baseVersion: Int? = nil,
        title: String? = nil,
        pdf: Data? = nil,
        pdfName: String? = nil,
        enqueuedAt: String? = nil
    ) -> QueuedSave {
        QueuedSave(
            localKey: localKey ?? "local-1",
            notebookId: notebookId,
            baseVersion: baseVersion ?? 2,
            title: title ?? "Script",
            pageCount: n,
            xopp: bytes("xopp-\(n)"),
            pdf: pdf,
            pdfName: pdfName,
            enqueuedAt: enqueuedAt ?? "t\(n)"
        )
    }
}

private final class RacingStore: CloudStore {
    let inner: InMemoryStore
    init(inner: InMemoryStore) { self.inner = inner }
    func getNotebook(id: String) throws -> NotebookMeta? { try inner.getNotebook(id: id) }
    func insertNotebook(_ row: NotebookMeta) throws -> NotebookMeta { try inner.insertNotebook(row) }
    func upload(path: String, body: Data, contentType: String) throws { try inner.upload(path: path, body: body, contentType: contentType) }
    func updateIfVersion(id: String, expectedVersion: Int, patch: NotebookPatch) throws -> NotebookMeta? {
        guard var row = inner.notebooks[id], row.version == expectedVersion else { return nil }
        row.version = 7
        row.title = "from the other iPad"
        inner.notebooks[id] = row
        return nil
    }
}

private final class FailingUpload: CloudStore {
    let inner: InMemoryStore
    init(inner: InMemoryStore) { self.inner = inner }
    func getNotebook(id: String) throws -> NotebookMeta? { try inner.getNotebook(id: id) }
    func insertNotebook(_ row: NotebookMeta) throws -> NotebookMeta { try inner.insertNotebook(row) }
    func updateIfVersion(id: String, expectedVersion: Int, patch: NotebookPatch) throws -> NotebookMeta? {
        try inner.updateIfVersion(id: id, expectedVersion: expectedVersion, patch: patch)
    }
    func upload(path: String, body: Data, contentType: String) throws {
        throw CloudFailure(message: "Failed to fetch", transport: true)
    }
}

private final class CountingStore: CloudStore {
    var calls = 0
    func getNotebook(id: String) throws -> NotebookMeta? { calls += 1; return nil }
    func insertNotebook(_ row: NotebookMeta) throws -> NotebookMeta { calls += 1; return row }
    func updateIfVersion(id: String, expectedVersion: Int, patch: NotebookPatch) throws -> NotebookMeta? { calls += 1; return nil }
    func upload(path: String, body: Data, contentType: String) throws { calls += 1 }
}
