public final class Page {
    public private(set) var width: Double
    public private(set) var height: Double
    public private(set) var background: Background
    public var layers: [Layer]
    public let node: XmlElement
    /// Missing means the top layer, which is what a freshly loaded page selects.
    public var activeLayer: Int?
    /// Bumped on every applied or reverted edit, and on any other tree change.
    /// Tile caches and the page-byte cache key off this. Set it only through `touch()`.
    public internal(set) var revision: Int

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

    /// One named bump for a tree change that is not an element edit.
    public func touch() {
        revision += 1
    }

    /// Writes `width` and `height` onto the page node, then bumps `revision` when either changed.
    public func setSize(width: Double, height: Double) {
        let widthValue = roundedPageSize(width)
        let heightValue = roundedPageSize(height)
        let widthText = formatCreateNumber(widthValue)
        let heightText = formatCreateNumber(heightValue)
        let same = self.width == widthValue && self.height == heightValue
            && node.value(forAttribute: "width") == widthText
            && node.value(forAttribute: "height") == heightText
        self.width = widthValue
        self.height = heightValue
        writeAttribute("width", widthText, on: node)
        writeAttribute("height", heightText, on: node)
        if !same { touch() }
    }

    /// Whiteboard only: the open page grows in the model (so the view can pan further) without
    /// touching the file's `width`/`height` or `revision`. Growing is not an edit: tiles stay valid
    /// and nothing is marked unsaved. The node gets the content size at save time
    /// (`writeSavedSize`).
    public func growOpenSize(width: Double, height: Double) {
        self.width = max(self.width, width)
        self.height = max(self.height, height)
    }

    /// Whiteboard only: writes the saved (content) size onto the page node, leaving the open
    /// model size alone. Returns true when the node changed; the caller drops cached page bytes.
    @discardableResult
    public func writeSavedSize(_ size: (width: Double, height: Double)) -> Bool {
        let widthText = formatCreateNumber(roundedPageSize(size.width))
        let heightText = formatCreateNumber(roundedPageSize(size.height))
        let same = node.value(forAttribute: "width") == widthText
            && node.value(forAttribute: "height") == heightText
        if same { return false }
        writeAttribute("width", widthText, on: node)
        writeAttribute("height", heightText, on: node)
        return true
    }

    /// Replaces the model background and bumps `revision` when it changed.
    /// The caller updates the `<background>` node when the file must change with it.
    public func setBackground(_ background: Background) {
        guard self.background != background else { return }
        self.background = background
        touch()
    }
}

func writeAttribute(_ name: String, _ value: String, on element: XmlElement) {
    if let index = element.attrs.firstIndex(where: { $0.name == name }) {
        element.attrs[index].value = value
    } else {
        element.attrs.append(XmlAttr(name: name, value: value))
    }
}
