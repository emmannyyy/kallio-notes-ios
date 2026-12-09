import AppKit
import KallioEditor

/// A template `KallioIcon` as an `NSImage`, for panel buttons, menu items and badges.
enum KallioIconImage {
    /// `color` nil draws black and returns a template image, which the button then tints. A colour
    /// gives an ordinary image, so the bookmark red stays red in both appearances.
    static func image(_ icon: KallioIcon, side: CGFloat = 15, color: NSColor? = nil) -> NSImage {
        let size = NSSize(width: side, height: side)
        let ink = color ?? .black
        // Flipped, so the y-down icon paths land the right way up.
        let image = NSImage(size: size, flipped: true) { rect in
            let path = NSBezierPath(cgPath: icon.path(in: rect))
            path.lineWidth = KallioIcon.lineWidth(forSide: side)
            path.lineCapStyle = .round
            path.lineJoinStyle = .round
            ink.setStroke()
            path.stroke()
            if let fill = icon.fillPath(in: rect) {
                ink.setFill()
                NSBezierPath(cgPath: fill).fill()
            }
            return true
        }
        image.isTemplate = color == nil
        return image
    }
}
