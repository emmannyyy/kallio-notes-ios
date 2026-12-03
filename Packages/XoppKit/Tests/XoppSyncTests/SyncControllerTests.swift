import XCTest
import XoppCore
@testable import XoppSync

final class SyncControllerTests: XCTestCase {
    private let owner = "11111111-1111-4111-8111-111111111111"
    private let notebook = "aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa"

    func testOneCloudSaveAfterTheCadenceAndNotAgain() throws {
        let harness = try Harness()
        let payload = Data("landed-v2".utf8)
        harness.controller.noteEdit(generation: 2)
        harness.controller.noteLanded(bytes: payload, generation: 2)
        harness.clock.advance(24_999)
        XCTAssertEqual(harness.store.notebooks[notebook]?.version, 1)
        harness.clock.advance(1)
        let path = try xoppObjectPath(ownerId: owner, notebookId: notebook, version: 2)
        XCTAssertEqual(harness.store.files[path], payload)
        XCTAssertEqual(harness.store.notebooks[notebook]?.version, 2)
        XCTAssertEqual(harness.controller.phase, .saved)
        XCTAssertFalse(harness.controller.unsaved)
        harness.clock.advance(200_000)
        XCTAssertEqual(harness.store.files[path], payload)
        XCTAssertEqual(harness.store.files.count, 1)
    }

    func testBackgroundSavesImmediately() throws {
        let harness = try Harness()
        let payload = Data("background".utf8)
        harness.controller.noteEdit(generation: 1)
        harness.controller.noteLanded(bytes: payload, generation: 1)
        XCTAssertEqual(harness.store.notebooks[notebook]?.version, 1)
        harness.controller.background()
        let path = try xoppObjectPath(ownerId: owner, notebookId: notebook, version: 2)
        XCTAssertEqual(harness.store.files[path], payload)
        XCTAssertEqual(harness.clock.now, 0)
    }

    func testLeavingWaitsForTheSave() throws {
        let harness = try Harness()
        let payload = Data("leave".utf8)
        harness.controller.noteEdit(generation: 3)
        harness.controller.noteLanded(bytes: payload, generation: 3)
        harness.controller.leave()
        XCTAssertEqual(harness.store.notebooks[notebook]?.version, 2)
        XCTAssertEqual(harness.store.files[try xoppObjectPath(ownerId: owner, notebookId: notebook, version: 2)], payload)
        XCTAssertEqual(harness.controller.phase, .saved)
    }

    func testOfflineEditsCollapseToOneItemThenUploadOnce() throws {
        let harness = try Harness()
        harness.controller.setOnline(false)
        for generation in 1...3 {
            let bytes = Data("edit-\(generation)".utf8)
            harness.controller.noteEdit(generation: generation)
            harness.controller.noteLanded(bytes: bytes, generation: generation)
            harness.controller.background()
        }
        XCTAssertEqual(harness.controller.queue.count, 1)
        XCTAssertEqual(harness.controller.queue[0].baseVersion, 1)
        XCTAssertEqual(harness.controller.queue[0].xopp, Data("edit-3".utf8))
        XCTAssertEqual(harness.store.notebooks[notebook]?.version, 1)
        XCTAssertEqual(harness.store.files.count, 0)
        harness.controller.setOnline(true)
        XCTAssertEqual(harness.store.notebooks[notebook]?.version, 2)
        XCTAssertEqual(harness.store.files.count, 1)
        XCTAssertEqual(
            harness.store.files[try xoppObjectPath(ownerId: owner, notebookId: notebook, version: 2)],
            Data("edit-3".utf8)
        )
    }

    func testServerMovedOnInsertsACopyAndLeavesTheOriginal() throws {
        let harness = try Harness(serverVersion: 5)
        harness.controller.attachCloud(id: notebook, version: 4, title: "Title", pdfPath: nil)
        let original = try XCTUnwrap(harness.store.notebooks[notebook])
        let mine = Data("mine".utf8)
        harness.controller.noteEdit(generation: 1)
        harness.controller.noteLanded(bytes: mine, generation: 1)
        harness.controller.leave()
        XCTAssertEqual(harness.store.notebooks[notebook], original)
        XCTAssertNil(harness.store.files[original.xoppPath])
        let copies = harness.store.notebooks.values.filter { $0.title == "Title (copy)" }
        XCTAssertEqual(copies.count, 1)
        let copy = try XCTUnwrap(copies.first)
        XCTAssertEqual(copy.version, 1)
        XCTAssertNotEqual(copy.id, notebook)
        XCTAssertEqual(harness.store.files[copy.xoppPath], mine)
        XCTAssertEqual(harness.controller.notice, conflictMessage("Title (copy)"))
    }

    func testHoldOnStaleWaitsForAnAnswerInsteadOfACopy() throws {
        let harness = try Harness(serverVersion: 5)
        harness.controller.holdOnStale = true
        harness.controller.attachCloud(id: notebook, version: 4, title: "Title", pdfPath: nil)
        let original = try XCTUnwrap(harness.store.notebooks[notebook])
        harness.controller.noteEdit(generation: 1)
        harness.controller.noteLanded(bytes: Data("mine".utf8), generation: 1)
        harness.controller.leave()
        // Nothing written anywhere: no copy, the newer row untouched.
        XCTAssertEqual(harness.store.notebooks.count, 1)
        XCTAssertEqual(harness.store.notebooks[notebook], original)
        XCTAssertEqual(harness.controller.stale, 5)
        XCTAssertTrue(harness.controller.unsaved)
        XCTAssertEqual(harness.controller.checkRemote(), .newerDirty(5))

        let copy = try harness.controller.keepMineAsCopy(title: "Title (copy)", pdf: Data("pdf".utf8), pdfName: "a.pdf")
        XCTAssertEqual(copy.title, "Title (copy)")
        XCTAssertNotEqual(copy.id, notebook)
        XCTAssertEqual(harness.store.files[copy.xoppPath], Data("mine".utf8))
        XCTAssertNotNil(copy.pdfPath)
        XCTAssertEqual(harness.store.notebooks[notebook], original)
        XCTAssertNil(harness.controller.stale)
        XCTAssertFalse(harness.controller.unsaved)
        XCTAssertTrue(harness.controller.queue.isEmpty)
        XCTAssertEqual(harness.controller.notice, conflictMessage("Title (copy)"))
    }

    func testCheckRemoteCleanVersusDirtyAndLoadTheirs() throws {
        let harness = try Harness(serverVersion: 2)
        harness.controller.holdOnStale = true
        harness.controller.attachCloud(id: notebook, version: 2, title: "Title", pdfPath: nil)
        XCTAssertEqual(harness.controller.checkRemote(), .current)
        harness.store.notebooks[notebook]?.version = 3
        XCTAssertEqual(harness.controller.checkRemote(), .newerClean(3))
        XCTAssertNil(harness.controller.stale)
        harness.controller.noteEdit(generation: 1)
        XCTAssertEqual(harness.controller.checkRemote(), .newerDirty(3))
        XCTAssertEqual(harness.controller.stale, 3)
        harness.controller.loadTheirs()
        XCTAssertNil(harness.controller.stale)
        XCTAssertFalse(harness.controller.unsaved)
        XCTAssertEqual(harness.store.notebooks.count, 1)
        harness.controller.setOnline(false)
        XCTAssertEqual(harness.controller.checkRemote(), .unknown)
    }

    func testUploadUsesTheBytesThatLandedNotAFreshEncoding() throws {
        let harness = try Harness()
        let landed = Data([0x1f, 0x8b, 0x01, 0x02, 0x03])
        harness.controller.noteEdit(generation: 4)
        harness.controller.noteLanded(bytes: landed, generation: 4)
        harness.controller.leave()
        let uploaded = harness.store.files[try xoppObjectPath(ownerId: owner, notebookId: notebook, version: 2)]
        XCTAssertEqual(uploaded, landed)
    }

    func testAnEditDuringCaptureStaysDirtyAndUploadsTheLandedBytesOnce() throws {
        let harness = try Harness()
        let landed = Data("snapshot".utf8)
        var fired = false
        harness.controller.beforeCapture = {
            guard !fired else { return }
            fired = true
            harness.controller.noteEdit(generation: 9)
        }
        harness.controller.noteEdit(generation: 4)
        harness.controller.noteLanded(bytes: landed, generation: 4)
        harness.controller.background()
        XCTAssertTrue(harness.controller.unsaved)
        XCTAssertEqual(harness.store.files.count, 1)
        XCTAssertEqual(harness.store.files.values.first, landed)
    }

    func testALocalNotebookIsNotUploadedUntilSaveToCloud() throws {
        let harness = try Harness(linked: false)
        harness.controller.noteEdit(generation: 1)
        harness.controller.noteLanded(bytes: Data("local".utf8), generation: 1)
        harness.clock.advance(200_000)
        harness.controller.background()
        XCTAssertTrue(harness.store.files.isEmpty)
        XCTAssertEqual(harness.store.notebooks.count, 0)
        harness.controller.noteLanded(bytes: Data("local".utf8), generation: 1)
        harness.controller.saveToCloud()
        XCTAssertEqual(harness.store.notebooks.count, 1)
        XCTAssertEqual(harness.store.files.values.first, Data("local".utf8))
        XCTAssertEqual(harness.controller.phase, .saved)
    }

    func testChipUsesTheWebCadenceWords() {
        let text = cloudStatusText(linked: true, phase: .saved, savedAt: 0, now: 120_000, online: true, unsaved: false)
        XCTAssertEqual(text.label, "Saved")
        XCTAssertEqual(text.title, "Saved to cloud · 2 min ago")
        XCTAssertEqual(
            cloudStatusText(linked: false, phase: .idle, savedAt: nil, now: 0, online: true, unsaved: false).title,
            "Not in cloud – Save to cloud"
        )
        XCTAssertEqual(
            cloudStatusText(linked: true, phase: .offline, savedAt: nil, now: 0, online: false, unsaved: true).title,
            "Offline – will sync"
        )
        XCTAssertEqual(SaveCadence.cloudIdleMs, 25_000)
        XCTAssertEqual(SaveCadence.cloudMaxMs, 120_000)
    }

    func testDownloadCapDropsTheOldestAndKeepsTheOpenNotebook() {
        XCTAssertEqual(downloadCacheByteCap, 2_147_483_648)
        let entries = [
            DownloadCacheEntry(id: "old", bytes: 40, openedAt: 1),
            DownloadCacheEntry(id: "open", bytes: 80, openedAt: 2),
            DownloadCacheEntry(id: "new", bytes: 40, openedAt: 3),
        ]
        XCTAssertEqual(idsToEvict(entries, cap: 100, protecting: "open"), ["old", "new"])
        XCTAssertEqual(idsToEvict(entries, cap: 100, protecting: nil), ["old", "open"])
        XCTAssertEqual(idsToEvict(entries, cap: 200), [])
    }

    func testNotebookDeepLink() {
        let id = "AAAAAAAA-AAAA-4AAA-8AAA-AAAAAAAAAAAA"
        XCTAssertEqual(
            notebookDeepLink(URL(string: "xournal://notebook/\(id)")!),
            id.lowercased()
        )
        XCTAssertNil(notebookDeepLink(URL(string: "xournal://auth-callback")!))
        XCTAssertNil(notebookDeepLink(URL(string: "xournal://notebook/not-a-uuid")!))
        XCTAssertNil(notebookDeepLink(URL(string: "file:///tmp/a.xopp")!))
        XCTAssertEqual(
            notebookDeepLink(URL(string: "https://xournal.studyszn.com/?notebook=\(id)")!),
            id.lowercased()
        )
        XCTAssertNil(notebookDeepLink(URL(string: "https://xournal.studyszn.com/")!))
        XCTAssertNil(notebookDeepLink(URL(string: "https://xournal.studyszn.com/?notebook=not-a-uuid")!))
        XCTAssertNil(notebookDeepLink(URL(string: "https://xournal.studyszn.com/other?notebook=\(id)")!))
        XCTAssertNil(notebookDeepLink(URL(string: "https://example.com/?notebook=\(id)")!))
        XCTAssertNil(notebookDeepLink(URL(string: "http://xournal.studyszn.com/?notebook=\(id)")!))
    }

    func testSaveThenANewSessionUpdatesTheSameRow() throws {
        let harness = try Harness(linked: false)
        var stored: CloudLink?
        harness.controller.onLink = { stored = $0 }
        harness.controller.noteEdit(generation: 1)
        harness.controller.noteLanded(bytes: Data("one".utf8), generation: 1)
        harness.controller.saveToCloud()
        let link = try XCTUnwrap(stored)
        XCTAssertEqual(link.id, notebook)
        XCTAssertEqual(link.version, 1)
        var meta = LocalNotebookMeta(
            id: notebook, title: "Title", pageCount: 1,
            createdAt: "2026-11-20T00:00:00.000Z", updatedAt: "2026-11-20T00:00:00.000Z",
            hasBackground: false, missingPdf: nil
        )
        applyCloudLink(&meta, link)
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("link-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let directory = LocalDirectory(root: root)
        try directory.makeNotebook(meta, xopp: Data("one".utf8))
        let again = try directory.readMeta(id: notebook)
        XCTAssertEqual(again.cloudId, notebook)
        XCTAssertEqual(again.baseVersion, 1)
        XCTAssertEqual(again.unsent, false)

        let second = harness.makeController()
        second.attachCloud(id: again.cloudId!, version: again.baseVersion!, title: again.title, pdfPath: again.cloudPdfPath)
        second.noteEdit(generation: 2)
        second.noteLanded(bytes: Data("two".utf8), generation: 2)
        second.leave()
        XCTAssertEqual(harness.store.notebooks.count, 1)
        XCTAssertEqual(harness.store.notebooks[notebook]?.version, 2)
        XCTAssertFalse(harness.store.notebooks.values.contains { $0.title.contains("(copy)") })
        XCTAssertEqual(harness.store.files[harness.store.notebooks[notebook]!.xoppPath], Data("two".utf8))
    }

    func testUnsentFileUploadsOnceAfterRelaunch() throws {
        let harness = try Harness()
        harness.controller.setOnline(false)
        let payload = Data("offline".utf8)
        harness.controller.noteEdit(generation: 4)
        harness.controller.noteLanded(bytes: payload, generation: 4)
        harness.controller.background()
        XCTAssertEqual(harness.store.notebooks[notebook]?.version, 1)
        var meta = LocalNotebookMeta(
            id: notebook, title: "Title", pageCount: 1,
            createdAt: "2026-11-20T00:00:00.000Z", updatedAt: "2026-11-20T00:00:00.000Z",
            hasBackground: false, missingPdf: nil,
            cloudId: notebook, baseVersion: 1, unsent: true
        )
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("unsent-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let directory = LocalDirectory(root: root)
        try directory.makeNotebook(meta, xopp: payload)
        let stored = try directory.readMeta(id: notebook)
        XCTAssertEqual(stored.unsent, true)

        let second = harness.makeController()
        second.onLink = { link in
            applyCloudLink(&meta, link)
            try? directory.writeMeta(meta)
        }
        second.attachCloud(id: stored.cloudId!, version: stored.baseVersion!, title: stored.title, pdfPath: nil)
        if stored.unsent == true {
            let bytes = try directory.readDocument(id: notebook)
            second.noteEdit(generation: 4)
            second.noteLanded(bytes: bytes, generation: 4)
            second.setOnline(true)
        }
        XCTAssertEqual(harness.store.notebooks.count, 1)
        XCTAssertEqual(harness.store.notebooks[notebook]?.version, 2)
        XCTAssertEqual(harness.store.files.count, 1)
        XCTAssertEqual(try directory.readMeta(id: notebook).unsent, false)
    }

    func testDeletedElsewhereDoesNotSpawnAnotherNotebook() throws {
        let harness = try Harness()
        harness.store.notebooks[notebook] = nil
        harness.controller.noteEdit(generation: 1)
        harness.controller.noteLanded(bytes: Data("kept".utf8), generation: 1)
        harness.controller.leave()
        XCTAssertEqual(harness.store.notebooks.count, 1)
        let created = try XCTUnwrap(harness.store.notebooks.values.first)
        XCTAssertEqual(created.version, 1)
        XCTAssertNotEqual(created.id, notebook)
        harness.controller.noteEdit(generation: 2)
        harness.controller.noteLanded(bytes: Data("kept-2".utf8), generation: 2)
        harness.controller.leave()
        XCTAssertEqual(harness.store.notebooks.count, 1)
        XCTAssertEqual(harness.store.notebooks[created.id]?.version, 2)
        XCTAssertEqual(harness.store.files[harness.store.notebooks[created.id]!.xoppPath], Data("kept-2".utf8))
    }

    func testSaveWritesPageCountAndPdfOnce() throws {
        let harness = try Harness(linked: false)
        harness.controller.pageCount = 6
        harness.controller.pdf = Data("%PDF".utf8)
        harness.controller.pdfName = "paper.pdf"
        harness.controller.noteEdit(generation: 1)
        harness.controller.noteLanded(bytes: Data("x".utf8), generation: 1)
        harness.controller.saveToCloud()
        let row = try XCTUnwrap(harness.store.notebooks[notebook])
        XCTAssertEqual(row.pageCount, 6)
        let pdfPath = try pdfObjectPath(ownerId: owner, notebookId: notebook)
        XCTAssertEqual(row.pdfPath, pdfPath)
        XCTAssertEqual(harness.store.files[pdfPath], Data("%PDF".utf8))
        harness.controller.noteEdit(generation: 2)
        harness.controller.noteLanded(bytes: Data("y".utf8), generation: 2)
        harness.controller.leave()
        XCTAssertEqual(harness.store.files[pdfPath], Data("%PDF".utf8))
        XCTAssertEqual(harness.store.notebooks[notebook]?.pageCount, 6)
        XCTAssertNil(harness.controller.pdf)
    }

    func testUploadObjectNameCarriesASuffix() throws {
        let harness = try Harness()
        harness.controller.objectSuffix = { "abcd1234" }
        harness.controller.noteEdit(generation: 1)
        harness.controller.noteLanded(bytes: Data("suffixed".utf8), generation: 1)
        harness.controller.leave()
        let path = try XCTUnwrap(harness.store.notebooks[notebook]?.xoppPath)
        XCTAssertTrue(path.hasSuffix("/v2-abcd1234.xopp"), path)
        XCTAssertEqual(harness.store.files[path], Data("suffixed".utf8))
    }

    func testAFailedSaveRetriesOnce() throws {
        let harness = try Harness()
        harness.store.failUploads = 1
        harness.controller.noteEdit(generation: 1)
        harness.controller.noteLanded(bytes: Data("retry".utf8), generation: 1)
        harness.controller.leave()
        XCTAssertEqual(harness.store.notebooks[notebook]?.version, 1)
        XCTAssertTrue(harness.controller.noticeIsError)
        harness.clock.advance(backoffDelay(attempt: 0))
        XCTAssertEqual(harness.store.notebooks[notebook]?.version, 2)
        XCTAssertFalse(harness.controller.noticeIsError)
    }

    func testLocalOnlyCoverIsNotUploaded() {
        XCTAssertFalse(coverMayUpload(linked: false))
        XCTAssertTrue(coverMayUpload(linked: true))
        XCTAssertFalse(isEvictableCacheNotebook(cloudId: nil, unsent: false))
        XCTAssertFalse(isEvictableCacheNotebook(cloudId: notebook, unsent: true))
        XCTAssertTrue(isEvictableCacheNotebook(cloudId: notebook, unsent: false))
        XCTAssertTrue(isEvictableCacheNotebook(cloudId: notebook, unsent: nil))
    }

    func testConflictCopyClearsTheUnsavedFlag() throws {
        let harness = try Harness(serverVersion: 5)
        harness.controller.attachCloud(id: notebook, version: 4, title: "Title", pdfPath: nil)
        harness.controller.noteEdit(generation: 1)
        harness.controller.noteLanded(bytes: Data("mine".utf8), generation: 1)
        harness.controller.leave()
        XCTAssertFalse(harness.controller.unsaved)
        XCTAssertNotNil(harness.controller.savedAtMs)
        XCTAssertFalse(harness.controller.noticeIsError)
    }

    func testPendingRecordRoundTripAndTitleNode() throws {
        let item = QueuedSave(
            localKey: notebook,
            notebookId: notebook,
            baseVersion: 3,
            title: "Script",
            pageCount: 2,
            xopp: Data("exact".utf8),
            pdf: nil,
            pdfName: nil,
            enqueuedAt: "2026-11-20T00:00:00.000Z",
            generation: 4,
            sequence: 1
        )
        let again = queuedSave(from: pendingRecord(from: item))
        XCTAssertEqual(again, item)
        let fm = FileManager.default
        let root = fm.temporaryDirectory.appendingPathComponent("pending-\(UUID().uuidString)", isDirectory: true)
        defer { try? fm.removeItem(at: root) }
        let directory = LocalDirectory(root: root)
        try directory.writePending(id: notebook, record: pendingRecord(from: item))
        XCTAssertEqual(try directory.readPending(id: notebook).map(queuedSave(from:)), item)
        directory.clearPending(id: notebook)
        XCTAssertNil(try directory.readPending(id: notebook))

        let document = blankLinedDocument()
        replaceDocumentTitle(document, title: "Renamed")
        let saved = try read(data: try encodeXopp(document.saver.xml(document)))
        XCTAssertEqual(saved.title, "Renamed")
    }

    func testUpdateTitlePreservesRenameOnNextCloudSave() throws {
        let harness = try Harness(serverVersion: 1, linked: true)
        harness.controller.updateTitle("Kinematics Renamed")
        harness.controller.noteEdit(generation: 1)
        harness.controller.noteLanded(bytes: Data("v2".utf8), generation: 1)
        harness.controller.leave()
        XCTAssertEqual(harness.store.notebooks[notebook]?.title, "Kinematics Renamed")
        XCTAssertEqual(harness.controller.link?.title, "Kinematics Renamed")
    }

    private struct Harness {
        var clock = ManualSyncClock()
        var store = InMemoryStore()
        var controller: CloudSyncController

        init(serverVersion: Int = 1, linked: Bool = true) throws {
            let owner = "11111111-1111-4111-8111-111111111111"
            let notebook = "aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa"
            if linked {
                let path = try xoppObjectPath(ownerId: owner, notebookId: notebook, version: serverVersion)
                store.notebooks[notebook] = NotebookMeta(
                    id: notebook,
                    ownerId: owner,
                    title: "Title",
                    xoppPath: path,
                    pdfPath: nil,
                    pageCount: 1,
                    updatedAt: "2026-11-20T00:00:00.000Z",
                    createdAt: "2026-11-20T00:00:00.000Z",
                    version: serverVersion
                )
            }
            let clock = clock
            controller = CloudSyncController(
                store: store,
                ownerId: owner,
                now: { [clock] in clock.now },
                isoNow: { "2026-11-20T01:00:00.000Z" },
                newId: {
                    clock.issued += 1
                    return String(format: "bbbbbbbb-bbbb-4bbb-8bbb-%012d", clock.issued)
                },
                setTimer: { [clock] fn, ms in clock.add(fn, ms) },
                clearTimer: { [clock] token in clock.remove(token) }
            )
            if linked {
                controller.attachCloud(id: notebook, version: serverVersion, title: "Title", pdfPath: nil)
            } else {
                controller.attachLocal(id: notebook, title: "Title")
            }
            self.clock = clock
        }

        func makeController() -> CloudSyncController {
            let clock = clock
            let owner = "11111111-1111-4111-8111-111111111111"
            return CloudSyncController(
                store: store,
                ownerId: owner,
                now: { [clock] in clock.now },
                isoNow: { "2026-11-20T01:00:00.000Z" },
                newId: {
                    clock.issued += 1
                    return String(format: "bbbbbbbb-bbbb-4bbb-8bbb-%012d", clock.issued)
                },
                setTimer: { [clock] fn, ms in clock.add(fn, ms) },
                clearTimer: { [clock] token in clock.remove(token) }
            )
        }
    }
}

private final class ManualSyncClock {
    private struct Timer {
        var id: Int
        var due: Double
        var fn: () -> Void
    }

    var now: Double = 0
    var issued = 0
    private var timers: [Timer] = []
    private var nextId = 0

    func advance(_ ms: Double) {
        let target = now + ms
        while true {
            guard let next = timers.filter({ $0.due <= target }).min(by: { lhs, rhs in
                lhs.due < rhs.due || (lhs.due == rhs.due && lhs.id < rhs.id)
            }) else { break }
            now = next.due
            timers.removeAll { $0.id == next.id }
            next.fn()
        }
        now = target
    }

    func add(_ fn: @escaping () -> Void, _ ms: Double) -> AnyObject {
        nextId += 1
        let id = nextId
        timers.append(Timer(id: id, due: now + ms, fn: fn))
        return TimerBox(id: id)
    }

    func remove(_ token: AnyObject) {
        guard let box = token as? TimerBox else { return }
        timers.removeAll { $0.id == box.id }
    }
}

private final class TimerBox {
    let id: Int
    init(id: Int) { self.id = id }
}
