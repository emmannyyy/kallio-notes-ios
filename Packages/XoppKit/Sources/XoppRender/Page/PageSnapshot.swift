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

    /// The same page with `indexes` left out of one layer, so a drag can paint the tiles once without the selection.
    public init(page: Page, omitting layerIndex: Int, indexes: Set<Int>) {
        width = page.width
        height = page.height
        background = page.background
        revision = page.revision
        layers = page.layers.enumerated().compactMap { index, layer in
            guard layer.visible else { return nil }
            guard index == layerIndex else { return layer.elements }
            return layer.elements.enumerated().compactMap { offset, element in
                indexes.contains(offset) ? nil : element
            }
        }
    }

    /// A page-sized snapshot of exactly these layers. The sprite uses one layer and no paper.
    public init(width: Double, height: Double, background: Background, revision: Int, layers: [[Element]]) {
        self.width = width
        self.height = height
        self.background = background
        self.revision = revision
        self.layers = layers
    }
}
