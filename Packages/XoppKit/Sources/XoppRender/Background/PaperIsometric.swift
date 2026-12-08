// SPDX-License-Identifier: GPL-2.0-or-later
// Copyright (C) 2026 The Kallio Notes authors.
// Clean-room implementation from the behaviour spec paper.md (see CLEANROOM.md).

import CoreGraphics
import XoppCore

/// A triangular lattice centred on the page. Columns are `a·√3/2` apart and half-rows `a/2`.
/// The grid's vertices are the points with `i + j` odd.
struct IsometricLattice {
    /// Column pitches across (`N`); columns are numbered `0...columns`.
    let columns: Int
    /// Half-rows down (`M`); half-rows are numbered `0...halfRows`.
    let halfRows: Int
    let columnPitch: Double
    let halfRowPitch: Double
    private let originX: Double
    private let originY: Double

    /// Nil when the side is too small, or the lattice is empty or beyond the line cap.
    init?(width: Double, height: Double, side: Double) {
        let p = side * 3.0.squareRoot() / 2
        let q = side / 2
        guard p >= PaperConfig.tightestSpacing, q >= PaperConfig.tightestSpacing else { return nil }
        // At least one side length is left free all round.
        let n = ((width - 2 * side) / p).rounded(.down)
        let m = ((height - 2 * side) / q).rounded(.down)
        let allowed = 1.0...Double(PaperSteps.widestIndexSpan)
        guard allowed.contains(n), allowed.contains(m) else { return nil }
        columns = Int(n)
        halfRows = Int(m)
        columnPitch = p
        halfRowPitch = q
        originX = (width - n * p) / 2
        originY = (height - m * q) / 2
    }

    func x(_ i: Int) -> Double { originX + Double(i) * columnPitch }
    func y(_ j: Int) -> Double { originY + Double(j) * halfRowPitch }

    /// The runs of neighbouring dots, for dots down to half-row `lastHalfRow`: the columns and the
    /// diagonals (neighbours a side apart). With a single half-row there are only the dots along
    /// it, two column pitches apart.
    func dotLinks(lastHalfRow: Int) -> [PaperDotField.Links] {
        guard lastHalfRow > 0 else {
            return [PaperDotField.Links(spacing: 2 * columnPitch) {
                [PaperSegment(x(1), y(0), x(columns % 2 == 1 ? columns : columns - 1), y(0))]
            }]
        }
        return [PaperDotField.Links(spacing: 2 * halfRowPitch) {
            var lines = diagonals(lastHalfRow: lastHalfRow)
            for i in 0...columns {
                let first = i % 2 == 0 ? 1 : 0
                let last = (i + lastHalfRow) % 2 == 1 ? lastHalfRow : lastHalfRow - 1
                if last > first { lines.append(PaperSegment(x(i), y(first), x(i), y(last))) }
            }
            return lines
        }]
    }

    /// Verticals at every column, the top and bottom edges, and both diagonal families.
    func gridLines() -> [PaperSegment] {
        var lines: [PaperSegment] = []
        for i in 0...columns {
            lines.append(PaperSegment(x(i), y(0), x(i), y(halfRows)))
        }
        for j in [0, halfRows] {
            lines.append(PaperSegment(x(0), y(j), x(columns), y(j)))
        }
        return lines + diagonals(lastHalfRow: halfRows)
    }

    /// Both families of 30° lines through the vertices, down to half-row `lastHalfRow`.
    func diagonals(lastHalfRow: Int) -> [PaperSegment] {
        var lines: [PaperSegment] = []
        // Lines i + j = sum, for odd sums.
        for sum in stride(from: 1, through: columns + lastHalfRow - 1, by: 2) {
            let low = max(0, sum - lastHalfRow)
            let high = min(columns, sum)
            guard low < high else { continue }
            lines.append(PaperSegment(x(low), y(sum - low), x(high), y(sum - high)))
        }
        // Lines i − j = difference, for odd differences.
        var lowestDifference = 1 - lastHalfRow
        if lowestDifference % 2 == 0 { lowestDifference += 1 }
        for difference in stride(from: lowestDifference, through: columns - 1, by: 2) {
            let low = max(0, difference)
            let high = min(columns, lastHalfRow + difference)
            guard low < high else { continue }
            lines.append(PaperSegment(x(low), y(low - difference), x(high), y(high - difference)))
        }
        return lines
    }
}

extension PaperSheet {
    private func lattice() -> IsometricLattice? {
        guard let side = config.spacing(fallback: 14.17) else { return nil }
        return IsometricLattice(width: width, height: height, side: side)
    }

    func drawIsometricGrid() {
        guard let lattice = lattice() else { return }
        ink.stroke(
            lattice.gridLines(),
            width: config.lineWidth("lw", fallback: 1.0),
            cap: .round,
            color: rulingColor(light: silver, dark: darkSlate)
        )
    }

    func drawIsometricDots() {
        guard let color = dotColor(light: silver, dark: darkSlate), let lattice = lattice() else { return }
        let p = lattice.columnPitch
        let q = lattice.halfRowPitch
        // Dots stop at the last even half-row, so an odd bottom half-row has none.
        let lastHalfRow = lattice.halfRows / 2 * 2

        // The vertices make two rectangular lattices, 2p by 2q: even columns on odd half-rows
        // and odd columns on even half-rows. The half pitch added to each end absorbs rounding.
        let parts = [(column: 0, halfRow: 1), (column: 1, halfRow: 0)].compactMap { start -> PaperDotField.Part? in
            guard let columns = PaperSteps(
                      origin: lattice.x(start.column),
                      step: 2 * p,
                      from: lattice.x(start.column),
                      through: lattice.x(lattice.columns) + p / 2,
                      minimumIndex: 0
                  ),
                  let rows = PaperSteps(
                      origin: lattice.y(start.halfRow),
                      step: 2 * q,
                      from: lattice.y(start.halfRow),
                      through: lattice.y(lastHalfRow) + q / 2,
                      minimumIndex: 0
                  ) else { return nil }
            return PaperDotField.Part(columns: columns, rows: rows)
        }
        ink.fill(
            PaperDotField(
                parts: parts,
                periodX: 2 * p,
                periodY: 2 * q,
                radius: config.lineWidth("lw", fallback: 1.5) / 2,
                // The circumradius of the lattice's equilateral triangles.
                coveringRadius: 2 * q / 3.0.squareRoot(),
                neighbourDistance: 2 * q,
                links: lattice.dotLinks(lastHalfRow: lastHalfRow)
            ),
            color: color
        )
    }
}
