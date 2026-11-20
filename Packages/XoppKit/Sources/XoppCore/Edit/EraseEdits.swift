import Foundation

/// `stroke` deletes a whole stroke. `standard` splits it and keeps the pieces.
public enum EraserMode: String, Sendable {
    case stroke
    case standard
}

/// Apply one eraser sample. Newly split pieces are not hit again until the next sample.
/// Each hit bumps the page revision and the document generation, the same as `applyEdit`.
public func eraseAt(
    _ document: XoppDocument,
    pageIndex: Int,
    _ x: Double,
    _ y: Double,
    _ halfSize: Double,
    _ mode: EraserMode,
    preferredLayer: Int? = nil,
    onlyTool: String? = nil
) -> [Edit] {
    guard let page = item(document.pages, pageIndex) else { return [] }
    let (layer, layerIndex) = editingLayer(page, layerIndex: preferredLayer)
    var edits: [Edit] = []
    var positions: [Int]?
    var index = layer.elements.count - 1
    while index >= 0 {
        guard case .stroke(let stroke) = layer.elements[index] else {
            index -= 1
            continue
        }
        if let onlyTool, stroke.tool != onlyTool {
            index -= 1
            continue
        }
        let parts: [Stroke]
        if mode == .stroke {
            if !strokeHitsEraser(stroke, x, y, halfSize) {
                index -= 1
                continue
            }
            parts = []
        } else {
            guard let split = splitStroke(stroke, x, y, halfSize) else {
                index -= 1
                continue
            }
            parts = split
        }
        if positions == nil {
            positions = []
            for (offset, child) in layer.node.children.enumerated() where isContentNode(child) {
                positions!.append(offset)
            }
        }
        guard let at = item(positions ?? [], index),
              let node = layer.node.children[at].element else {
            index -= 1
            continue
        }
        let inserted = parts.map { Piece(model: .stroke($0), node: strokeToNode($0)) }
        let edit = Edit(
            pageIndex: pageIndex,
            layerIndex: layerIndex,
            index: index,
            removed: [Piece(model: .stroke(stroke), node: node)],
            inserted: inserted
        )
        layer.node.children.remove(at: at)
        let insertAt = nextContent(layer.node.children, from: at)
        layer.node.children.insert(contentsOf: inserted.map { .element($0.node) }, at: insertAt)
        layer.elements.replaceSubrange(index...index, with: inserted.map(\.model))
        edits.append(edit)
        page.touch()
        document.bumpGeneration()
        index -= 1
    }
    return edits
}
