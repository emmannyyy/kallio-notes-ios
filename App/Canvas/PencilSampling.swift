import UIKit

/// Pencil force, in the units Safari reports to the web app.
enum PencilSampling {
    /// `force / maximumPossibleForce`, clamped to 0…1. A finger has no pressure.
    static func pressure(of touch: UITouch) -> Double? {
        guard touch.type == .pencil else { return nil }
        let maximum = touch.maximumPossibleForce
        guard maximum > 0 else { return nil }
        let value = Double(touch.force / maximum)
        guard value.isFinite else { return nil }
        return min(1, max(0, value))
    }

    /// The Pencil often sends force as an estimate and corrects it a frame or two later.
    static func expectsForceUpdate(_ touch: UITouch) -> Bool {
        touch.estimatedPropertiesExpectingUpdates.contains(.force)
    }
}
