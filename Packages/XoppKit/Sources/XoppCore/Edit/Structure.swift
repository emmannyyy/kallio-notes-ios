import Foundation

/// Xournal++ reads `filename` and `domain` from the first PDF background only.
/// After a page is deleted or moved, the new first PDF page may never have had them.
/// Copy them onto that page and bump its revision, so the next save writes the new node.
public func carryPdfFilename(_ document: XoppDocument, previous: [Page] = []) {
    guard let first = document.pages.first(where: isPdfPage) else { return }
    guard case .pdf(_, let filename, _) = first.background else { return }
    if let filename, !filename.isEmpty { return }
    var source: (filename: String, domain: String?)?
    for page in previous + document.pages {
        guard case .pdf(_, let name, let domain) = page.background, let name, !name.isEmpty else { continue }
        source = (name, domain)
        break
    }
    guard let source else { return }
    guard let node = first.existingBackgroundElement else { return }
    var attrs = node.attrs.filter { $0.name != "domain" && $0.name != "filename" }
    let typeIndex = attrs.firstIndex { $0.name == "type" } ?? -1
    let at = min(attrs.count, max(0, typeIndex + 1))
    var added: [XmlAttr] = []
    if let domain = source.domain, !domain.isEmpty {
        added.append(XmlAttr(name: "domain", value: domain))
    }
    added.append(XmlAttr(name: "filename", value: source.filename))
    attrs.insert(contentsOf: added, at: at)
    node.attrs = attrs
    if case .pdf(let pageIndex, _, _) = first.background {
        first.setBackground(.pdf(pageIndex: pageIndex, filename: source.filename, domain: source.domain))
    }
}

private func isPdfPage(_ page: Page) -> Bool {
    if case .pdf = page.background { return true }
    return false
}

/// One undoable page or layer change. The change is already applied.
private final class ClosureStep: StructureStep {
    let undoBody: (XoppDocument) -> Void
    let redoBody: (XoppDocument) -> Void

    init(undo: @escaping (XoppDocument) -> Void, redo: @escaping (XoppDocument) -> Void) {
        undoBody = undo
        redoBody = redo
    }

    func undo(_ document: XoppDocument) { undoBody(document) }
    func redo(_ document: XoppDocument) { redoBody(document) }
}

private func step(
    _ undo: @escaping (XoppDocument) -> Void,
    _ redo: @escaping (XoppDocument) -> Void
) -> StructureStep {
    ClosureStep(undo: undo, redo: redo)
}

public enum StructureError: Error, Equatable {
    case missingPage(Int)
}

public enum LayerPlacement: String, Sendable {
    case above
    case below
}

private func childPositions(_ parent: XmlElement, _ name: String) -> [Int] {
    parent.children.enumerated().compactMap { offset, child in
        child.element?.name == name ? offset : nil
    }
}

private func spliceNamed(
    _ parent: XmlElement,
    _ name: String,
    _ index: Int,
    _ removeCount: Int,
    _ nodes: [XmlNode]
) {
    let positions = childPositions(parent, name)
    let end = min(positions.count, index + removeCount)
    let removeAt = index < end ? Array(positions[index..<end]) : []
    for offset in removeAt.reversed() {
        parent.children.remove(at: offset)
    }
    let after = childPositions(parent, name)
    let insertAt = index < after.count ? after[index] : parent.children.count
    parent.children.insert(contentsOf: nodes, at: insertAt)
}

private func mustPage(_ document: XoppDocument, _ pageIndex: Int) throws -> Page {
    guard let page = item(document.pages, pageIndex) else { throw StructureError.missingPage(pageIndex) }
    return page
}

private func blankLayer() -> Layer {
    let node = XmlElement(name: "layer")
    return Layer(name: nil, elements: [], node: node, visible: true)
}

private func spliceLayers(_ page: Page, _ index: Int, _ removeCount: Int, _ inserted: [Layer]) {
    page.layers.replaceSubrange(index..<(index + removeCount), with: inserted)
    spliceNamed(page.node, "layer", index, removeCount, inserted.map { .element($0.node) })
    page.touch()
}

private func clampActive(_ page: Page, _ index: Int) {
    if page.layers.isEmpty {
        page.activeLayer = 0
        return
    }
    page.activeLayer = max(0, min(index, page.layers.count - 1))
}

/// The page's layer called `name`, or a new one on top. Not an undo step.
/// This changes the tree without bumping `generation`. An ink edit always follows,
/// and that edit is what marks the document dirty.
public func namedLayer(_ page: Page, _ name: String) -> Int {
    if let found = page.layers.firstIndex(where: { $0.name == name }) { return found }
    if page.layers.isEmpty { spliceLayers(page, 0, 0, [blankLayer()]) }
    if page.activeLayer == nil { page.activeLayer = page.layers.count - 1 }
    let layer = blankLayer()
    spliceLayers(page, page.layers.count, 0, [layer])
    writeLayerName(layer, name)
    page.touch()
    return page.layers.count - 1
}

/// Desktop Xournal++ writes a layer `name` only when the layer has one.
public func writeLayerName(_ layer: Layer, _ name: String?) {
    let trimmed = name?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
    layer.name = trimmed.isEmpty ? nil : trimmed
    var attrs = layer.node.attrs.filter { $0.name != "name" }
    if let name = layer.name {
        attrs.insert(XmlAttr(name: "name", value: name), at: 0)
    }
    layer.node.attrs = attrs
}

public func addLayer(
    _ document: XoppDocument,
    pageIndex: Int,
    placement: LayerPlacement
) throws -> StructureStep {
    let page = try mustPage(document, pageIndex)
    if page.layers.isEmpty {
        let created = blankLayer()
        spliceLayers(page, 0, 0, [created])
        page.activeLayer = 0
        return step({ _ in
            spliceLayers(page, 0, 1, [])
        }, { _ in
            spliceLayers(page, 0, 0, [created])
            page.activeLayer = 0
        })
    }
    let current = page.activeLayer ?? unchosenLayerIndex(page)
    let index = placement == .below ? current : current + 1
    let layer = blankLayer()
    spliceLayers(page, index, 0, [layer])
    page.activeLayer = index
    return step({ _ in
        spliceLayers(page, index, 1, [])
        clampActive(page, current)
    }, { _ in
        spliceLayers(page, index, 0, [layer])
        page.activeLayer = index
    })
}

public func deleteLayer(_ document: XoppDocument, pageIndex: Int, _ layerIndex: Int) throws -> StructureStep? {
    let page = try mustPage(document, pageIndex)
    guard let removed = item(page.layers, layerIndex) else { return nil }
    let placeholder = page.layers.count == 1 ? blankLayer() : nil
    if let placeholder {
        spliceLayers(page, 0, 1, [placeholder])
    } else {
        spliceLayers(page, layerIndex, 1, [])
    }
    page.activeLayer = page.layers.count - 1
    return step({ _ in
        if placeholder != nil {
            spliceLayers(page, 0, 1, [removed])
        } else {
            spliceLayers(page, layerIndex, 0, [removed])
        }
        page.activeLayer = layerIndex
    }, { _ in
        if let placeholder {
            spliceLayers(page, 0, 1, [placeholder])
        } else {
            spliceLayers(page, layerIndex, 1, [])
        }
        page.activeLayer = page.layers.count - 1
    })
}

public func moveLayer(_ document: XoppDocument, pageIndex: Int, from: Int, to: Int) throws -> StructureStep? {
    let page = try mustPage(document, pageIndex)
    if from == to || from < 0 || to < 0 || from >= page.layers.count || to >= page.layers.count { return nil }
    let layer = page.layers[from]
    spliceLayers(page, from, 1, [])
    spliceLayers(page, to, 0, [layer])
    page.activeLayer = to
    return step({ _ in
        spliceLayers(page, to, 1, [])
        spliceLayers(page, from, 0, [layer])
        page.activeLayer = from
    }, { _ in
        spliceLayers(page, from, 1, [])
        spliceLayers(page, to, 0, [layer])
        page.activeLayer = to
    })
}

public func renameLayer(
    _ document: XoppDocument,
    pageIndex: Int,
    _ layerIndex: Int,
    _ name: String
) throws -> StructureStep? {
    let page = try mustPage(document, pageIndex)
    guard let layer = item(page.layers, layerIndex) else { return nil }
    let previousName = layer.name
    let previousAttrs = layer.node.attrs
    writeLayerName(layer, name)
    page.touch()
    return step({ _ in
        layer.name = previousName
        layer.node.attrs = previousAttrs
        page.touch()
    }, { _ in
        writeLayerName(layer, name)
        page.touch()
    })
}

private func splicePages(_ document: XoppDocument, _ index: Int, _ removeCount: Int, _ inserted: [Page]) {
    let before = document.pages
    document.pages.replaceSubrange(index..<(index + removeCount), with: inserted)
    document.bumpStructure()
    spliceNamed(document.xml.root, "page", index, removeCount, inserted.map { .element($0.node) })
    for page in inserted { page.touch() }
    carryPdfFilename(document, previous: before)
}

/// Hide or show a layer. Touches the page so tiles keyed by revision drop the old ink.
/// Visibility is not saved, so this does not bump `generation`.
public func setLayerVisible(_ page: Page, _ index: Int, _ visible: Bool) {
    guard let layer = item(page.layers, index), layer.visible != visible else { return }
    layer.visible = visible
    page.touch()
}

private func backgroundForInsert(_ source: Page) -> XmlElement {
    if case .pdf = source.background {
        return linedWhiteBackground()
    }
    guard let existing = source.existingBackgroundElement else { return linedWhiteBackground() }
    return cloneElement(existing)
}

private func linedWhiteBackground() -> XmlElement {
    XmlElement(
        name: "background",
        attrs: [
            XmlAttr(name: "type", value: "solid"),
            XmlAttr(name: "color", value: formatXoppColor(white, alpha: 255)),
            XmlAttr(name: "style", value: "lined"),
        ]
    )
}

public func makeInsertedPage(_ source: Page) throws -> Page {
    let node = XmlElement(
        name: "page",
        attrs: [
            XmlAttr(name: "width", value: formatCreateNumber(source.width)),
            XmlAttr(name: "height", value: formatCreateNumber(source.height)),
        ],
        children: [
            .element(backgroundForInsert(source)),
            .element(XmlElement(name: "layer")),
        ]
    )
    let page = try parsePage(node)
    page.activeLayer = 0
    return page
}

public func duplicatePageModel(_ source: Page) throws -> Page {
    let copy = try parsePage(cloneElement(source.node))
    for layer in copy.layers { layer.visible = true }
    let active = source.activeLayer ?? unchosenLayerIndex(copy)
    let last = max(0, copy.layers.count - 1)
    copy.activeLayer = max(0, min(active, last))
    return copy
}

public func insertPage(_ document: XoppDocument, _ index: Int, _ page: Page) -> StructureStep {
    let at = max(0, min(index, document.pages.count))
    splicePages(document, at, 0, [page])
    return step({ doc in
        splicePages(doc, at, 1, [])
    }, { doc in
        splicePages(doc, at, 0, [page])
    })
}

public func insertBlankPage(_ document: XoppDocument, _ index: Int, like likeIndex: Int) throws -> StructureStep {
    let source = try mustPage(document, likeIndex)
    return insertPage(document, index, try makeInsertedPage(source))
}

public func deletePage(_ document: XoppDocument, _ index: Int) -> StructureStep? {
    if document.pages.count < 2 { return nil }
    guard let removed = item(document.pages, index) else { return nil }
    splicePages(document, index, 1, [])
    return step({ doc in
        splicePages(doc, index, 0, [removed])
    }, { doc in
        splicePages(doc, index, 1, [])
    })
}

public func duplicatePage(_ document: XoppDocument, _ index: Int) throws -> StructureStep {
    let source = try mustPage(document, index)
    return insertPage(document, index + 1, try duplicatePageModel(source))
}

public func movePage(_ document: XoppDocument, from: Int, to: Int) -> StructureStep? {
    if from == to || from < 0 || to < 0 || from >= document.pages.count || to >= document.pages.count {
        return nil
    }
    let page = document.pages[from]
    splicePages(document, from, 1, [])
    splicePages(document, to, 0, [page])
    return step({ doc in
        splicePages(doc, to, 1, [])
        splicePages(doc, from, 0, [page])
    }, { doc in
        splicePages(doc, from, 1, [])
        splicePages(doc, to, 0, [page])
    })
}

/// Where a block of pages starts after `movePages`.
public struct PageMove {
    public let step: StructureStep
    public let at: Int
}

/// Solid paper the template picker offers. Xournal++ writes these `style` values.
public let templateStyles = ["plain", "lined", "ruled", "graph", "dotted"]

public let templateColors: [(id: String, label: String, color: Rgba)] = [
    ("white", "White", white),
    ("yellow", "Yellow", Rgba(r: 255, g: 255, b: 128)),
]

/// A new page's paper, or a copy of the page it is added next to.
public enum PageTemplate: Equatable, Sendable {
    case same
    case paper(style: String, color: String)
}

public func templateKey(_ template: PageTemplate) -> String {
    switch template {
    case .same:
        return "same"
    case .paper(let style, let color):
        return "paper:\(style):\(color)"
    }
}

public func storedTemplate(_ raw: String) -> PageTemplate {
    let parts = raw.split(separator: ":").map(String.init)
    if parts.count == 3, parts[0] == "paper",
       templateStyles.contains(parts[1]),
       templateColors.contains(where: { $0.id == parts[2] }) {
        return .paper(style: parts[1], color: parts[2])
    }
    return .same
}

/// Move `indexes` as one block, in their current order, to the gap before `to`
/// (0…count, counted in the current order). One undo step. Nil when nothing moves.
public func movePages(_ document: XoppDocument, _ indexes: [Int], to: Int) -> PageMove? {
    let picked = cleanIndexes(document, indexes)
    if picked.isEmpty { return nil }
    let slot = max(0, min(to, document.pages.count))
    let before = document.pages
    let moving = picked.map { before[$0] }
    let movingIds = Set(moving.map(ObjectIdentifier.init))
    let rest = before.filter { !movingIds.contains(ObjectIdentifier($0)) }
    let at = slot - picked.filter { $0 < slot }.count
    let after = Array(rest.prefix(at)) + moving + Array(rest.dropFirst(at))
    if after.elementsEqual(before, by: { $0 === $1 }) { return nil }
    return PageMove(step: orderStep(document, before, after), at: at)
}

/// Delete several pages as one undo step. At least one page always stays.
public func deletePages(_ document: XoppDocument, _ indexes: [Int]) -> StructureStep? {
    let picked = cleanIndexes(document, indexes)
    if picked.isEmpty || picked.count >= document.pages.count { return nil }
    let before = document.pages
    let gone = Set(picked.map { ObjectIdentifier(before[$0]) })
    let after = before.filter { !gone.contains(ObjectIdentifier($0)) }
    return orderStep(document, before, after)
}

/// Append `pages` after the last page as one undo step (PDF-08). Nil when there are none.
public func appendPages(_ document: XoppDocument, _ pages: [Page]) -> StructureStep? {
    if pages.isEmpty { return nil }
    let before = document.pages
    return orderStep(document, before, before + pages)
}

/// Duplicate several pages, each copy placed just after its page, as one undo step.
public func duplicatePages(_ document: XoppDocument, _ indexes: [Int]) throws -> StructureStep? {
    let picked = Set(cleanIndexes(document, indexes))
    if picked.isEmpty { return nil }
    let before = document.pages
    var after: [Page] = []
    for (index, page) in before.enumerated() {
        after.append(page)
        if picked.contains(index) {
            after.append(try duplicatePageModel(page))
        }
    }
    return orderStep(document, before, after)
}

public func makeTemplatePage(_ source: Page, _ template: PageTemplate) throws -> Page {
    if case .same = template { return try makeInsertedPage(source) }
    guard case .paper(let style, let colorId) = template else { return try makeInsertedPage(source) }
    let page = try makeInsertedPage(source)
    let node = paperNode(style, colorId)
    if let index = page.node.children.firstIndex(where: { $0.element?.name == "background" }) {
        page.node.children[index] = .element(node)
    } else {
        page.node.children.insert(.element(node), at: 0)
    }
    let parsed = try parsePage(page.node)
    parsed.activeLayer = 0
    return parsed
}

/// Page sizes the page paper picker offers, in points (portrait).
public let paperSizes: [(id: String, label: String, width: Double, height: Double)] = [
    ("a4", "A4", 595.27559, 841.88976),
    ("letter", "Letter", 612, 792),
    ("a5", "A5", 419.52756, 595.27559),
]

/// PAG-08: give an existing page new paper (style and colour) and, optionally, a new size, with
/// its ink kept. One undo step. Nil for a PDF or image page, or when nothing changes.
public func changePagePaper(
    _ document: XoppDocument,
    _ index: Int,
    style: String,
    color colorId: String,
    size: (width: Double, height: Double)? = nil
) throws -> StructureStep? {
    let page = try mustPage(document, index)
    guard case .solid(let oldColor, let oldStyle, _) = page.background else { return nil }
    let newColor = templateColors.first { $0.id == colorId }?.color ?? white
    let sizeChanges = size.map { abs($0.width - page.width) > 0.01 || abs($0.height - page.height) > 0.01 } ?? false
    if oldStyle == style, oldColor == newColor, !sizeChanges { return nil }
    let node = cloneElement(page.node)
    if let at = node.children.firstIndex(where: { $0.element?.name == "background" }) {
        node.children[at] = .element(paperNode(style, colorId))
    } else {
        node.children.insert(.element(paperNode(style, colorId)), at: 0)
    }
    if let size, sizeChanges {
        setAttribute(node, "width", formatPageNumber(size.width))
        setAttribute(node, "height", formatPageNumber(size.height))
    }
    let next = try parsePage(node)
    for (layer, old) in zip(next.layers, page.layers) { layer.visible = old.visible }
    carryIdentity(from: page, to: next)
    next.activeLayer = page.activeLayer
    var after = document.pages
    after[index] = next
    return orderStep(document, document.pages, after)
}

/// The same page with new paper: it keeps the page, layer and element ids, matched by position.
/// An image also keeps its `PayloadRef`, so a provided payload is not turned into a base64 copy.
private func carryIdentity(from old: Page, to next: Page) {
    next.id = old.id
    guard next.layers.count == old.layers.count else { return }
    for (layer, before) in zip(next.layers, old.layers) {
        layer.id = before.id
        guard layer.elements.count == before.elements.count else { continue }
        layer.elements = zip(layer.elements, before.elements).map(carryIdentity)
    }
}

private func carryIdentity(_ parsed: Element, from old: Element) -> Element {
    guard let id = old.id else { return parsed }
    if case .image(let box) = parsed, case .image(let before) = old {
        return .image(ImageBox(
            kind: box.kind,
            matrix: box.matrix,
            legacy: box.legacy,
            payload: before.payload,
            latex: box.latex,
            attachment: box.attachment,
            id: id
        ))
    }
    return parsed.withId(id)
}

private func setAttribute(_ element: XmlElement, _ name: String, _ value: String) {
    if let at = element.attrs.firstIndex(where: { $0.name == name }) {
        element.attrs[at].value = value
    } else {
        element.attrs.append(XmlAttr(name: name, value: value))
    }
}

private func formatPageNumber(_ value: Double) -> String {
    let rounded = (value * 100_000).rounded() / 100_000
    return rounded == rounded.rounded() ? String(Int(rounded)) : String(rounded)
}

public func insertTemplatePage(
    _ document: XoppDocument,
    _ index: Int,
    like likeIndex: Int,
    _ template: PageTemplate
) throws -> StructureStep {
    let source = try mustPage(document, likeIndex)
    return insertPage(document, index, try makeTemplatePage(source, template))
}

private func cleanIndexes(_ document: XoppDocument, _ indexes: [Int]) -> [Int] {
    var seen = Set<Int>()
    var result: [Int] = []
    for index in indexes where index >= 0 && index < document.pages.count && seen.insert(index).inserted {
        result.append(index)
    }
    return result.sorted()
}

/// One undo step for a whole new page order. `after` is applied now.
/// `structureGeneration` rises here, and again on undo and redo.
private func orderStep(_ document: XoppDocument, _ before: [Page], _ after: [Page]) -> StructureStep {
    setPageOrder(document, after)
    return step({ doc in
        setPageOrder(doc, before)
    }, { doc in
        setPageOrder(doc, after)
    })
}

private func setPageOrder(_ document: XoppDocument, _ order: [Page]) {
    let before = document.pages
    let root = document.xml.root
    let slots = childPositions(root, "page")
    let nodes = order.map { XmlNode.element($0.node) }
    if slots.count == nodes.count {
        for (index, slot) in slots.enumerated() {
            root.children[slot] = nodes[index]
        }
    } else {
        for slot in slots.reversed() {
            root.children.remove(at: slot)
        }
        let at = slots.first ?? root.children.count
        root.children.insert(contentsOf: nodes, at: at)
    }
    document.pages = order
    document.bumpStructure()
    carryPdfFilename(document, previous: before)
}

private func paperNode(_ style: String, _ colorId: String) -> XmlElement {
    let color = templateColors.first { $0.id == colorId }?.color ?? white
    return XmlElement(
        name: "background",
        attrs: [
            XmlAttr(name: "type", value: "solid"),
            XmlAttr(name: "color", value: formatXoppColor(color, alpha: 255)),
            XmlAttr(name: "style", value: style),
        ]
    )
}

public func insertedBackground(_ page: Page) -> (color: Rgba, style: String, config: String)? {
    if case .solid(let color, let style, let config) = page.background {
        return (color, style, config)
    }
    return nil
}
