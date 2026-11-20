import Foundation

/// Port of the rest of `edit/document.ts`: content indexes that skip `<timestamp>`,
/// `insertElements`, and `replaceElement`. `eraseAt` is in `EraseEdits.swift`.

func contentChildIndex(_ layer: Layer, _ index: Int) -> Int {
    var k = 0
    for (offset, child) in layer.node.children.enumerated() {
        if !isContentNode(child) { continue }
        if k == index { return offset }
        k += 1
    }
    return -1
}

func contentNode(_ layer: Layer, _ index: Int) throws -> XmlElement {
    let at = contentChildIndex(layer, index)
    guard at >= 0, let element = layer.node.children[at].element else {
        throw EditError.missingElement(index)
    }
    return element
}

private func pieces(_ elements: [Element]) -> [Piece] {
    elements.map { Piece(model: $0, node: elementToNode($0)) }
}

public func insertElements(
    _ document: XoppDocument,
    pageIndex: Int,
    elements: [Element],
    preferredLayer: Int? = nil
) throws -> Edit {
    guard let page = item(document.pages, pageIndex) else { throw EditError.missingPage(pageIndex) }
    if elements.isEmpty { throw EditError.emptyInsert }
    let (layer, layerIndex) = editingLayer(page, layerIndex: preferredLayer)
    let edit = Edit(
        pageIndex: pageIndex,
        layerIndex: layerIndex,
        index: layer.elements.count,
        removed: [],
        inserted: pieces(elements)
    )
    applyEdit(document, edit)
    return edit
}

/// One content index and the element that replaces it. `next` nil removes it.
public struct ElementReplacement {
    public var index: Int
    public var next: Element?

    public init(index: Int, next: Element?) {
        self.index = index
        self.next = next
    }
}

/// Replace several elements on one layer. Content positions are built once, then applied
/// high index first, so each returned edit matches a single `replaceElement`.
public func replaceElements(
    _ document: XoppDocument,
    pageIndex: Int,
    layerIndex: Int,
    replacements: [ElementReplacement]
) throws -> [Edit] {
    guard let page = item(document.pages, pageIndex),
          let layer = item(page.layers, layerIndex) else {
        throw EditError.missingLayer(page: pageIndex, layer: layerIndex)
    }
    var seen = Set<Int>()
    var unique: [ElementReplacement] = []
    for item in replacements where seen.insert(item.index).inserted {
        unique.append(item)
    }
    unique.sort { $0.index > $1.index }
    if unique.isEmpty { return [] }
    var positions: [Int] = []
    for (offset, child) in layer.node.children.enumerated() where isContentNode(child) {
        positions.append(offset)
    }
    var edits: [Edit] = []
    for replacement in unique {
        let index = replacement.index
        guard let current = item(layer.elements, index),
              let at = item(positions, index),
              let node = layer.node.children[at].element else { continue }
        let inserted = replacement.next.map { [Piece(model: $0, node: elementToNode($0))] } ?? []
        let edit = Edit(
            pageIndex: pageIndex,
            layerIndex: layerIndex,
            index: index,
            removed: [Piece(model: current, node: node)],
            inserted: inserted
        )
        layer.node.children.remove(at: at)
        let insertAt = nextContent(layer.node.children, from: at)
        layer.node.children.insert(contentsOf: inserted.map { XmlNode.element($0.node) }, at: insertAt)
        layer.elements.replaceSubrange(index...index, with: inserted.map(\.model))
        page.touch()
        document.bumpGeneration()
        edits.append(edit)
    }
    return edits
}

/// Replace one element, or remove it when `next` is nil.
public func replaceElement(
    _ document: XoppDocument,
    pageIndex: Int,
    layerIndex: Int,
    index: Int,
    next: Element?
) throws -> Edit {
    guard let page = item(document.pages, pageIndex),
          let layer = item(page.layers, layerIndex) else {
        throw EditError.missingLayer(page: pageIndex, layer: layerIndex)
    }
    guard let current = item(layer.elements, index) else {
        throw EditError.missingElement(index)
    }
    let node = try contentNode(layer, index)
    let edit = Edit(
        pageIndex: pageIndex,
        layerIndex: layerIndex,
        index: index,
        removed: [Piece(model: current, node: node)],
        inserted: next.map { pieces([$0]) } ?? []
    )
    applyEdit(document, edit)
    return edit
}
