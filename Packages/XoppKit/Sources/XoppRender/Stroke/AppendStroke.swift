import XoppCore

/// A new stroke can be drawn straight onto the page bitmap only when a full repaint would
/// draw it last: it is the last element of a visible layer, and no visible layer above it
/// has anything in it.
public func canAppendStroke(_ page: Page, layerIndex: Int, _ stroke: Stroke) -> Bool {
    guard layerIndex >= 0, layerIndex < page.layers.count else { return false }
    let layer = page.layers[layerIndex]
    guard layer.visible else { return false }
    guard let last = layer.elements.last, case .stroke(let existing) = last, existing === stroke else { return false }
    let next = layerIndex + 1
    if next < page.layers.count {
        for above in page.layers[next...] {
            if above.visible && !above.elements.isEmpty { return false }
        }
    }
    return true
}
