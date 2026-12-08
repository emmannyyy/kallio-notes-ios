// SPDX-License-Identifier: GPL-2.0-or-later
// Copyright (C) 2026 The Kallio Notes authors.
// Clean-room implementation from the behaviour spec stroke-render.md (see CLEANROOM.md).

/// A usable dash list, normalised to one full period: an even number of lengths, on first.
struct DashPattern {
    /// Slack for comparing arc lengths, in page points.
    private static let slack = 1e-9
    /// The shortest total a list may have and still count as dashed.
    private static let minimumSum = 1e-6

    let lengths: [Double]
    let period: Double

    /// `nil` for a list that must be painted solid.
    init?(_ list: [Double]) {
        guard !list.isEmpty, list.allSatisfy({ $0.isFinite && $0 >= 0 }) else { return nil }
        let sum = list.reduce(0, +)
        guard sum > Self.minimumSum else { return nil }
        // An odd list swaps on and off each time round, which is the same as writing it out twice.
        let isOdd = list.count % 2 == 1
        lengths = isOdd ? list + list : list
        period = isOdd ? sum * 2 : sum
        guard period.isFinite else { return nil }
    }

    /// Where in the period a stroke with this starting phase begins.
    func offset(forPhase phase: Double) -> Double {
        guard phase.isFinite, phase > 0 else { return 0 }
        return phase.truncatingRemainder(dividingBy: period)
    }

    /// The number of dashes and spaces laid along `distance`, used to bound the work.
    func entryCount(along distance: Double) -> Double {
        (distance / period + 1) * Double(lengths.count)
    }

    /// Calls `body` with every part of a segment that is "on", as distances from the segment's start.
    /// `offset` is the position in the period at the segment's start. A part with equal ends is a dot:
    /// a zero-length entry, or a zero-length segment lying inside a dash.
    /// A dash that only touches an end of a longer segment is left to the neighbouring segment.
    func forEachOnPart(offset: Double, segmentLength: Double, _ body: (Double, Double) -> Void) {
        // `while` and ternaries: iteration and generic min / max are slow in debug builds.
        let slack = Self.slack
        let count = lengths.count
        var periodStart = -offset
        repeat {
            var at = periodStart
            var index = 0
            while index < count {
                let length = lengths[index]
                if index & 1 == 0, at <= segmentLength + slack, at + length >= -slack {
                    var from = at > 0 ? at : 0
                    if from > segmentLength { from = segmentLength }
                    var to = at + length < segmentLength ? at + length : segmentLength
                    if to < from { to = from }
                    if length <= slack || segmentLength <= slack || to - from > slack {
                        body(from, to)
                    }
                }
                at += length
                index += 1
            }
            periodStart += period
        } while periodStart <= segmentLength + slack
    }
}
