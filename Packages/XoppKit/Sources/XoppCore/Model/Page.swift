public final class Page {
    public var width: Double
    public var height: Double
    public var background: Background
    public var layers: [Layer]
    public let node: XmlElement
    /// Missing means the top layer, which is what a freshly loaded page selects.
    public var activeLayer: Int?
    /// Bumped on every applied or reverted edit. Tile caches key off this.
    public var revision: Int

    public init(
        width: Double,
        height: Double,
        background: Background,
        layers: [Layer],
        node: XmlElement,
        activeLayer: Int? = nil,
        revision: Int = 0
    ) {
        self.width = width
        self.height = height
        self.background = background
        self.layers = layers
        self.node = node
        self.activeLayer = activeLayer
        self.revision = revision
    }
}
