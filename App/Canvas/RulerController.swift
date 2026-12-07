import UIKit
import XoppCore

/// State of the on-screen ruler (SHP-10). One per canvas, never saved in the notebook.
/// The ruler is held in screen points; a stroke gets it in page points at pen-down.
final class RulerController {
    /// A ruler put away with an evicted tab's canvas, so the next canvas for that notebook shows it again.
    private static var parked: [String: (ruler: ScreenRuler, size: CGSize)] = [:]

    private(set) var model: ScreenRuler?
    let view = RulerView()
    /// The canvas view size the model was last laid out in.
    private var viewSize = CGSize.zero
    /// The part of the canvas view the toolbar and safe areas leave free.
    private var usable = Box(minX: 0, minY: 0, maxX: 0, maxY: 0)
    /// The ruler in page points for the stroke being drawn along it.
    private var lock: Ruler?
    private var lockZoom = 1.0

    var isOn: Bool { model != nil }

    func setOn(_ on: Bool) {
        if !on {
            model = nil
            lock = nil
        } else if model == nil, viewSize.width > 1 {
            model = ScreenRuler.placed(
                viewWidth: Double(viewSize.width),
                viewHeight: Double(viewSize.height),
                usable: usable
            ).clamped(to: usable)
        }
        view.label = nil
        view.show(model)
    }

    /// Rotation, Split View, Stage Manager, or the toolbar being shown or hidden. Returns true when
    /// the ruler moved.
    @discardableResult
    func layout(viewSize size: CGSize, usable area: Box) -> Bool {
        guard size.width > 1, size.height > 1 else { return false }
        let old = viewSize
        viewSize = size
        usable = area
        guard let before = model else { return false }
        let next: ScreenRuler
        if abs(old.width - size.width) > 0.5 || abs(old.height - size.height) > 0.5 {
            next = before.resized(
                fromWidth: Double(old.width),
                fromHeight: Double(old.height),
                toWidth: Double(size.width),
                toHeight: Double(size.height),
                usable: area
            )
        } else {
            next = before.clamped(to: area)
        }
        model = next
        view.show(next)
        return next != before
    }

    /// A drag or turn from the ruler gesture. Never leaves the screen.
    func apply(_ next: ScreenRuler, turning: Bool) {
        guard model != nil else { return }
        let clamped = next.clamped(to: usable)
        model = clamped
        view.label = turning ? RulerLabel(text: formatDegrees(-clamped.angle), s: clamped.length / 2) : nil
        view.show(clamped)
    }

    func endGesture() {
        view.label = nil
    }

    /// Where the demo launch argument puts it.
    func setAngle(_ angle: Double) {
        guard var next = model else { return }
        next.angle = angle
        apply(next, turning: false)
    }

    func setZoom(_ zoom: CGFloat) {
        view.zoom = zoom
    }

    func pageRuler(page: Int, zoom: CGFloat, pageOriginOnScreen origin: CGPoint) -> Ruler? {
        model?.pageRuler(zoom: Double(zoom), pageOriginOnScreen: Pt(x: Double(origin.x), y: Double(origin.y)), page: page)
    }

    /// The edge a stroke starting at `point` follows, or nil for a normal stroke. The stroke keeps
    /// this page ruler until `endLock`.
    func beginLock(_ ruler: Ruler, point: CGPoint, zoom: CGFloat, onBodyLocks: Bool) -> Int? {
        let side = rulerStrokeSide(ruler, Double(point.x), Double(point.y), zoom: Double(zoom), onBodyLocks: onBodyLocks)
        guard let side else { return nil }
        lock = ruler
        lockZoom = Double(zoom)
        return side
    }

    /// A locked stroke is two points, from the start along the edge to the pen, offset by half the width.
    func lockedEnds(start: CGPoint, current: CGPoint, side: Int, width: Double) -> (Pt, Pt)? {
        guard let lock else { return nil }
        let s0 = toLocal(lock, start.x, start.y).s
        var s1 = toLocal(lock, current.x, current.y).s
        s1 = max(-lock.length * 0.5, min(lock.length * 1.5, s1))
        let a = edgePoint(lock, s0, side, width)
        let b = edgePoint(lock, s1, side, width)
        view.label = RulerLabel(text: formatCm(s1 - s0), s: max(0, min(lock.length, s1)) * lockZoom)
        return (a, b)
    }

    func endLock() {
        lock = nil
        view.label = nil
    }

    func park(key: String) {
        guard let model, !key.isEmpty else { return }
        Self.parked[key] = (model, viewSize)
    }

    func restore(key: String) {
        guard !key.isEmpty, let saved = Self.parked.removeValue(forKey: key) else { return }
        model = saved.ruler
        viewSize = saved.size
        view.show(saved.ruler)
    }
}
