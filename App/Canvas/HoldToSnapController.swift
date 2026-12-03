import UIKit
import XoppCore

/// Pen rests 550 ms within 5 screen points and the stroke snaps to a clean shape.
/// The timer is on the common run-loop mode so it fires while the finger is still down.
final class HoldToSnapController {
    static let holdMs = 0.55
    static let slopPx: CGFloat = 5
    static let minPx = 28.0

    var enabled = true
    weak var pipeline: InkInputPipeline?
    var zoom: CGFloat = 1
    var onSnap: (() -> Void)?
    /// Where the snap's feedback plays (GES-11): the wet-ink view, in whose space `hold` is measured.
    weak var feedbackView: UIView?

    private var timer: Timer?
    private var hold: CGPoint?
    private(set) var snapped = false
    private(set) var kind: RecognizedKind?
    private var origin: Pt?

    func reset() {
        timer?.invalidate()
        timer = nil
        hold = nil
        snapped = false
        kind = nil
        origin = nil
    }

    /// Drop a timer that has not fired. A shape that already snapped stays snapped.
    func cancelPending() {
        timer?.invalidate()
        timer = nil
    }

    /// A sample within 5 screen points of the rest point does nothing. Anything further
    /// starts the 550 ms wait again. Pencil move events for pressure alone stay inside the slop.
    func note(screen: CGPoint) {
        guard enabled, !snapped else { return }
        if let hold, hypot(screen.x - hold.x, screen.y - hold.y) <= Self.slopPx { return }
        timer?.invalidate()
        hold = screen
        let timer = Timer(timeInterval: Self.holdMs, repeats: false) { [weak self] _ in
            self?.fire()
        }
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    /// After a snap, only a line keeps following the pen.
    func follow(to point: Pt) {
        guard snapped, kind == .line, let origin else { return }
        let line = snappedLine(origin, point)
        pipeline?.lockToPath([line.0, line.1])
    }

    private func fire() {
        timer = nil
        guard enabled, !snapped, let pipeline else { return }
        let minSize = Self.minPx / max(Double(zoom), 0.0001)
        guard let recognized = recognizeShape(pipeline.recognitionPoints(), minSize),
              recognized.path.count >= 2 else { return }
        snapped = true
        kind = recognized.kind
        origin = recognized.path[0]
        pipeline.lockToPath(recognized.path)
        Haptics.fire(.snap, in: feedbackView, at: hold)
        onSnap?()
    }
}
