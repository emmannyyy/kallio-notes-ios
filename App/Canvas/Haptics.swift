import UIKit

/// GES-11: one place for tactile feedback, so every event is counted for UI tests (the simulator cannot
/// feel them). Fires on hold-to-snap, multi-finger undo / redo, a page-sidebar drag-reorder drop and a bookmark ribbon tap.
/// iPads have no Taptic Engine, so the impact generator only plays on devices that have one; on
/// iPadOS 17.5+ the Apple Pencil Pro plays the canvas feedback (`UICanvasFeedbackGenerator`).
/// There is no Settings toggle for haptics (hold-to-snap has never had one); iOS's own system
/// haptics switch still applies.
enum Haptics {
    enum Event: String, CaseIterable {
        case snap
        case undo
        case redo
        case pageReorder
        /// A tap on a page's bookmark ribbon.
        case bookmark
    }

    /// How many times each event fired since launch (UI tests read this from the debug bridge).
    private(set) static var counts: [Event: Int] = [:]

    static var report: [String: Int] {
        Dictionary(uniqueKeysWithValues: Event.allCases.map { ($0.rawValue, counts[$0] ?? 0) })
    }

    /// `view` and `location` (in `view`'s space) place the Pencil Pro feedback; without a view only the impact plays.
    static func fire(_ event: Event, in view: UIView?, at location: CGPoint? = nil) {
        counts[event, default: 0] += 1
        let impact = UIImpactFeedbackGenerator(style: event == .snap || event == .bookmark ? .light : .medium)
        if let view, #available(iOS 17.5, *) {
            let point = location ?? CGPoint(x: view.bounds.midX, y: view.bounds.midY)
            let canvas = UICanvasFeedbackGenerator(view: view)
            switch event {
            case .snap:
                canvas.pathCompleted(at: point)
            case .undo, .redo, .pageReorder, .bookmark:
                canvas.alignmentOccurred(at: point)
            }
            impact.impactOccurred(at: point)
        } else {
            impact.impactOccurred()
        }
    }
}
