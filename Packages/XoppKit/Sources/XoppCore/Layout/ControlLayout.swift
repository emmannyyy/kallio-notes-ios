import CoreGraphics
import Foundation

/// Rows of controls that must fit whatever width the window gives them.

/// Places items of the given widths left to right, starting a new row when the next one would
/// pass `maxWidth`. An item wider than `maxWidth` gets a row of its own at `maxWidth`.
/// Frames start at (0, 0).
public func wrapRows(widths: [CGFloat], height: CGFloat, maxWidth: CGFloat, spacing: CGFloat, rowSpacing: CGFloat) -> [CGRect] {
    var frames: [CGRect] = []
    var x: CGFloat = 0
    var y: CGFloat = 0
    for raw in widths {
        let width = min(raw, max(0, maxWidth))
        if x > 0, x + width > maxWidth {
            x = 0
            y += height + rowSpacing
        }
        frames.append(CGRect(x: x, y: y, width: width, height: height))
        x += width + spacing
    }
    return frames
}

/// The box that holds every frame, from (0, 0).
public func boundingSize(_ frames: [CGRect]) -> CGSize {
    CGSize(width: frames.map(\.maxX).max() ?? 0, height: frames.map(\.maxY).max() ?? 0)
}

/// Which control a touch at `point` means. A touch on a control is that control. Otherwise a
/// control smaller than `minimum` counts as `minimum` square around its centre, and the nearest
/// such centre wins, so small neighbours split the space between them.
public func touchTarget(at point: CGPoint, frames: [CGRect], minimum: CGFloat = 44) -> Int? {
    if let direct = frames.firstIndex(where: { $0.contains(point) }) { return direct }
    var best: (index: Int, distance: CGFloat)?
    for (index, frame) in frames.enumerated() {
        let grown = frame.insetBy(
            dx: min(0, (frame.width - minimum) / 2),
            dy: min(0, (frame.height - minimum) / 2)
        )
        guard grown.contains(point) else { continue }
        let distance = hypot(point.x - frame.midX, point.y - frame.midY)
        if best == nil || distance < (best?.distance ?? 0) { best = (index, distance) }
    }
    return best?.index
}
