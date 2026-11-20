import XCTest
@testable import XoppSync

final class SchedulerTests: XCTestCase {
    func testSavesOnceAfterTheLastEdit() {
        let clock = ManualClock()
        var saves: [Double] = []
        let scheduler = clock.scheduler(busy: { false }, save: { saves.append(clock.now) })
        scheduler.poke()
        clock.advance(10_000)
        scheduler.poke()
        clock.advance(24_999)
        XCTAssertEqual(saves, [])
        clock.advance(1)
        XCTAssertEqual(saves, [35_000])
        clock.advance(300_000)
        XCTAssertEqual(saves.count, 1)
    }

    func testCapsTheWaitAtTwoMinutes() {
        let clock = ManualClock()
        var saves: [Double] = []
        let scheduler = clock.scheduler(busy: { false }, save: { saves.append(clock.now) })
        var t = 0.0
        while t < 200_000 {
            scheduler.poke()
            clock.advance(5_000)
            t += 5_000
        }
        XCTAssertEqual(saves, [120_000])
        clock.advance(30_000)
        XCTAssertEqual(saves, [120_000, 220_000])
    }

    func testWaitsWhileInkIsBusy() {
        let clock = ManualClock()
        var busy = true
        var saves: [Double] = []
        let scheduler = clock.scheduler(busy: { busy }, save: { saves.append(clock.now) })
        scheduler.poke()
        clock.advance(30_000)
        XCTAssertEqual(saves, [])
        XCTAssertTrue(scheduler.pending())
        busy = false
        clock.advance(500)
        XCTAssertEqual(saves, [30_500])
    }

    func testFlushSavesOnlyWhenSomethingIsWaiting() {
        let clock = ManualClock()
        var saves: [Double] = []
        let scheduler = clock.scheduler(busy: { false }, save: { saves.append(clock.now) })
        scheduler.flush()
        XCTAssertEqual(saves, [])
        scheduler.poke()
        clock.advance(1_000)
        scheduler.flush()
        XCTAssertEqual(saves, [1_000])
        clock.advance(60_000)
        XCTAssertEqual(saves.count, 1)
        scheduler.poke()
        scheduler.cancel()
        clock.advance(200_000)
        XCTAssertEqual(saves.count, 1)
    }

    func testLocalDiskDebounceIsTwoSeconds() {
        let clock = ManualClock()
        var saves: [Double] = []
        let scheduler = clock.scheduler(
            idleMs: SaveCadence.localIdleMs,
            maxMs: SaveCadence.localIdleMs,
            busy: { false },
            save: { saves.append(clock.now) }
        )
        scheduler.poke()
        clock.advance(1_999)
        XCTAssertEqual(saves, [])
        clock.advance(1)
        XCTAssertEqual(saves, [2_000])
        scheduler.poke()
        clock.advance(2_000)
        XCTAssertEqual(saves, [2_000, 4_000])
    }

    func testCloudCadenceStaysTheWebClock() {
        XCTAssertEqual(AutosaveScheduler.idleMs, 25_000)
        XCTAssertEqual(AutosaveScheduler.maxMs, 120_000)
        XCTAssertEqual(SaveCadence.cloudIdleMs, AutosaveScheduler.idleMs)
        XCTAssertEqual(SaveCadence.cloudMaxMs, AutosaveScheduler.maxMs)
        XCTAssertEqual(SaveCadence.localIdleMs, 2_000)
    }

    func testBackoff() {
        XCTAssertEqual(
            [0, 1, 2, 3, 4, 5, 6, 30].map { backoffDelay(attempt: $0) },
            [5_000, 10_000, 20_000, 40_000, 80_000, 120_000, 120_000, 120_000]
        )
    }
}

private final class ManualClock {
    private struct Timer {
        var id: Int
        var due: Double
        var fn: () -> Void
    }

    var now: Double = 0
    private var timers: [Timer] = []
    private var nextId = 0

    func scheduler(
        idleMs: Double = 25_000,
        maxMs: Double = 120_000,
        busy: @escaping () -> Bool,
        save: @escaping () -> Void
    ) -> AutosaveScheduler {
        AutosaveScheduler(
            idleMs: idleMs,
            maxMs: maxMs,
            save: save,
            busy: busy,
            busyRetryMs: 500,
            now: { [weak self] in self?.now ?? 0 },
            setTimer: { [weak self] fn, ms in
                self?.add(fn, ms) ?? HeldTimer()
            },
            clearTimer: { [weak self] token in
                self?.remove(token)
            }
        )
    }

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

    private func add(_ fn: @escaping () -> Void, _ ms: Double) -> AnyObject {
        nextId += 1
        let id = nextId
        timers.append(Timer(id: id, due: now + ms, fn: fn))
        let token = TimerBox(id: id)
        return token
    }

    private func remove(_ token: AnyObject) {
        guard let box = token as? TimerBox else { return }
        timers.removeAll { $0.id == box.id }
    }
}

private final class TimerBox: AnyObject {
    let id: Int
    init(id: Int) { self.id = id }
}
