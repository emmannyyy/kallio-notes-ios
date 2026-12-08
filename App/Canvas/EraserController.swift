import KallioEditor
import UIKit
import XoppCore

/// Eraser drag: one history step, a ring at the nib, and a re-render of only the tiles the ink occupied.
/// Samples apply immediately. The history push waits until the pen lifts, so one undo restores the drag.
final class EraserController {
    var mode: EraserMode = .stroke
    /// ERS-04: only highlighter strokes are erased; pen ink under them stays.
    var highlighterOnly = false
    static let highlighterOnlyKey = "xournal-eraser-highlighter-only"
    /// Page points. This is the half-size `eraseAt` takes, and the ring's radius, matching the web.
    var width: Double = 8.5
    private(set) var isActive = false

    var document: (() -> XoppDocument?)?
    /// `(page, strokes that changed, revision the tiles showed before this drag's pending hits)`.
    var repaint: ((Int, [Stroke], Int) -> Void)?
    var push: (([Edit]) -> Void)?

    private let halo = CAShapeLayer()
    private let ring = CAShapeLayer()
    private var gesture: [Edit] = []
    /// Whether this drag's first sample landed on a tape strip (see `eraseSample`).
    private var startedOnTape: Bool?
    private var dirty: [Stroke] = []
    private var pageIndex = 0
    private var fromRevision = 0
    private var anchorZoom: CGFloat = 1
    private var flushScheduled = false

    func attach(to view: UIView) {
        for layer in [halo, ring] {
            layer.fillColor = nil
            layer.actions = NoAnimation.actions
            layer.isHidden = true
            view.layer.addSublayer(layer)
        }
        halo.strokeColor = UIColor(white: 1, alpha: 0.85).cgColor
        halo.lineWidth = 3
        ring.strokeColor = UIColor(white: 0.12, alpha: 0.85).cgColor
        ring.lineWidth = 1.25
    }

    func begin(pageIndex: Int, pagePoint: CGPoint, screenPoint: CGPoint, anchor: StrokeAnchor) {
        guard let document = document?(), document.pages.indices.contains(pageIndex) else { return }
        isActive = true
        gesture = []
        dirty = []
        startedOnTape = nil
        flushScheduled = false
        self.pageIndex = pageIndex
        fromRevision = document.pages[pageIndex].revision
        anchorZoom = anchor.zoom
        sample(pagePoint, document: document)
        showRing(at: screenPoint, zoom: anchor.zoom)
        scheduleFlush()
    }

    func move(pagePoints: [CGPoint], screenPoint: CGPoint) {
        guard isActive, let document = document?() else { return }
        for point in pagePoints {
            sample(point, document: document)
        }
        showRing(at: screenPoint, zoom: anchorZoom)
        scheduleFlush()
    }

    func end() {
        guard isActive else { return }
        isActive = false
        flushNow()
        let edits = gesture
        gesture = []
        hideRing()
        if !edits.isEmpty {
            push?(edits)
        }
    }

    /// The gesture was cancelled. Put the ink back and do not push a history step.
    func cancel() {
        let edits = gesture
        let page = pageIndex
        let strokes = dirty
        isActive = false
        gesture = []
        dirty = []
        flushScheduled = false
        hideRing()
        guard let document = document?(), !edits.isEmpty else { return }
        for edit in edits.reversed() {
            revertEdit(document, edit)
        }
        if !strokes.isEmpty {
            repaint?(page, strokes, fromRevision)
        }
    }

    /// Pencil hover while the eraser is the current tool and no drag is down.
    func hover(at screenPoint: CGPoint?, zoom: CGFloat) {
        guard !isActive else { return }
        guard let screenPoint else {
            hideRing()
            return
        }
        showRing(at: screenPoint, zoom: zoom)
    }

    func hideRing() {
        halo.isHidden = true
        ring.isHidden = true
    }

    /// Whole-stroke unless the saved value is `standard`. UI tests ignore the saved value unless they ask to keep prefs.
    static func storedMode(arguments: [String] = LaunchArgs.current) -> EraserMode {
        let keep = arguments.contains("-xwKeepPrefs")
        let uiTest = arguments.contains("-xwUITest")
        var mode: EraserMode = .stroke
        if !uiTest || keep, UserDefaults.standard.string(forKey: PrefKeys.eraserMode) == "standard" {
            mode = .standard
        }
        guard let index = arguments.firstIndex(of: "-xwEraserMode"),
              arguments.index(after: index) < arguments.endIndex else { return mode }
        switch arguments[arguments.index(after: index)] {
        case "standard": return .standard
        case "stroke": return .stroke
        default: return mode
        }
    }

    /// Off unless saved on. UI tests ignore the saved value unless they ask to keep prefs.
    static func storedHighlighterOnly(arguments: [String] = LaunchArgs.current) -> Bool {
        let keep = arguments.contains("-xwKeepPrefs")
        if arguments.contains("-xwUITest"), !keep { return false }
        return UserDefaults.standard.bool(forKey: highlighterOnlyKey)
    }

    private func sample(_ point: CGPoint, document: XoppDocument) {
        let edits = eraseSample(
            document, pageIndex: pageIndex, point.x, point.y, width, mode,
            onlyTool: highlighterOnly ? DrawingTool.highlighter.rawValue : nil,
            startedOnTape: &startedOnTape
        )
        guard !edits.isEmpty else { return }
        gesture.append(contentsOf: edits)
        for edit in edits {
            for piece in edit.removed + edit.inserted {
                if let stroke = piece.model.stroke {
                    dirty.append(stroke)
                }
            }
        }
    }

    /// One paint per turn, the same idea as the web's animation frame. A replay that
    /// never returns to the run loop flushes once, in `end`.
    private func scheduleFlush() {
        guard !flushScheduled else { return }
        flushScheduled = true
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            self.flushScheduled = false
            guard self.isActive else { return }
            self.flushNow()
        }
    }

    private func flushNow() {
        let strokes = dirty
        dirty = []
        guard !strokes.isEmpty else { return }
        let from = fromRevision
        repaint?(pageIndex, strokes, from)
        if let document = document?(), document.pages.indices.contains(pageIndex) {
            fromRevision = document.pages[pageIndex].revision
        }
    }

    private func showRing(at point: CGPoint, zoom: CGFloat) {
        let radius = max(CGFloat(width) * max(zoom, 0.15), 1)
        let rect = CGRect(x: point.x - radius, y: point.y - radius, width: radius * 2, height: radius * 2)
        let path = UIBezierPath(ovalIn: rect).cgPath
        halo.path = path
        ring.path = path
        halo.isHidden = false
        ring.isHidden = false
    }
}
