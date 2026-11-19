public final class Layer {
    public var name: String?
    public var elements: [Element]
    public let node: XmlElement
    /// Runtime only. Xournal++ does not write visibility, so a hidden layer comes back visible.
    public var visible: Bool

    public init(name: String?, elements: [Element], node: XmlElement, visible: Bool = true) {
        self.name = name
        self.elements = elements
        self.node = node
        self.visible = visible
    }
}
