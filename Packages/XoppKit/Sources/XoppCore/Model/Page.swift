public protocol PageContentLoader: AnyObject {
    /// Called at most once per page, on the main thread, the first time the page's `layers` or `node`
    /// children/attributes are needed. Returns the page's layers (each with its node), or throws to
    /// mark the page damaged. Must not touch `page.layers` or `page.node`.
    func loadLayers(for page: Page) throws -> [Layer]
}

/// Lets a lazy page's node reach its page without keeping it alive.
private final class PageOwner {
    weak var page: Page?
}

public final class Page {
    /// Lowercase UUID, kept for the page's whole life. Not written to `.xopp`.
    public var id: String
    public private(set) var width: Double
    public private(set) var height: Double
    public private(set) var background: Background
    private var storedLayers: [Layer]
    /// Loads a lazy page on first use.
    public var layers: [Layer] {
        get {
            load()
            return storedLayers
        }
        set {
            load()
            storedLayers = newValue
        }
        _modify {
            load()
            yield &storedLayers
        }
    }
    /// A lazy page's node is deferred: reading its attributes or children loads the page.
    public let node: XmlElement
    /// True for every eager page, and for a lazy page once loaded.
    public private(set) var isLoaded: Bool
    /// Set when the loader threw; the page then has no layers.
    public private(set) var damage: String?
    private var loader: PageContentLoader?
    private let lazyBackgroundNode: XmlElement?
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
        revision: Int = 0,
        id: String = newPageId()
    ) {
        self.id = id
        self.width = width
        self.height = height
        self.background = background
        self.storedLayers = layers
        self.node = node
        self.activeLayer = activeLayer
        self.revision = revision
        self.isLoaded = true
        self.lazyBackgroundNode = nil
    }

    /// Lazy page: nothing is loaded until needed. `backgroundNode` is the page's `<background>` element.
    public init(
        lazyId id: String,
        width: Double,
        height: Double,
        background: Background,
        backgroundNode: XmlElement,
        loader: PageContentLoader
    ) {
        self.id = id
        self.width = width
        self.height = height
        self.background = background
        self.storedLayers = []
        self.revision = 0
        self.isLoaded = false
        self.loader = loader
        self.lazyBackgroundNode = backgroundNode
        // `width` and `height` are the ones the page was made with: a whiteboard that grows while
        // still unloaded must not change what the node says.
        let owner = PageOwner()
        self.node = XmlElement(name: "page", deferred: {
            let layers = owner.page?.loadContent() ?? []
            return (
                attrs: [
                    XmlAttr(name: "width", value: formatCreateNumber(width)),
                    XmlAttr(name: "height", value: formatCreateNumber(height)),
                ],
                children: [.element(backgroundNode)] + layers.map { .element($0.node) }
            )
        })
        owner.page = self
    }

    /// Loads now if it is not loaded yet (same as touching `layers`).
    public func load() {
        guard !isLoaded else { return }
        _ = node.children
    }

    /// The node's fill. Not an edit: `revision` and `activeLayer` stay.
    private func loadContent() -> [Layer] {
        guard let loader else { return storedLayers }
        self.loader = nil
        do {
            storedLayers = try loader.loadLayers(for: self)
        } catch {
            damage = String(describing: error)
            storedLayers = []
        }
        isLoaded = true
        return storedLayers
    }

    /// The page's `<background>` element. A lazy page answers without loading.
    public var backgroundElement: XmlElement {
        existingBackgroundElement ?? XmlElement(name: "background")
    }

    /// Nil for an eager page whose node has no `<background>` child.
    var existingBackgroundElement: XmlElement? {
        if let lazyBackgroundNode { return lazyBackgroundNode }
        return node.children.lazy.compactMap(\.element).first { $0.name == "background" }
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
