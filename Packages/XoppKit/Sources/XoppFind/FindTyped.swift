import XoppCore
import XoppRender

/// Typed text boxes, searched live from the model.
public enum FindTyped {
    /// One match per text box on a visible layer that contains `query` (already normalized).
    public static func matches(on page: Page, index: Int, query: String) -> [FindMatch] {
        guard !query.isEmpty else { return [] }
        var out: [FindMatch] = []
        for layer in page.layers where layer.visible {
            for element in layer.elements {
                guard case .text(let box) = element else { continue }
                guard FindQuery.normalize(box.text).contains(query) else { continue }
                if let bounds = elementBox(element, measure: measureTextBox) {
                    out.append(FindMatch(
                        page: index,
                        boxes: [bounds],
                        source: .typed,
                        snippet: FindSnippets.make(box.text, query: query)
                    ))
                }
            }
        }
        return out
    }
}
