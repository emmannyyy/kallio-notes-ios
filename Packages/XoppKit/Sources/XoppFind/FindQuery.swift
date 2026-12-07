import Foundation

/// Find in notebook (spec: kallio-qa `specs/find-search.md`). Shared, UI-free search code:
/// query normalisation, matching and the handwriting / scan index. The app wires it to the canvas.
public enum FindQuery {
    /// The query as searched: lower case, runs of white space as one space, trimmed.
    public static func normalize(_ query: String) -> String {
        query.lowercased()
            .replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespaces)
    }
}
