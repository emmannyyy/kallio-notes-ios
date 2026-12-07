import Foundation

/// What one contact of the Select tool does on a page that may have PDF text and links under the ink
/// (PDF-11 / PDF-12: there is no separate Read mode).
///
/// A drag is always an ink selection, so annotated PDF pages never turn into text selection.
/// Holding still on PDF text selects the text. A quick tap on a link opens it, unless there is ink there.
public enum SelectPress {
    /// Staying still this long makes a contact a hold.
    public static let holdSeconds = 0.45
    /// Screen points of travel from the landing point after which a contact is a drag.
    public static let slop = 8.0

    public enum Kind: Equatable, Sendable {
        case tap
        case hold
        case drag
    }

    /// What lies under the point where the contact landed.
    public struct Hits: Equatable, Sendable {
        /// A handle or the body of the current ink selection.
        public var selection: Bool
        /// An element Select would pick.
        public var ink: Bool
        /// A word of PDF text.
        public var text: Bool
        /// A PDF link.
        public var link: Bool

        public init(selection: Bool = false, ink: Bool = false, text: Bool = false, link: Bool = false) {
            self.selection = selection
            self.ink = ink
            self.text = text
            self.link = link
        }
    }

    public enum Action: Equatable, Sendable {
        /// Select, move or clear ink, as the Select tool always has.
        case ink
        case selectText
        case openLink
    }

    /// A link in a PDF (untrusted) may leave the app only for the web or mail, never a custom app scheme.
    public static func mayOpenOutside(_ url: URL) -> Bool {
        guard let scheme = url.scheme?.lowercased() else { return false }
        return ["http", "https", "mailto"].contains(scheme)
    }

    /// `travel`: the farthest the contact has been from where it landed, in screen points.
    public static func kind(travel: Double, seconds: Double) -> Kind {
        if travel >= slop { return .drag }
        return seconds >= holdSeconds ? .hold : .tap
    }

    public static func action(_ kind: Kind, _ hits: Hits) -> Action {
        switch kind {
        case .drag:
            return .ink
        case .hold:
            return !hits.selection && hits.text ? .selectText : .ink
        case .tap:
            return !hits.selection && !hits.ink && hits.link ? .openLink : .ink
        }
    }
}
