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
}

/// One PDF on disk. Page access stays on a serial queue. After every 40 page
/// renders the file is opened again so Core Graphics can drop its page cache.
public final class PdfDocumentHandle: @unchecked Sendable {
    public static let reopenInterval = 40

    public let url: URL
    public let pageCount: Int
    public let pageSizes: [PdfPageSize]
    public private(set) var reopenCount = 0

    private let queue = DispatchQueue(label: "xournal.pdf-document")
    private var document: CGPDFDocument?
    private var rendersSinceOpen = 0

    /// `onPage` is called on this handle's queue as each crop box is read (`index` is 1-based).
    public init(url: URL, onPage: ((Int, Int) -> Void)? = nil) throws {
        self.url = url
        let opened = queue.sync { () -> (CGPDFDocument, [PdfPageSize])? in
            autoreleasepool {
                guard let document = CGPDFDocument(url as CFURL) else { return nil }
                let count = document.numberOfPages
                guard count > 0 else { return nil }
                var sizes: [PdfPageSize] = []
                sizes.reserveCapacity(count)
                for index in 1...count {
                    guard let page = document.page(at: index) else { return nil }
                    sizes.append(Self.size(of: page))
                    onPage?(index, count)
                }
                return (document, sizes)
            }
        }
        guard let opened else { throw PdfOpenError.unreadable }
        self.document = opened.0
        self.pageSizes = opened.1
        self.pageCount = opened.1.count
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
    func withPage<T>(_ index: Int, _ body: (CGPDFPage) -> T?) -> T? {
        queue.sync {
            autoreleasepool { () -> T? in
                guard index >= 0, index < pageCount else { return nil }
                if document == nil { reopen() }
                guard let page = document?.page(at: index + 1) else { return nil }
                let value = body(page)
                rendersSinceOpen += 1
                if rendersSinceOpen >= Self.reopenInterval {
                    reopen()
                }
                return value
            }
        }
    }

    private func reopen() {
        document = nil
        document = CGPDFDocument(url as CFURL)
        rendersSinceOpen = 0
        reopenCount += 1
    }
}
