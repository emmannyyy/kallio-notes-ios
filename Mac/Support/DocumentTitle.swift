import Foundation

/// The words on a notebook window. Pure functions so the naming rules are tested.
enum DocumentTitle {
    static let appName = "Kallio Notes"
    static let suffix = " — \(appName)"

    /// "Lecture 3.xopp" -> "Lecture 3". Also strips ".xoj", ".kallio", ".pdf" (any case).
    /// A name with another extension, or none, is unchanged.
    static func notebookName(_ displayName: String) -> String {
        let stripped: Set<String> = ["xopp", "xoj", "kallio", "pdf"]
        guard let dot = displayName.lastIndex(of: "."), dot != displayName.startIndex else {
            return displayName
        }
        let ext = displayName[displayName.index(after: dot)...].lowercased()
        guard stripped.contains(ext) else { return displayName }
        return String(displayName[..<dot])
    }

    /// "Lecture 3.xopp" -> "Lecture 3 — Kallio Notes" (em dash, one space each side).
    static func windowTitle(_ displayName: String) -> String {
        notebookName(displayName) + suffix
    }
}
