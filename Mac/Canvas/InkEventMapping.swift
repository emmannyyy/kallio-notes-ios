import AppKit

/// What is touching the page: a tablet's pen tip, its eraser end, or a mouse or trackpad.
enum InkPointer: String {
    case mouse
    case pen
    case eraser
}

/// The phases of one drag, for `InkController.feed`.
enum InkPhase {
    case down
    case move
    case up
}

/// The pure rules that turn `NSEvent` values into ink input. No view state.
enum InkEventMapping {
    /// `.pen` for tablet point events from a pen tip, `.eraser` when the last proximity event said
    /// the eraser end, else `.mouse`. A tablet point with no proximity seen yet is a pen; a puck
    /// (`.cursor`) is a mouse.
    static func pointer(subtype: NSEvent.EventSubtype, proximityDevice: NSEvent.PointingDeviceType?) -> InkPointer {
        guard subtype == .tabletPoint else { return .mouse }
        switch proximityDevice {
        case .eraser: return .eraser
        case .cursor: return .mouse
        default: return .pen
        }
    }

    /// Tablet pressure 0…1 → the pipeline's pressure. Nil for anything but a pen, so a mouse draws
    /// at the pen's width.
    static func pressure(_ raw: Float, pointer: InkPointer) -> Double? {
        guard pointer == .pen, raw.isFinite else { return nil }
        return Double(min(1, max(0, raw)))
    }

    /// `NSEvent.timestamp` (seconds since boot) → `InkSample.time` (milliseconds).
    static func milliseconds(_ timestamp: TimeInterval) -> Double {
        timestamp * 1000
    }
}
