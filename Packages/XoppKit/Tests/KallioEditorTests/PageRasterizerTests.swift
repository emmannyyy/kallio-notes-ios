import KallioEditor
import XCTest

final class PageRasterizerTests: XCTestCase {
    func testDropsASupersededJobAndRunsNewestHighPriorityFirst() {
        let rasterizer = PageRasterizer()
        let started = DispatchSemaphore(value: 0)
        let release = DispatchSemaphore(value: 0)
        let log = Log()
        let idle = expectation(description: "idle")
        rasterizer.onBecameIdle = { idle.fulfill() }

        // Holds the serial queue while the others are enqueued.
        rasterizer.enqueue(id: "blocker", priority: 9) { _, _ in
            started.signal()
            release.wait()
        }
        XCTAssertEqual(started.wait(timeout: .now() + 5), .success)

        func add(_ id: String, _ name: String, priority: Int) {
            rasterizer.enqueue(id: id, priority: priority) { isCurrent, finishOnMain in
                guard isCurrent() else { return }
                log.add(name)
                finishOnMain { log.add("delivered \(name)") }
            }
        }
        add("low", "low", priority: 0)
        add("a", "a old", priority: 2)
        add("b", "b", priority: 2)
        add("a", "a new", priority: 2)
        add("c", "cancelled", priority: 5)
        rasterizer.cancel(id: "c")
        XCTAssertTrue(rasterizer.hasCurrentJob(id: "a"))
        XCTAssertFalse(rasterizer.hasCurrentJob(id: "c"))
        XCTAssertFalse(rasterizer.isIdle)
        release.signal()

        wait(for: [idle], timeout: 5)
        XCTAssertEqual(log.all.filter { !$0.hasPrefix("delivered") }, ["a new", "b", "low"])
        XCTAssertEqual(log.all.filter { $0.hasPrefix("delivered") }, ["delivered a new", "delivered b", "delivered low"])
        XCTAssertTrue(rasterizer.isIdle)
    }

    func testAJobSupersededWhileRunningSeesIsCurrentTurnFalse() {
        let rasterizer = PageRasterizer()
        let started = DispatchSemaphore(value: 0)
        let release = DispatchSemaphore(value: 0)
        let log = Log()
        let done = expectation(description: "newer job ran")
        rasterizer.enqueue(id: "tile", priority: 1) { isCurrent, _ in
            started.signal()
            release.wait()
            log.add("old current: \(isCurrent())")
        }
        XCTAssertEqual(started.wait(timeout: .now() + 5), .success)
        rasterizer.enqueue(id: "tile", priority: 1) { isCurrent, finishOnMain in
            log.add("new current: \(isCurrent())")
            finishOnMain { done.fulfill() }
        }
        release.signal()
        wait(for: [done], timeout: 5)
        XCTAssertEqual(log.all, ["old current: false", "new current: true"])
    }

    private final class Log: @unchecked Sendable {
        private let lock = NSLock()
        private var entries: [String] = []

        func add(_ entry: String) {
            lock.lock()
            entries.append(entry)
            lock.unlock()
        }

        var all: [String] {
            lock.lock()
            defer { lock.unlock() }
            return entries
        }
    }
}
