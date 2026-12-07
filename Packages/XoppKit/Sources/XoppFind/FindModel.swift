import Foundation
import XoppCore

/// Where a match came from (spec §5). `handwriting` and `scan` are filled in by later stages.
public enum FindSource: String, CaseIterable, Sendable {
    case pdf, typed, handwriting, scan

    /// The muted chip on a result row.
    public var title: String {
        switch self {
        case .pdf: return "PDF"
        case .typed: return "Typed"
        case .handwriting: return "Handwriting"
        case .scan: return "Scan"
        }
    }

    /// When two sources hit the same spot, the lower rank is kept: PDF text is the most exact.
    var rank: Int {
        switch self {
        case .pdf: return 0
        case .typed: return 1
        case .scan: return 2
        case .handwriting: return 3
        }
    }
}

/// The source filter (spec §4.3). `text` is PDF text, typed text and scan OCR.
public enum FindFilter: String, CaseIterable, Sendable {
    case all, text, handwriting

    public func allows(_ source: FindSource) -> Bool {
        switch self {
        case .all: return true
        case .text: return source != .handwriting
        case .handwriting: return source == .handwriting
        }
    }

    public var title: String {
        switch self {
        case .all: return "All"
        case .text: return "Text"
        case .handwriting: return "Handwriting"
        }
    }
}

/// A short piece of text around a match. `highlight` is the match inside `text`, in UTF-16 units.
public struct FindSnippet: Equatable, Sendable {
    public var text: String
    public var highlight: NSRange

    public init(text: String, highlight: NSRange) {
        self.text = text
        self.highlight = highlight
    }
}

/// One find match: the model page it is on and its boxes in page points (top-left origin).
/// A match across PDF lines has one box per line.
public struct FindMatch: Equatable, Sendable {
    public var page: Int
    public var boxes: [Box]
    public var source: FindSource
    public var snippet: FindSnippet?

    public init(page: Int, boxes: [Box], source: FindSource, snippet: FindSnippet? = nil) {
        self.page = page
        self.boxes = boxes
        self.source = source
        self.snippet = snippet
    }
}

/// One row of the results list: a page with at least one match.
public struct FindResultRow: Equatable, Sendable {
    public var page: Int
    public var count: Int
    /// Index into the merged match list of the page's first match.
    public var firstMatch: Int
    public var snippet: FindSnippet?
    public var source: FindSource

    public init(page: Int, count: Int, firstMatch: Int, snippet: FindSnippet?, source: FindSource) {
        self.page = page
        self.count = count
        self.firstMatch = firstMatch
        self.snippet = snippet
        self.source = source
    }
}
