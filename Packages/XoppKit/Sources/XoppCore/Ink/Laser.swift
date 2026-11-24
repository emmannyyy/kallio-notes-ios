import Foundation

/// Laser pointer trail model. Port of `xournal-web/src/ink/laser.ts` and `xournal-android/.../ink/Laser.kt`.
///
/// Overlay-only trails that fade linearly over `Laser.fadeMs` (1.5 s) from each trail's own pen-up.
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

    /// Opacity in `0...1`: `1` while the pen is down, then falls linearly to `0` over `Laser.fadeMs`.
    public func alpha(at now: Double) -> Double {
        guard let end else { return 1 }
        guard now.isFinite, end.isFinite else { return 0 }
        return min(1, max(0, 1 - (now - end) / Laser.fadeMs))
    }
}

public final class Laser {
    /// Fade duration after pen-up, matching `FADE_MS` in `xournal-web/src/ink/laser.ts`.
    public static let fadeMs: Double = 1500

    /// Constant on-screen stroke widths (screen points) at any zoom, matching the web's CSS px.
    public static let glowWidth: Double = 9.0
    public static let coreWidth: Double = 3.5

    /// Soft outer glow: `rgba(255, 60, 60, 0.35)`.
    public static let glowAlpha: Double = 0.35
    public static let glowColor = Rgba(r: 255, g: 60, b: 60, a: 89)

    /// Bright inner core: `#ff2b2b`.
    public static let coreColor = Rgba(r: 255, g: 43, b: 43, a: 255)

    /// Trails currently alive, oldest first.
    public private(set) var trails: [LaserTrail] = []

    public init() {}

    /// Start a new trail on `page` at page point `(x, y)`. Non-finite points are dropped.
    public func start(page: Int, x: Double, y: Double) {
        guard x.isFinite, y.isFinite else { return }
        trails.append(LaserTrail(page: page, points: [Pt(x: x, y: y)], end: nil))
    }

    /// Append a page point to the active (pen-down) trail. Ignored if no trail is down or point is non-finite.
    public func add(x: Double, y: Double) {
        guard x.isFinite, y.isFinite else { return }
        guard !trails.isEmpty, trails[trails.count - 1].isDown else { return }
        trails[trails.count - 1].points.append(Pt(x: x, y: y))
    }

    /// Lift the pen at timestamp `now` (ms), starting the active trail's fade clock. Idempotent.
    public func end(at now: Double) {
        guard now.isFinite else { return }
        guard !trails.isEmpty, trails[trails.count - 1].isDown else { return }
        trails[trails.count - 1].end = now
    }

    /// Drop only the currently down trail (for example, an unarmed finger cancelled by a pinch).
    /// Previously lifted fading trails are left untouched.
    public func cancelActive() {
        guard let last = trails.last, last.isDown else { return }
        trails.removeLast()
    }

    /// Drop faded trails (`now - end >= fadeMs`).
    /// Returns the pages that were showing a trail before pruning, so the caller paints once more
    /// on the frame the last trail vanishes to clear the overlay.
    @discardableResult
    public func prune(at now: Double) -> Set<Int> {
        guard !trails.isEmpty else { return [] }
        let pages = Set(trails.map(\.page))
        guard now.isFinite else { return pages }
        trails.removeAll { trail in
            guard let end = trail.end else { return false }
            return now - end >= Self.fadeMs
        }
        return pages
    }

    /// True while `page` has at least one trail.
    public func onPage(_ page: Int) -> Bool {
        trails.contains { $0.page == page }
    }

    /// True while any trail is alive (down or fading).
    public var isActive: Bool {
        !trails.isEmpty
    }

    /// Drop every trail immediately (for example, when closing or switching documents).
    public func clear() {
        trails.removeAll()
    }
}
