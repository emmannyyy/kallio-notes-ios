import Foundation

/// PDF-08: appending PDF pages to a notebook (Xournal++ "Journal → Append new PDF pages").

/// The PDF pages (0-based) after the last one the notebook shows. A notebook with no PDF page
/// gets them all. Empty when the notebook already reaches the PDF's last page.
public func trailingPdfPages(_ document: XoppDocument, pdfPageCount: Int) -> Range<Int> {
    var last = -1
    for page in document.pages {
        if case .pdf(let index, _, _) = page.background { last = max(last, index) }
    }
    let start = min(max(0, last + 1), max(0, pdfPageCount))
    return start..<max(start, pdfPageCount)
}

/// New pages whose backgrounds are PDF pages `firstPdfPage…`, each sized like its PDF page.
/// Xournal++ reads `filename` from the first PDF background only, so pass `filename` only when
/// the notebook has no PDF page yet.
public func makePdfPages(
    sizes: [(width: Double, height: Double)],
    firstPdfPage: Int,
    filename: String?,
    domain: String? = "absolute"
) -> [Page] {
    sizes.enumerated().map { offset, size in
        let width = roundedPageSize(size.width)
        let height = roundedPageSize(size.height)
        let pageIndex = firstPdfPage + offset
        var attrs = [XmlAttr(name: "type", value: "pdf")]
        let named = offset == 0 ? filename : nil
        if let named, !named.isEmpty {
            if let domain, !domain.isEmpty { attrs.append(XmlAttr(name: "domain", value: domain)) }
            attrs.append(XmlAttr(name: "filename", value: named))
        }
        attrs.append(XmlAttr(name: "pageno", value: String(pageIndex + 1)))
        let background = XmlElement(name: "background", attrs: attrs)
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
        return Page(
            width: width,
            height: height,
            background: .pdf(pageIndex: pageIndex, filename: named, domain: named == nil ? nil : domain),
            layers: [Layer(name: nil, elements: [], node: layerNode, visible: true)],
            node: pageNode
        )
    }
}
