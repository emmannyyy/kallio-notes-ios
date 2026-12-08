import CoreGraphics
import XoppCore

/// Which pages a viewport touches, by binary search over the stacked layout. Pure.
/// Pages are one column, so only the vertical band matters.
struct PageMount {
    /// From `ZoomMath.layout`, zoom-1 points, sorted by y.
    let placements: [PagePlacement]

    /// Indexes of pages whose y-band overlaps `rect` (zoom-1 points). O(log n).
    func pages(intersecting rect: CGRect) -> Range<Int> {
        guard !rect.isNull, !rect.isEmpty else { return 0..<0 }
        let minY = Double(rect.minY)
        let maxY = Double(rect.maxY)
        let lower = firstIndex { $0.y + $0.height > minY }
        let upper = firstIndex { $0.y >= maxY }
        return lower < upper ? lower..<upper : 0..<0
    }

    /// Pages to keep layers for: the viewport grown by one viewport height up and down.
    func mounted(visible: CGRect) -> Range<Int> {
        guard !visible.isNull, !visible.isEmpty else { return 0..<0 }
        return pages(intersecting: visible.insetBy(dx: 0, dy: -visible.height))
    }

    /// The page whose centre is closest to the viewport's centre; 0 when there are no pages.
    func pageNearestCenter(_ visible: CGRect) -> Int {
        guard !placements.isEmpty else { return 0 }
        let mid = Double(visible.midY)
        let after = firstIndex { $0.y + $0.height / 2 >= mid }
        if after == 0 { return 0 }
        if after == placements.count { return placements.count - 1 }
        let before = after - 1
        let distanceBefore = mid - (placements[before].y + placements[before].height / 2)
        let distanceAfter = placements[after].y + placements[after].height / 2 - mid
        return distanceBefore <= distanceAfter ? before : after
    }

    /// First index where `isPast` holds. `isPast` must be false then true along the array.
    private func firstIndex(where isPast: (PagePlacement) -> Bool) -> Int {
        var low = 0
        var high = placements.count
        while low < high {
            let middle = (low + high) / 2
            if isPast(placements[middle]) {
                high = middle
            } else {
                low = middle + 1
            }
        }
        return low
    }
}
