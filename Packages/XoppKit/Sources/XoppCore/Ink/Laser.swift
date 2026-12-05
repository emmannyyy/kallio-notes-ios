
import Foundation

/// Laser pointer trail model. Port of `xournal-web/src/ink/laser.ts` and `xournal-android/.../ink/Laser.kt`.
///
/// Trails belong to one writing *session* (TLS-01, `kallio-qa/specs/laser-session.md`). While any trail is
/// down the session is alive and every trail is drawn at full opacity. After the last pen-up the session
/// stays fully visible for `Laser.graceMs`, then every trail fades together over `Laser.fadeMs` and the
/// whole session is removed. A pen-down while the session's ink is still on screen (grace or fade)
/// continues the same session.
/// Nothing here touches the document model, undo history, dirty state, or saved `.xopp`.
public struct LaserTrail: Equatable, Sendable {
    public let page: Int
    public internal(set) var points: [Pt]
    /// Timestamp (milliseconds) when the pen lifted, or `nil` while the pen is down.
    public internal(set) var end: Double?

    public init(page: Int, points: [Pt] = [], end: Double? = nil) {
        self.page = page
        self.points = points
        self.end = end
    }

    public var isDown: Bool { end == nil }
}

public final class Laser {
    /// Full-opacity time after the last pen-up before the session starts to fade (`GRACE_MS`).
    public static let graceMs: Double = 1200
    /// Duration of the shared linear fade once the grace period ends (`FADE_MS`).
    public static let fadeMs: Double = 500
    /// Time from the last pen-up until the session is removed.
    public static var lifetimeMs: Double { graceMs + fadeMs }

    /// Constant on-screen stroke widths (screen points) at any zoom, matching the web's CSS px.
    public static let glowWidth: Double = 9.0
    public static let coreWidth: Double = 3.5

    /// Soft outer glow: `rgba(255, 60, 60, 0.35)`.
    public static let glowAlpha: Double = 0.35
    public static let glowColor = Rgba(r: 255, g: 60, b: 60, a: 89)

    /// Bright inner core: `#ff2b2b`.
    public static let coreColor = Rgba(r: 255, g: 43, b: 43, a: 255)

    /// Trails of the current session, oldest first.
    public private(set) var trails: [LaserTrail] = []

    /// Session clock: time (ms) of the last pen-up while no trail is down; `nil` while a trail is down
    /// or when there is no session.
    public private(set) var lastUp: Double?

    public init() {}

    /// True while a trail is down (the session cannot fade).
    public var isDown: Bool { trails.last?.isDown == true }

    /// Opacity in `0...1` shared by every trail of the session: `1` while a trail is down or within
    /// `graceMs` of the last pen-up, then linear to `0` over `fadeMs`. `0` when there is no session.
    public func alpha(at now: Double) -> Double {
        guard !trails.isEmpty else { return 0 }
        guard let lastUp else { return 1 }
        guard now.isFinite, lastUp.isFinite else { return 0 }
        let since = now - lastUp
        if since <= Self.graceMs { return 1 }
        return min(1, max(0, 1 - (since - Self.graceMs) / Self.fadeMs))
    }

    /// True once the grace period is over and the session is fading (not yet removed).
    public func isFading(at now: Double) -> Bool {
        guard !trails.isEmpty, let lastUp, now.isFinite else { return false }
        return now - lastUp > Self.graceMs
    }

    /// Start a new trail on `page` at page point `(x, y)`. Non-finite points are dropped.
    /// Stops the session clock, so trails still on screen (grace or fade) continue the same session.
    public func start(page: Int, x: Double, y: Double) {
        guard x.isFinite, y.isFinite else { return }
        trails.append(LaserTrail(page: page, points: [Pt(x: x, y: y)], end: nil))
        lastUp = nil
    }

    /// Append a page point to the active (pen-down) trail. Ignored if no trail is down or point is non-finite.
    public func add(x: Double, y: Double) {
        guard x.isFinite, y.isFinite else { return }
        guard !trails.isEmpty, trails[trails.count - 1].isDown else { return }
        trails[trails.count - 1].points.append(Pt(x: x, y: y))
    }

    /// Lift the pen at timestamp `now` (ms), starting the session's grace period. Idempotent.
    public func end(at now: Double) {
        guard now.isFinite else { return }
        guard !trails.isEmpty, trails[trails.count - 1].isDown else { return }
        trails[trails.count - 1].end = now
        lastUp = now
    }

    /// Drop only the currently down trail (pinch starts, palm rejection, tool change mid-stroke).
    /// The rest of the session behaves as if the pen had just lifted at `now`: its grace period starts now.
    public func cancelActive(at now: Double) {
        guard let last = trails.last, last.isDown else { return }
        trails.removeLast()
        lastUp = trails.isEmpty ? nil : (now.isFinite ? now : lastUp)
    }

    /// Remove the whole session once `now - lastUp >= graceMs + fadeMs` (never while a trail is down).
    /// Returns the pages that were showing a trail before pruning, so the caller paints once more
    /// on the frame the session vanishes to clear the overlay.
    @discardableResult
    public func prune(at now: Double) -> Set<Int> {
        guard !trails.isEmpty else { return [] }
        let pages = Set(trails.map(\.page))
        guard now.isFinite, let lastUp else { return pages }
        if now - lastUp >= Self.lifetimeMs {
            trails.removeAll()
            self.lastUp = nil
        }
        return pages
    }

    /// True while `page` has at least one trail.
    public func onPage(_ page: Int) -> Bool {
        trails.contains { $0.page == page }
    }

    /// True while a session is alive (down, in its grace period, or fading).
    public var isActive: Bool {
        !trails.isEmpty
    }

    /// Drop the session immediately (for example, when closing or switching documents).
    public func clear() {
        trails.removeAll()
        lastUp = nil
    }
}
