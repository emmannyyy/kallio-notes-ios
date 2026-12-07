import Foundation

/// One element and the node that represents it. Undo puts the same pair back.
public struct Piece {
    public var model: Element
    public var node: XmlElement

    public init(model: Element, node: XmlElement) {
        self.model = model
        self.node = node
    }
}

/// One splice of a layer: `removed` elements at `index` were replaced by `inserted`.
public struct Edit {
    public var pageIndex: Int
    public var layerIndex: Int
    public var index: Int
    public var removed: [Piece]
    public var inserted: [Piece]

    public init(pageIndex: Int, layerIndex: Int, index: Int, removed: [Piece], inserted: [Piece]) {
        self.pageIndex = pageIndex
        self.layerIndex = layerIndex
        self.index = index
        self.removed = removed
        self.inserted = inserted
    }
}

public enum EditError: Error, Equatable {
    case missingPage(Int)
    case missingLayer(page: Int, layer: Int)
    case missingElement(Int)
    case emptyInsert
}

public func applyEdit(_ document: XoppDocument, _ edit: Edit) {
    guard let page = item(document.pages, edit.pageIndex),
          let layer = item(page.layers, edit.layerIndex) else { return }
    spliceContent(layer, index: edit.index, removeCount: edit.removed.count, inserted: edit.inserted)
    page.touch()
    document.bumpGeneration()
}

public func revertEdit(_ document: XoppDocument, _ edit: Edit) {
    guard let page = item(document.pages, edit.pageIndex),
          let layer = item(page.layers, edit.layerIndex) else { return }
    spliceContent(layer, index: edit.index, removeCount: edit.inserted.count, inserted: edit.removed)
    page.touch()
    document.bumpGeneration()
}

/// The layer ink edits. An omitted index follows the page's active layer, else the top one
/// (below a "Tape" layer, see `unchosenLayerIndex`). Creates a top layer when the page has none.
public func editingLayer(_ page: Page, layerIndex: Int? = nil) -> (layer: Layer, index: Int) {
    ensureTopLayer(page)
    var index = layerIndex ?? page.activeLayer ?? unchosenLayerIndex(page)
    if index < 0 || index >= page.layers.count { index = unchosenLayerIndex(page) }
    return (page.layers[index], index)
}

public func insertStroke(
    _ document: XoppDocument,
    pageIndex: Int,
    stroke: Stroke,
    preferredLayer: Int? = nil
) throws -> Edit {
    guard let page = item(document.pages, pageIndex) else { throw EditError.missingPage(pageIndex) }
    let (layer, layerIndex) = editingLayer(page, layerIndex: preferredLayer)
    let edit = Edit(
        pageIndex: pageIndex,
        layerIndex: layerIndex,
        index: layer.elements.count,
        removed: [],
        inserted: [Piece(model: .stroke(stroke), node: strokeToNode(stroke))]
    )
    applyEdit(document, edit)
    return edit
}

/// Does not bump `generation`. The ink edit that called this is what marks the file dirty.
private func ensureTopLayer(_ page: Page) {
    guard page.layers.isEmpty else { return }
    let node = XmlElement(name: "layer")
    page.node.children.append(.element(node))
    page.layers.append(Layer(name: nil, elements: [], node: node, visible: true))
    page.touch()
}

/// Replace `removeCount` content nodes at content index `index` by `inserted`.
/// Text such as timestamps between elements keeps its place.
private func spliceContent(_ layer: Layer, index: Int, removeCount: Int, inserted: [Piece]) {
    let nodes = inserted.map { XmlNode.element($0.node) }
    if removeCount == 0 && index == layer.elements.count {
        layer.node.children.append(contentsOf: nodes)
        layer.elements.append(contentsOf: inserted.map(\.model))
        return
    }
    var removeAt: [Int] = []
    var k = 0
    var i = 0
    while i < layer.node.children.count && k < index + removeCount {
        if isContentNode(layer.node.children[i]) {
            if k >= index { removeAt.append(i) }
            k += 1
        }
        i += 1
    }
    for offset in removeAt.reversed() {
        layer.node.children.remove(at: offset)
    }
    let insertAt = nextContent(layer.node.children, from: i - removeAt.count)
    layer.node.children.insert(contentsOf: nodes, at: insertAt)
    layer.elements.replaceSubrange(index..<(index + removeCount), with: inserted.map(\.model))
}

func nextContent(_ children: [XmlNode], from: Int) -> Int {
    var i = from
    while i < children.count && !isContentNode(children[i]) { i += 1 }
    return i
}

func item<T>(_ values: [T], _ index: Int) -> T? {
    guard index >= 0, index < values.count else { return nil }
    return values[index]
}
