import Foundation

/// Runs work at most once per `interval`: at once when it has been quiet, otherwise once at the
/// end of the interval with the latest closure. Main thread only.
public final class FindThrottle {
    private let interval: TimeInterval
    private let scheduler: InkScheduler
    private var last: TimeInterval?
    private var latest: (() -> Void)?
    private var cancelTrailing: (() -> Void)?

    public init(interval: TimeInterval = 0.5, scheduler: InkScheduler = InkMainScheduler()) {
        self.interval = interval
        self.scheduler = scheduler
    }

    public func call(_ work: @escaping () -> Void) {
        latest = work
        guard cancelTrailing == nil else { return }
        let wait = last.map { $0 + interval - scheduler.now } ?? 0
        if wait <= 0 {
            fire()
        } else {
            cancelTrailing = scheduler.schedule(after: wait) { [weak self] in self?.fire() }
        }
    }

    /// Drops the waiting run.
    public func cancel() {
        cancelTrailing?()
        cancelTrailing = nil
        latest = nil
    }

    private func fire() {
        cancelTrailing = nil
        guard let work = latest else { return }
        latest = nil
        last = scheduler.now
        work()
    }
}

/// Which background search is still wanted: only the newest one for the query on screen.
public struct FindTickets {
    public struct Ticket: Equatable, Sendable {
        public let query: String
        let number: Int
    }

    private var number = 0
    private var query = ""

    public init() {}

    public mutating func issue(_ query: String) -> Ticket {
        number += 1
        self.query = query
        return Ticket(query: query, number: number)
    }

    /// Every ticket issued so far becomes stale (query cleared, Find closed).
    public mutating func void() {
        number += 1
        query = ""
    }

    public func accepts(_ ticket: Ticket) -> Bool {
        ticket.number == number && ticket.query == query
    }
}
