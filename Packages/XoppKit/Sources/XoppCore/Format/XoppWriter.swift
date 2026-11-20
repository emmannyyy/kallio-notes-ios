import Foundation

private struct PageBytes {
    var revision: Int
    var bytes: Data
}

/// Serialises a document, reusing each page's bytes while `page.revision` is unchanged.
/// The tree walk stays on the caller. Gzip is `encodeXopp` on the joined buffer.
public final class XoppWriter {
    /// Pages whose bytes were built on the last `xml` call.
    public private(set) var lastPageWrites = 0
    /// Pages copied from the cache on the last `xml` call.
    public private(set) var lastPageCacheHits = 0

    private var cache: [ObjectIdentifier: PageBytes] = [:]

    public init() {}

    public func xml(_ document: XoppDocument) -> Data {
        lastPageWrites = 0
        lastPageCacheHits = 0
        var pages: [ObjectIdentifier: Page] = [:]
        pages.reserveCapacity(document.pages.count)
        for page in document.pages {
            pages[ObjectIdentifier(page.node)] = page
        }
        var data = Data()
        appendXmlDocument(document.xml, to: &data) { element in
            guard let page = pages[ObjectIdentifier(element)] else { return nil }
            return self.bytes(for: page)
        }
        return data
    }

    public func write(_ document: XoppDocument) throws -> Data {
        try encodeXopp(xml(document))
    }

    private func bytes(for page: Page) -> Data {
        let key = ObjectIdentifier(page)
        if let hit = cache[key], hit.revision == page.revision {
            lastPageCacheHits += 1
            return hit.bytes
        }
        let bytes = serializeElement(page.node)
        cache[key] = PageBytes(revision: page.revision, bytes: bytes)
        lastPageWrites += 1
        return bytes
    }
}
