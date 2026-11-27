import Foundation

private struct PageBytes {
    /// Keeps this page alive so its address cannot be recycled onto a new page
    /// that happens to share the old revision.
    let page: Page
    var revision: Int
    var bytes: Data
}

/// Serialises a document, reusing each page's bytes while that same page's
/// `revision` is unchanged. The tree walk stays on the caller. Gzip is
/// `encodeXopp` on the joined buffer.
///
/// Call `xml` on the main thread. The returned `Data` owns its bytes, so
/// `encodeXopp` can run on a background queue while the user keeps drawing.
/// Nothing else may touch the tree or this writer off the main thread.
public final class XoppWriter {
    /// Pages whose bytes were built on the last `xml` call.
    public private(set) var lastPageWrites = 0
    /// Pages copied from the cache on the last `xml` call.
    public private(set) var lastPageCacheHits = 0
    /// When set, a debug cache hit compares the stored bytes with a fresh walk.
    /// Off by default so a Debug app does not serialise every page twice on each save.
    /// The test bundle turns `verifiesCacheByDefault` on; the perf test sets the instance off.
    public static var verifiesCacheByDefault = false
    /// Text measure for a whiteboard's saved size. XoppCore has no CoreText, so the app sets
    /// this to XoppRender's `measureTextBox` at launch.
    public static var boardTextMeasure: TextMeasure = estimateTextBox
    public var verifiesCache: Bool

    private var cache: [ObjectIdentifier: PageBytes] = [:]
    private var lastByteCount = 0

    public init() {
        // scripts/test.sh sets XOPP_VERIFY_CACHE. The app does not, so a Debug save
        // walks each page once. The perf test turns the instance back off.
        let tests = ProcessInfo.processInfo.environment["XOPP_VERIFY_CACHE"] == "1"
            || ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil
        verifiesCache = Self.verifiesCacheByDefault || tests
    }

    var cachedPageCount: Int { cache.count }

    public func xml(_ document: XoppDocument) -> Data {
        lastPageWrites = 0
        lastPageCacheHits = 0
        prepareWhiteboard(document)
        var pages: [ObjectIdentifier: Page] = [:]
        pages.reserveCapacity(document.pages.count)
        for page in document.pages {
            pages[ObjectIdentifier(page.node)] = page
        }
        var data = Data()
        if lastByteCount > 0 {
            data.reserveCapacity(lastByteCount + 4096)
        }
        appendXmlDocument(document.xml, to: &data) { element in
            guard let page = pages[ObjectIdentifier(element)] else { return nil }
            return self.bytes(for: page)
        }
        lastByteCount = data.count
        let live = Set(document.pages.map(ObjectIdentifier.init))
        cache = cache.filter { live.contains($0.key) }
        return data
    }

    /// A whiteboard is written at the size of its content (xournal-web#30). The page node
    /// changes without a revision bump, so its cached bytes go. No-op for other documents.
    public func prepareWhiteboard(_ document: XoppDocument) {
        if Whiteboard.prepareForSave(document, measure: Self.boardTextMeasure), let page = document.pages.first {
            cache[ObjectIdentifier(page)] = nil
        }
    }

    public func write(_ document: XoppDocument) throws -> Data {
        try encodeXopp(xml(document))
    }

    private func bytes(for page: Page) -> Data {
        let key = ObjectIdentifier(page)
        if let hit = cache[key], hit.page === page, hit.revision == page.revision {
            #if DEBUG
            if verifiesCache {
                assert(
                    hit.bytes == serializeElement(page.node),
                    "page cache diverged from the tree"
                )
            }
            #endif
            lastPageCacheHits += 1
            return hit.bytes
        }
        let bytes = serializeElement(page.node)
        cache[key] = PageBytes(page: page, revision: page.revision, bytes: bytes)
        lastPageWrites += 1
        return bytes
    }
}
