// SPDX-License-Identifier: GPL-2.0-or-later
// Copyright (C) 2026 The Kallio Notes authors.
// Clean-room implementation from the behaviour spec paper.md (see CLEANROOM.md).

import Foundation

/// The positions `origin + k·step` that fall in a closed span, for one direction of a ruling.
struct PaperSteps {
    /// More than this between the first and last index and the direction is not drawn.
    static let widestIndexSpan = 20_000
    /// Indices this large mean there is nothing to draw in this direction.
    private static let indexLimit = 1e9

    private let origin: Double
    private let step: Double
    let indices: ClosedRange<Int>

    /// Every `k` (at least `minimumIndex`, if given) with `lower ≤ origin + k·step ≤ upper`.
    /// `step` must be positive. Nil when there is no such `k` or the indices are out of range.
    init?(
        origin: Double = 0,
        step: Double,
        from lower: Double,
        through upper: Double,
        minimumIndex: Int? = nil
    ) {
        let low = ((lower - origin) / step).rounded(.up)
        let high = ((upper - origin) / step).rounded(.down)
        guard abs(low) < Self.indexLimit, abs(high) < Self.indexLimit else { return nil }
        // The division can be off by one in the last place; the inequalities themselves decide.
        func position(_ k: Int) -> Double { origin + Double(k) * step }
        var first = Int(low)
        var last = Int(high)
        if position(first - 1) >= lower { first -= 1 } else if position(first) < lower { first += 1 }
        if position(last + 1) <= upper { last += 1 } else if position(last) > upper { last -= 1 }
        if let minimumIndex { first = max(first, minimumIndex) }
        guard first <= last else { return nil }
        self.origin = origin
        self.step = step
        self.indices = first...last
    }

    var isOverCap: Bool { indices.upperBound - indices.lowerBound > Self.widestIndexSpan }

    func position(_ index: Int) -> Double { origin + Double(index) * step }

    var firstPosition: Double { position(indices.lowerBound) }
    var lastPosition: Double { position(indices.upperBound) }

    /// The part of `indices` whose positions lie in `lower...upper`.
    func indices(from lower: Double, through upper: Double) -> ClosedRange<Int>? {
        // One extra at each end, then the positions themselves decide: the division alone can
        // lose a position that lies exactly on `lower` or `upper`.
        let low = max(((lower - origin) / step).rounded(.up) - 1, Double(indices.lowerBound))
        let high = min(((upper - origin) / step).rounded(.down) + 1, Double(indices.upperBound))
        guard low <= high else { return nil }
        var first = Int(low)
        var last = Int(high)
        while first <= last, position(first) < lower { first += 1 }
        while first <= last, position(last) > upper { last -= 1 }
        return first <= last ? first...last : nil
    }
}
