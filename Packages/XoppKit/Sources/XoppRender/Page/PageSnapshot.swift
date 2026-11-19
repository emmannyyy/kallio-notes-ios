import XoppCore

/// What a background render is allowed to see. Built on the main thread from a live `Page`.
/// `Page` and `Layer` are mutable and not `Sendable`; this value is the copy the raster queue holds.
/// `layers` is the visible layers, bottom to top. The element arrays are copied (the classes are shared).
/// Strokes are immutable once committed. The queue must not mutate anything it finds here.
public struct PageSnapshot: @unchecked Sendable {
    public let width: Double
    public let height: Double
    public let background: Background
    public let revision: Int
    public let layers: [[Element]]

    public init(page: Page) {
        width = page.width
        height = page.height
        background = page.background
        revision = page.revision
        layers = page.layers.compactMap { layer in
            layer.visible ? layer.elements : nil
        }
    }
}
