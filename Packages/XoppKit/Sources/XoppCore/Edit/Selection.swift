import Foundation

/// Selection edits. Port of `edit/selection.ts`.

public struct Selection: Equatable, Sendable {
    public var pageIndex: Int
    public var layerIndex: Int
    public var indexes: [Int]

    public init(pageIndex: Int, layerIndex: Int, indexes: [Int]) {
        self.pageIndex = pageIndex
        self.layerIndex = layerIndex
        self.indexes = indexes
    }
}

/// Each paste of the same clipboard lands a step further down-right.
public let pasteNudge = 12.0

public struct MovedSelection {
    public var edits: [Edit]
    public var selection: Selection?
}

public struct DuplicatedSelection {
    public var edit: Edit
    public var selection: Selection
}

private func layerElement(_ document: XoppDocument, _ selection: Selection, _ index: Int) -> Element? {
    guard let page = item(document.pages, selection.pageIndex),
          let layer = item(page.layers, selection.layerIndex) else { return nil }
    return item(layer.elements, index)
}

public func moveSelection(
    _ document: XoppDocument,
    _ selection: Selection,
    _ dx: Double,
    _ dy: Double
) throws -> [Edit] {
    if dx == 0 && dy == 0 { return [] }
    var edits: [Edit] = []
    for index in selection.indexes.sorted(by: >) {
        guard let element = layerElement(document, selection, index), element.kind != "unknown" else { continue }
        edits.append(try replaceElement(
            document,
            pageIndex: selection.pageIndex,
            layerIndex: selection.layerIndex,
            index: index,
            next: translateElement(element, dx, dy)
        ))
    }
    return edits
}

public func deleteSelection(_ document: XoppDocument, _ selection: Selection) throws -> [Edit] {
    var edits: [Edit] = []
    for index in Set(selection.indexes).sorted(by: >) {
        guard layerElement(document, selection, index) != nil else { continue }
        edits.append(try replaceElement(
            document,
            pageIndex: selection.pageIndex,
            layerIndex: selection.layerIndex,
            index: index,
            next: nil
        ))
    }
    return edits
}

public func recolorSelection(_ document: XoppDocument, _ selection: Selection, _ color: Rgba) throws -> [Edit] {
    var edits: [Edit] = []
    for index in selection.indexes.sorted(by: >) {
        guard let element = layerElement(document, selection, index),
              let next = recolorElement(element, color) else { continue }
        edits.append(try replaceElement(
            document,
            pageIndex: selection.pageIndex,
            layerIndex: selection.layerIndex,
            index: index,
            next: next
        ))
    }
    return edits
}

public func restyleSelection(
    _ document: XoppDocument,
    _ selection: Selection,
    width: Double? = nil,
    textSize: Double? = nil
) throws -> [Edit] {
    var edits: [Edit] = []
    for index in selection.indexes.sorted(by: >) {
        guard let element = layerElement(document, selection, index) else { continue }
        let next: Element?
        if case .stroke = element, let width {
            next = setStrokeWidth(element, width)
        } else if case .text = element, let textSize {
            next = setTextSize(element, textSize)
        } else {
            next = nil
        }
        guard let next else { continue }
        edits.append(try replaceElement(
            document,
            pageIndex: selection.pageIndex,
            layerIndex: selection.layerIndex,
            index: index,
            next: next
        ))
    }
    return edits
}

public func copySelection(_ document: XoppDocument, _ selection: Selection) -> [Element] {
    guard let page = item(document.pages, selection.pageIndex),
          let layer = item(page.layers, selection.layerIndex) else { return [] }
    return selection.indexes.sorted().compactMap { index -> Element? in
        guard let element = item(layer.elements, index), element.kind != "unknown" else { return nil }
        return cloneElement(element)
    }
}

public func pasteClipboard(
    _ document: XoppDocument,
    pageIndex: Int,
    _ clipboard: [Element],
    _ generation: Int,
    layerIndex: Int? = nil
) throws -> Edit {
    let nudge = pasteNudge * Double(max(1, generation))
    let copies = clipboard.map { translateElement(cloneElement($0), nudge, nudge) }
    return try insertElements(document, pageIndex: pageIndex, elements: copies, preferredLayer: layerIndex)
}

public func scaleSelection(
    _ document: XoppDocument,
    _ selection: Selection,
    _ sx: Double,
    _ sy: Double,
    _ ax: Double,
    _ ay: Double,
    options: ScaleOptions = ScaleOptions()
) throws -> [Edit] {
    if abs(sx - 1) < 1e-9 && abs(sy - 1) < 1e-9 { return [] }
    var edits: [Edit] = []
    for index in Set(selection.indexes).sorted(by: >) {
        guard let element = layerElement(document, selection, index),
              let next = scaleElement(element, sx, sy, ax, ay, options: options) else { continue }
        edits.append(try replaceElement(
            document,
            pageIndex: selection.pageIndex,
            layerIndex: selection.layerIndex,
            index: index,
            next: next
        ))
    }
    return edits
}

public func moveSelectionToPage(
    _ document: XoppDocument,
    _ selection: Selection,
    _ pageIndex: Int,
    _ dx: Double,
    _ dy: Double,
    layerIndex: Int? = nil
) throws -> MovedSelection {
    let moved = copySelection(document, selection).map { translateElement($0, dx, dy) }
    guard !moved.isEmpty, item(document.pages, pageIndex) != nil else {
        return MovedSelection(edits: [], selection: nil)
    }
    let layer = document.pages[selection.pageIndex].layers[selection.layerIndex]
    let keep = selection.indexes.filter { index in
        guard let element = item(layer.elements, index) else { return false }
        return element.kind != "unknown"
    }
    var edits = try deleteSelection(
        document,
        Selection(pageIndex: selection.pageIndex, layerIndex: selection.layerIndex, indexes: keep)
    )
    let insert = try insertElements(document, pageIndex: pageIndex, elements: moved, preferredLayer: layerIndex)
    edits.append(insert)
    return MovedSelection(
        edits: edits,
        selection: Selection(
            pageIndex: pageIndex,
            layerIndex: insert.layerIndex,
            indexes: moved.indices.map { insert.index + $0 }
        )
    )
}

public func duplicateSelection(_ document: XoppDocument, _ selection: Selection) throws -> DuplicatedSelection? {
    let items = copySelection(document, selection)
    if items.isEmpty { return nil }
    let edit = try pasteClipboard(document, pageIndex: selection.pageIndex, items, 1, layerIndex: selection.layerIndex)
    return DuplicatedSelection(
        edit: edit,
        selection: Selection(
            pageIndex: selection.pageIndex,
            layerIndex: edit.layerIndex,
            indexes: edit.inserted.indices.map { edit.index + $0 }
        )
    )
}
