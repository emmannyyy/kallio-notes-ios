import Foundation

/// New documents, built as nodes (port of `format/create.ts`).
/// `creator` is `xournal-ios` (plan section 4.3). The web app writes `xournal-web`.

public let xoppTitle = "Xournal++ document - see https://xournalpp.github.io/"
public let xoppDeclaration = "<?xml version=\"1.0\" standalone=\"no\"?>"
public let a4Width = 595.275591
public let a4Height = 841.889764
private let a4WidthText = "595.275591"
private let a4HeightText = "841.889764"

/// Paper choices offered when creating a blank notebook.
/// Raw values are the Xournal++ `<background style="…">` values.
public enum BlankPaperStyle: String, CaseIterable, Equatable, Sendable {
    case plain
    case lined
    case graph
    case dotted

    public var label: String {
        switch self {
        case .plain: return "Plain"
        case .lined: return "Lined"
        case .graph: return "Grid"
        case .dotted: return "Dotted"
        }
    }
}

public enum PageOrientation: String, CaseIterable, Equatable, Sendable {
    case portrait
    case landscape

    public var label: String {
        switch self {
        case .portrait: return "Portrait"
        case .landscape: return "Landscape"
        }
    }

    public var a4Size: (width: Double, height: Double) {
        switch self {
        case .portrait: return (a4Width, a4Height)
        case .landscape: return (a4Height, a4Width)
        }
    }

    fileprivate var a4SizeText: (width: String, height: String) {
        switch self {
        case .portrait: return (a4WidthText, a4HeightText)
        case .landscape: return (a4HeightText, a4WidthText)
        }
    }
}

public func encodeBlankPaper(style: BlankPaperStyle, orientation: PageOrientation) -> String {
    "\(style.rawValue):\(orientation.rawValue)"
}

public func storedBlankPaper(
    raw: String?
) -> (style: BlankPaperStyle, orientation: PageOrientation) {
    guard let raw else { return (.lined, .portrait) }
    let parts = raw.split(separator: ":", maxSplits: 1, omittingEmptySubsequences: false)
    guard parts.count == 2 else { return (.lined, .portrait) }
    return storedBlankPaper(style: String(parts[0]), orientation: String(parts[1]))
}

public func storedBlankPaper(
    style rawStyle: String?,
    orientation rawOrientation: String?
) -> (style: BlankPaperStyle, orientation: PageOrientation) {
    let style = rawStyle.flatMap(BlankPaperStyle.init(rawValue:)) ?? .lined
    let orientation = rawOrientation.flatMap(PageOrientation.init(rawValue:)) ?? .portrait
    return (style, orientation)
}

public func blankDocument(
    style: BlankPaperStyle = .lined,
    orientation: PageOrientation = .portrait
) -> XoppDocument {
    let size = orientation.a4Size
    let sizeText = orientation.a4SizeText
    let background = XmlElement(
        name: "background",
        attrs: [
            XmlAttr(name: "type", value: "solid"),
            XmlAttr(name: "color", value: "#ffffffff"),
            XmlAttr(name: "style", value: style.rawValue),
        ]
    )
    let layerNode = XmlElement(name: "layer")
    let pageNode = XmlElement(
        name: "page",
        attrs: [
            XmlAttr(name: "width", value: sizeText.width),
            XmlAttr(name: "height", value: sizeText.height),
        ],
        children: [
            .text(XmlText("\n")),
            .element(background),
            .text(XmlText("\n")),
            .element(layerNode),
            .text(XmlText("\n")),
        ]
    )
    let titleNode = XmlElement(name: "title", children: [.text(XmlText(xoppTitle))])
    let root = XmlElement(
        name: "xournal",
        attrs: [
            XmlAttr(name: "creator", value: "xournal-ios"),
            XmlAttr(name: "fileversion", value: "4"),
        ],
        children: [
            .text(XmlText("\n")),
            .element(titleNode),
            .text(XmlText("\n")),
            .element(pageNode),
            .text(XmlText("\n")),
        ]
    )
    let layer = Layer(name: nil, elements: [], node: layerNode, visible: true)
    let page = Page(
        width: size.width,
        height: size.height,
        background: .solid(color: white, style: style.rawValue, config: ""),
        layers: [layer],
        node: pageNode
    )
    return XoppDocument(
        creator: "xournal-ios",
        fileversion: 4,
        title: xoppTitle,
        pages: [page],
        xml: XmlDocument(declaration: xoppDeclaration, root: root)
    )
}

public func blankLinedDocument() -> XoppDocument {
    blankDocument(style: .lined, orientation: .portrait)
}

/// A new infinite whiteboard (xournal-web#30): one plain white page, marked by its layer
/// name. Desktop Xournal++ opens it as one large page. Matches xournal-web `whiteboardDocument`.
public func whiteboardDocument() -> XoppDocument {
    let w = Whiteboard.startWidth
    let h = Whiteboard.startHeight
    let background = XmlElement(
        name: "background",
        attrs: [
            XmlAttr(name: "type", value: "solid"),
            XmlAttr(name: "color", value: "#ffffffff"),
            XmlAttr(name: "style", value: BlankPaperStyle.plain.rawValue),
        ]
    )
    let layerNode = XmlElement(name: "layer", attrs: [XmlAttr(name: "name", value: Whiteboard.layerName)])
    let pageNode = XmlElement(
        name: "page",
        attrs: [
            XmlAttr(name: "width", value: formatCreateNumber(w)),
            XmlAttr(name: "height", value: formatCreateNumber(h)),
        ],
        children: [
            .text(XmlText("\n")),
            .element(background),
            .text(XmlText("\n")),
            .element(layerNode),
            .text(XmlText("\n")),
        ]
    )
    let titleNode = XmlElement(name: "title", children: [.text(XmlText(xoppTitle))])
    let root = XmlElement(
        name: "xournal",
        attrs: [
            XmlAttr(name: "creator", value: "xournal-ios"),
            XmlAttr(name: "fileversion", value: "4"),
        ],
        children: [
            .text(XmlText("\n")),
            .element(titleNode),
            .text(XmlText("\n")),
            .element(pageNode),
            .text(XmlText("\n")),
        ]
    )
    let layer = Layer(name: Whiteboard.layerName, elements: [], node: layerNode, visible: true)
    let page = Page(
        width: w,
        height: h,
        background: .solid(color: white, style: BlankPaperStyle.plain.rawValue, config: ""),
        layers: [layer],
        node: pageNode
    )
    return XoppDocument(
        creator: "xournal-ios",
        fileversion: 4,
        title: xoppTitle,
        pages: [page],
        xml: XmlDocument(declaration: xoppDeclaration, root: root)
    )
}

/// One PDF-background page per PDF page. `pageno` in the file is 1-based.
public func documentFromPdf(filename: String, pages: [(width: Double, height: Double)]) -> XoppDocument {
    var pageModels: [Page] = []
    var rootChildren: [XmlNode] = [
        .text(XmlText("\n")),
        .element(XmlElement(name: "title", children: [.text(XmlText(xoppTitle))])),
        .text(XmlText("\n")),
    ]
    for (index, size) in pages.enumerated() {
        let width = roundedPageSize(size.width)
        let height = roundedPageSize(size.height)
        let background = XmlElement(
            name: "background",
            attrs: [
                XmlAttr(name: "type", value: "pdf"),
                XmlAttr(name: "domain", value: "absolute"),
                XmlAttr(name: "filename", value: filename),
                XmlAttr(name: "pageno", value: String(index + 1)),
            ]
        )
        let layerNode = XmlElement(name: "layer")
        let pageNode = XmlElement(
            name: "page",
            attrs: [
                XmlAttr(name: "width", value: formatCreateNumber(width)),
                XmlAttr(name: "height", value: formatCreateNumber(height)),
            ],
            children: [
                .text(XmlText("\n")),
                .element(background),
                .text(XmlText("\n")),
                .element(layerNode),
                .text(XmlText("\n")),
            ]
        )
        if index > 0 { rootChildren.append(.text(XmlText("\n"))) }
        rootChildren.append(.element(pageNode))
        let layer = Layer(name: nil, elements: [], node: layerNode, visible: true)
        pageModels.append(
            Page(
                width: width,
                height: height,
                background: .pdf(pageIndex: index, filename: filename, domain: "absolute"),
                layers: [layer],
                node: pageNode
            )
        )
    }
    rootChildren.append(.text(XmlText("\n")))
    let root = XmlElement(
        name: "xournal",
        attrs: [
            XmlAttr(name: "creator", value: "xournal-ios"),
            XmlAttr(name: "fileversion", value: "4"),
        ],
        children: rootChildren
    )
    return XoppDocument(
        creator: "xournal-ios",
        fileversion: 4,
        title: xoppTitle,
        pages: pageModels,
        xml: XmlDocument(declaration: xoppDeclaration, root: root)
    )
}

/// The M1c canvas document: five A4 lined pages, each with a few generated strokes.
/// Strokes live on the model. Their XML is written when the serializer exists (M2b).
public func milestoneLinedDocument(pageCount: Int = 5) -> XoppDocument {
    let count = max(1, pageCount)
    var pageModels: [Page] = []
    var rootChildren: [XmlNode] = [
        .text(XmlText("\n")),
        .element(XmlElement(name: "title", children: [.text(XmlText(xoppTitle))])),
        .text(XmlText("\n")),
    ]
    for index in 0..<count {
        let background = XmlElement(
            name: "background",
            attrs: [
                XmlAttr(name: "type", value: "solid"),
                XmlAttr(name: "color", value: "#ffffffff"),
                XmlAttr(name: "style", value: "lined"),
            ]
        )
        let layerNode = XmlElement(name: "layer")
        let pageNode = XmlElement(
            name: "page",
            attrs: [
                XmlAttr(name: "width", value: "595.275591"),
                XmlAttr(name: "height", value: "841.889764"),
            ],
            children: [
                .text(XmlText("\n")),
                .element(background),
                .text(XmlText("\n")),
                .element(layerNode),
                .text(XmlText("\n")),
            ]
        )
        rootChildren.append(.element(pageNode))
        rootChildren.append(.text(XmlText("\n")))
        let strokes = milestoneStrokes(page: index)
        let layer = Layer(name: nil, elements: strokes.map { .stroke($0) }, node: layerNode, visible: true)
        pageModels.append(
            Page(
                width: a4Width,
                height: a4Height,
                background: .solid(color: white, style: "lined", config: ""),
                layers: [layer],
                node: pageNode
            )
        )
    }
    let root = XmlElement(
        name: "xournal",
        attrs: [
            XmlAttr(name: "creator", value: "xournal-ios"),
            XmlAttr(name: "fileversion", value: "4"),
        ],
        children: rootChildren
    )
    return XoppDocument(
        creator: "xournal-ios",
        fileversion: 4,
        title: xoppTitle,
        pages: pageModels,
        xml: XmlDocument(declaration: xoppDeclaration, root: root)
    )
}

/// Three strokes, shifted down on later pages so each page is visibly its own.
public func milestoneStrokes(page index: Int) -> [Stroke] {
    let shift = Double(index) * 28
    let blue = Rgba(r: 0x33, g: 0x33, b: 0xcc)
    let yellow = Rgba(r: 255, g: 255, b: 0)
    return [
        Stroke(
            tool: "pen",
            color: blue,
            width: 1.41,
            points: [
                StrokePoint(x: 96, y: 140 + shift, z: -1),
                StrokePoint(x: 460, y: 140 + shift, z: -1),
            ]
        ),
        Stroke(
            tool: "pen",
            color: black,
            width: 2.26,
            points: [
                StrokePoint(x: 110, y: 220 + shift, z: -1),
                StrokePoint(x: 190, y: 280 + shift, z: -1),
                StrokePoint(x: 290, y: 210 + shift, z: -1),
                StrokePoint(x: 370, y: 270 + shift, z: -1),
            ]
        ),
        Stroke(
            tool: "highlighter",
            color: yellow,
            width: 8.5,
            points: [
                StrokePoint(x: 120, y: 360 + shift, z: -1),
                StrokePoint(x: 430, y: 360 + shift, z: -1),
            ]
        ),
    ]
}

/// At most 5 decimal places, the way `create.ts` `num` writes a page size.
public func roundedPageSize(_ n: Double) -> Double {
    (n * 100_000).rounded() / 100_000
}

public func formatCreateNumber(_ n: Double) -> String {
    let rounded = roundedPageSize(n)
    var s = String(format: "%.10f", locale: Locale(identifier: "en_US_POSIX"), rounded)
    if s.contains(".") {
        while s.last == "0" { s.removeLast() }
        if s.last == "." { s.removeLast() }
    }
    if s == "-0" || s.isEmpty { return "0" }
    return s
}
