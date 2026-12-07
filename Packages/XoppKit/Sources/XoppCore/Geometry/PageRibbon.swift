/// PDF-10: the one-tap bookmark ribbon at a page's top-right corner. All values are screen points,
/// so the ribbon stays the same size at every zoom.
public enum PageRibbon {
    /// Gap from the page's top and right edges to the glyph.
    public static let inset = 12.0
    public static let glyphSize = 22.0
    public static let targetSize = 44.0
    /// A page narrower than this on screen shows no ribbon (clutter).
    public static let minimumPageWidth = 160.0
    /// A contact that moves farther than this is a drag, not a tap.
    public static let tapSlop = 10.0

    public enum Contact: Sendable {
        case finger
        case pointer
        case pencil
    }

    /// The 44 pt hit target for a page whose frame on screen is `page`, or nil when the page is too
    /// small for a ribbon. The glyph sits in the middle of it. A control in `avoiding` that covers
    /// the corner pushes the ribbon to its left.
    public static func target(page: Box, avoiding: [Box] = []) -> Box? {
        guard page.maxX - page.minX >= minimumPageWidth else { return nil }
        let centreX = page.maxX - inset - glyphSize / 2
        let centreY = page.minY + inset + glyphSize / 2
        let half = targetSize / 2
        var box = Box(minX: centreX - half, minY: centreY - half, maxX: centreX + half, maxY: centreY + half)
        for other in avoiding where overlaps(box, other) {
            box = Box(minX: other.minX - targetSize, minY: box.minY, maxX: other.minX, maxY: box.maxY)
        }
        return box
    }

    /// The page whose ribbon takes this contact. A pencil never does: it draws as usual.
    public static func hit(_ contact: Contact, at point: Pt, targets: [Int: Box]) -> Int? {
        guard contact != .pencil else { return nil }
        return targets.keys.sorted().first { page in
            guard let box = targets[page] else { return false }
            return point.x >= box.minX && point.x <= box.maxX && point.y >= box.minY && point.y <= box.maxY
        }
    }

    public static func isTap(from start: Pt, to end: Pt) -> Bool {
        let dx = end.x - start.x
        let dy = end.y - start.y
        return dx * dx + dy * dy <= tapSlop * tapSlop
    }

    private static func overlaps(_ a: Box, _ b: Box) -> Bool {
        a.minX < b.maxX && b.minX < a.maxX && a.minY < b.maxY && b.minY < a.maxY
    }
}

/// PDF-09: which row of a table of contents holds the page in view.
public enum OutlineSection {
    /// `pages`: each visible row's page index in reading order (nil: no page). The row with the
    /// latest page at or before `current`; among rows on the same page, the last one.
    public static func row(pages: [Int?], current: Int) -> Int? {
        var best: (row: Int, page: Int)?
        for (row, page) in pages.enumerated() {
            guard let page, page <= current else { continue }
            if best == nil || page >= best!.page { best = (row, page) }
        }
        return best?.row
    }
}
