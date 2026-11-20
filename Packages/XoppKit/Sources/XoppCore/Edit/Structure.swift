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
    guard let node = first.node.children.lazy.compactMap(\.element).first(where: { $0.name == "background" }) else {
        return
    }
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
