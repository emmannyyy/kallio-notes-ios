import Foundation

/// The Study Tape tool (TLS-02) is gone from the iPad app. Notebooks made with it still hold the
/// strips: ordinary wide strokes in a layer named "Tape". These rules let the normal Select and
/// Eraser tools reach them, without the user knowing about layers.
public let tapeLayerName = "Tape"

/// The layer meant when none is chosen: the top one. A "Tape" layer on top is skipped, so a reopened
/// notebook keeps writing into its notes (under the strips, as when they were made), not into the tape.
public func unchosenLayerIndex(_ page: Page) -> Int {
    var index = page.layers.count - 1
    while index > 0 && page.layers[index].name == tapeLayerName { index -= 1 }
    return max(0, index)
}

/// The topmost visible "Tape" layer that is not already the layer being edited.
public func tapeLayerIndex(_ page: Page) -> Int? {
    guard !page.layers.isEmpty else { return nil }
    let editing = editingLayer(page).index
    return page.layers.indices.reversed().first {
        $0 != editing && page.layers[$0].visible && page.layers[$0].name == tapeLayerName
    }
}

/// The shape a Select drag drew.
public enum SelectionArea {
    case rect(Box)
    case lasso([Pt])
}

/// What a Select drag picks. On the editing layer: what the shape catches, else the element under the
/// point the drag started on. Only when that finds nothing, the same two on the Tape layer.
public func dragSelection(
    _ page: Page,
    pageIndex: Int,
    area: SelectionArea,
    start: Pt,
    slop: Double,
    measure: TextMeasure
) -> Selection? {
    let editing = editingLayer(page).index
    for layerIndex in [editing, tapeLayerIndex(page)].compactMap({ $0 }) {
        let elements = page.layers[layerIndex].elements
        var indexes: [Int]
        switch area {
        case .rect(let rect): indexes = indexesInRect(elements, rect, measure: measure)
        case .lasso(let points): indexes = indexesInLasso(elements, points, measure: measure)
        }
        if indexes.isEmpty {
            let hit = tapTarget(elements, start.x, start.y, measure: measure, slop: slop)
            if hit >= 0 { indexes = [hit] }
        }
        if !indexes.isEmpty {
            return Selection(pageIndex: pageIndex, layerIndex: layerIndex, indexes: indexes)
        }
    }
    return nil
}

/// What a Select tap picks. Tape drawn above the editing layer hides what is under it, so the strip
/// wins there; otherwise the editing layer, then any tape.
public func tapSelection(
    _ page: Page,
    pageIndex: Int,
    at point: Pt,
    slop: Double,
    measure: TextMeasure
) -> Selection? {
    let editing = editingLayer(page).index
    var order = [editing]
    if let tape = tapeLayerIndex(page) {
        order.insert(tape, at: tape > editing ? 0 : 1)
    }
    for layerIndex in order {
        let hit = tapTarget(page.layers[layerIndex].elements, point.x, point.y, measure: measure, slop: slop)
        if hit >= 0 {
            return Selection(pageIndex: pageIndex, layerIndex: layerIndex, indexes: [hit])
        }
    }
    return nil
}

/// Remove, whole, every strip on the Tape layer whose paint the eraser square touches.
/// Empty when there is none (or the Tape layer is the one being edited: `eraseAt` covers that).
public func eraseTapeAt(
    _ document: XoppDocument,
    pageIndex: Int,
    _ x: Double,
    _ y: Double,
    _ halfSize: Double
) -> [Edit] {
    guard let page = item(document.pages, pageIndex), let layerIndex = tapeLayerIndex(page) else { return [] }
    let elements = page.layers[layerIndex].elements
    let hits = elements.indices.filter { index in
        guard case .stroke(let stroke) = elements[index] else { return false }
        return strokeHitsEraser(stroke, x, y, halfSize + stroke.width / 2)
    }
    if hits.isEmpty { return [] }
    let selection = Selection(pageIndex: pageIndex, layerIndex: layerIndex, indexes: hits)
    return (try? deleteSelection(document, selection)) ?? []
}

/// One eraser sample on a page that may hold tape. A strip the eraser touches comes off first, and
/// that sample leaves the hidden notes alone. A drag that started on a strip only ever removes strips.
/// `startedOnTape` is nil before a drag's first sample. "Highlighter only" (`onlyTool`) leaves tape be.
public func eraseSample(
    _ document: XoppDocument,
    pageIndex: Int,
    _ x: Double,
    _ y: Double,
    _ halfSize: Double,
    _ mode: EraserMode,
    onlyTool: String? = nil,
    startedOnTape: inout Bool?
) -> [Edit] {
    let tape = onlyTool == nil ? eraseTapeAt(document, pageIndex: pageIndex, x, y, halfSize) : []
    if startedOnTape == nil { startedOnTape = !tape.isEmpty }
    if !tape.isEmpty || startedOnTape == true { return tape }
    return eraseAt(document, pageIndex: pageIndex, x, y, halfSize, mode, onlyTool: onlyTool)
}
