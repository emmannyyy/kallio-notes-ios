import Foundation

public final class HeldTimer {
    var cancelled = false
    var work: DispatchWorkItem?
}

public final class AutosaveScheduler {
    public static let idleMs = 25_000.0
    public static let maxMs = 120_000.0

    private let idle: Double
    private let cap: Double
    private let save: () -> Void
    private let busy: () -> Bool
    private let retry: Double
    private let now: () -> Double
    private let setTimer: (@escaping () -> Void, Double) -> AnyObject
    private let clearTimer: (AnyObject) -> Void
    private var timer: AnyObject?
    private var firstEdit: Double?

    public init(
        idleMs: Double = AutosaveScheduler.idleMs,
        maxMs: Double = AutosaveScheduler.maxMs,
        save: @escaping () -> Void,
        busy: @escaping () -> Bool = { false },
        busyRetryMs: Double = 500,
        now: @escaping () -> Double = { Date().timeIntervalSince1970 * 1000 },
        setTimer: ((@escaping () -> Void, Double) -> AnyObject)? = nil,
        clearTimer: ((AnyObject) -> Void)? = nil
    ) {
        self.idle = idleMs
        self.cap = maxMs
        self.save = save
        self.busy = busy
        self.retry = busyRetryMs
        self.now = now
        self.setTimer = setTimer ?? { fn, ms in
            let held = HeldTimer()
            let work = DispatchWorkItem {
                if !held.cancelled { fn() }
            }
            held.work = work
            DispatchQueue.main.asyncAfter(deadline: .now() + ms / 1000, execute: work)
            return held
        }
        self.clearTimer = clearTimer ?? { token in
            guard let held = token as? HeldTimer else { return }
            held.cancelled = true
            held.work?.cancel()
        }
    }

    public func poke() {
        let t = now()
        if firstEdit == nil { firstEdit = t }
        let due = min(t + idle, (firstEdit ?? t) + cap)
        clear()
        timer = setTimer({ self.fire() }, max(0, due - t))
    }

    public func flush() {
        guard timer != nil else { return }
        clear()
        firstEdit = nil
        save()
    }

    public func cancel() {
        clear()
        firstEdit = nil
    }

    public func pending() -> Bool {
        timer != nil
    }

    private func fire() {
        timer = nil
        if busy() {
            timer = setTimer({ self.fire() }, retry)
            return
        }
        firstEdit = nil
        save()
    }

    private func clear() {
        if let timer { clearTimer(timer) }
        timer = nil
    }
}

public func backoffDelay(attempt: Int, baseMs: Double = 5000, maxMs: Double = 120_000) -> Double {
    let n = max(0, attempt)
    let shift = min(n, 20)
    return min(maxMs, baseMs * pow(2, Double(shift)))
}
