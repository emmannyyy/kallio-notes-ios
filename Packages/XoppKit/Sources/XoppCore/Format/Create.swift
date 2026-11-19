import Foundation

/// New documents, built as nodes (port of `format/create.ts`).
/// `creator` is `xournal-ios` (plan section 4.3). The web app writes `xournal-web`.

public let xoppTitle = "Xournal++ document - see https://xournalpp.github.io/"
public let xoppDeclaration = "<?xml version=\"1.0\" standalone=\"no\"?>"
public let a4Width = 595.275591
public let a4Height = 841.889764

public func blankLinedDocument() -> XoppDocument {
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
        width: a4Width,
        height: a4Height,
        background: .solid(color: white, style: "lined", config: ""),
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

/// At most 5 decimal places, the way `create.ts` `num` writes a page size.
func roundedPageSize(_ n: Double) -> Double {
    (n * 100_000).rounded() / 100_000
}

func formatCreateNumber(_ n: Double) -> String {
    let rounded = roundedPageSize(n)
    var s = String(format: "%.10f", locale: Locale(identifier: "en_US_POSIX"), rounded)
    if s.contains(".") {
        while s.last == "0" { s.removeLast() }
        if s.last == "." { s.removeLast() }
    }
    if s == "-0" || s.isEmpty { return "0" }
    return s
}
