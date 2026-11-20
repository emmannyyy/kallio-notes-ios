import CoreGraphics
import Foundation

public struct PdfPageSize: Equatable, Sendable {
    public var width: Double
    public var height: Double

    public init(width: Double, height: Double) {
        self.width = width
        self.height = height
    }
}

public enum PdfOpenError: Error, Equatable {
    case unreadable
    case locked
}

/// One PDF on disk. Page access stays on a serial queue. The file is opened again
/// after 40 renders, or after 12 MB of drawn pixels, so Core Graphics can drop its page cache.
public final class PdfDocumentHandle: @unchecked Sendable {
    public static let reopenInterval = 40
    /// One iPad-scale page bitmap is about 15 MB, and Core Graphics keeps the decoded
    /// image until the document is opened again. Flush on the first large page so a
    /// 20-page scan cannot accumulate a decode per page. Tiny pages still wait for
    /// `reopenInterval` (40 of them are far under this budget).
    static let reopenByteBudget = 12 * 1024 * 1024

    public let url: URL
    public let pageCount: Int
    public let pageSizes: [PdfPageSize]
    public private(set) var reopenCount = 0

    private let queue = DispatchQueue(label: "xournal.pdf-document")
    private var document: CGPDFDocument?
    private var rendersSinceOpen = 0
    private var bytesSinceOpen = 0

    private enum Opened {
        case ready(CGPDFDocument, [PdfPageSize])
        case locked
        case failed
    }

    /// `onPage` is called on this handle's queue as each crop box is read (`index` is 1-based).
    public init(url: URL, onPage: ((Int, Int) -> Void)? = nil) throws {
        self.url = url
        let opened = queue.sync { () -> Opened in
            autoreleasepool {
                switch Self.probe(at: url) {
                case .locked:
                    return .locked
                case .failed:
                    return .failed
                case .document(let document):
                    let count = document.numberOfPages
                    guard count > 0 else { return .failed }
                    var sizes: [PdfPageSize] = []
                    sizes.reserveCapacity(count)
                    for index in 1...count {
                        guard let page = document.page(at: index) else { return .failed }
                        sizes.append(Self.size(of: page))
                        onPage?(index, count)
                    }
                    return .ready(document, sizes)
                }
            }
        }
        switch opened {
        case .ready(let document, let sizes):
            self.document = document
            self.pageSizes = sizes
            self.pageCount = sizes.count
        case .locked:
            self.document = nil
            self.pageSizes = []
            self.pageCount = 0
            throw PdfOpenError.locked
        case .failed:
            self.document = nil
            self.pageSizes = []
            self.pageCount = 0
            throw PdfOpenError.unreadable
        }
    }

    /// Displayed size: the crop box, swapped when the page rotation is 90° or 270°.
    public static func size(of page: CGPDFPage) -> PdfPageSize {
        let box = page.getBoxRect(.cropBox)
        let turns = ((page.rotationAngle % 360) + 360) % 360 / 90
        let swap = turns % 2 == 1
        let width = swap ? box.height : box.width
        let height = swap ? box.width : box.height
        return PdfPageSize(width: Double(width), height: Double(height))
    }

    /// Runs `body` on the serial queue, inside an autorelease pool, then counts one render.
    /// `bytes` is the bitmap just drawn, so a large scan flushes Core Graphics' decode cache
    /// without waiting for 40 tiny pages.
    func withPage<T>(_ index: Int, bytes: Int = 0, _ body: (CGPDFPage) -> T?) -> T? {
        queue.sync {
            autoreleasepool { () -> T? in
                guard index >= 0, index < pageCount else { return nil }
                if document == nil { reopen() }
                guard let page = document?.page(at: index + 1) else { return nil }
                let value = body(page)
                rendersSinceOpen += 1
                bytesSinceOpen += max(0, bytes)
                if rendersSinceOpen >= Self.reopenInterval || bytesSinceOpen >= Self.reopenByteBudget {
                    reopen()
                }
                return value
            }
        }
    }

    /// Drops the parsed file and opens a new one from a fresh data provider.
    /// Reusing `CGPDFDocument(url:)` can keep the previous decode cache alive.
    private func reopen() {
        document = nil
        if case .document(let opened) = Self.probe(at: url) {
            document = opened
        }
        rendersSinceOpen = 0
        bytesSinceOpen = 0
        reopenCount += 1
    }

    private enum Probe {
        case document(CGPDFDocument)
        case locked
        case failed
    }

    /// A fresh data provider, so the previous document's decode cache can go.
    /// An encrypted file that accepts an empty password stays usable.
    private static func probe(at url: URL) -> Probe {
        let document: CGPDFDocument?
        if let provider = CGDataProvider(url: url as CFURL) {
            document = CGPDFDocument(provider)
        } else {
            document = CGPDFDocument(url as CFURL)
        }
        guard let document else { return .failed }
        if document.isEncrypted, !document.isUnlocked, !document.unlockWithPassword("") {
            return .locked
        }
        return .document(document)
    }
}
