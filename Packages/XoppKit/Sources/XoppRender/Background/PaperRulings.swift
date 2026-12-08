// SPDX-License-Identifier: GPL-2.0-or-later
// Copyright (C) 2026 The Kallio Notes authors.
// Clean-room implementation from the behaviour spec paper.md (see CLEANROOM.md).

import CoreGraphics
import XoppCore

/// Header and footer shared by ruled, lined and music paper.
private let headerHeight = 80.0
private let footerHeight = 60.0
private let defaultSquare = 14.17

// MARK: - Ruled and lined

extension PaperSheet {
    func drawRuled() {
        let lineWidth = config.lineWidth("lw", fallback: 0.5)
        guard let spacing = config.spacing(fallback: 24),
              let rows = PaperSteps(
                  origin: headerHeight,
                  step: spacing,
                  from: headerHeight,
                  through: height - footerHeight,
                  minimumIndex: 0
              ),
              !rows.isOverCap else { return }
        let lines = rows.indices.map { index in
            let y = rows.position(index)
            return PaperSegment(0, y, width, y)
        }
        ink.stroke(lines, width: lineWidth, cap: .butt, color: rulingColor(light: dodgerBlue, dark: darkSlate))
    }

    /// Ruled paper with a vertical margin line on top.
    func drawLined() {
        drawRuled()
        let lineWidth = config.lineWidth("lw", fallback: 0.5)
        let setting = config.number("m1", fallback: 72)
        let x = setting < 0 ? width + setting : setting
        guard x + lineWidth / 2 > 0, x - lineWidth / 2 < width else { return }
        ink.stroke(
            [PaperSegment(x, 0, x, height)],
            width: lineWidth,
            cap: .butt,
            color: marginColor(light: deepPink, dark: midnightBlue)
        )
    }
}

// MARK: - Graph

extension PaperSheet {
    func drawGraph() {
        guard let side = config.spacing(fallback: defaultSquare) else { return }
        let thinWidth = config.lineWidth("lw", fallback: 0.5)
        let boldWidth = config.lineWidth("blw", fallback: 1.5)
        let boldEvery = config.boldInterval
        let margin = max(config.number("m1", fallback: 0), 0)
        let clearance = max(margin, (boldEvery >= 1 ? boldWidth : thinWidth) / 2)

        // The grid is anchored at the page's top-left corner.
        let columns = PaperSteps(step: side, from: clearance, through: width - clearance)
        let rows = PaperSteps(step: side, from: clearance, through: height - clearance)
        let wholeSquares = margin > 0 && config.number("rm", fallback: 0) != 0

        var thin: [PaperSegment] = []
        var bold: [PaperSegment] = []
        func add(_ steps: PaperSteps?, segment: (Double) -> PaperSegment) {
            guard let steps, !steps.isOverCap else { return }
            for index in steps.indices {
                let line = segment(steps.position(index))
                if boldEvery >= 1 && index % boldEvery == 0 {
                    bold.append(line)
                } else {
                    thin.append(line)
                }
            }
        }

        // Where the lines of one direction start and end. With whole squares that is the outermost
        // lines of the other direction.
        func extent(across other: PaperSteps?, length: Double) -> (from: Double, to: Double)? {
            let span: (from: Double, to: Double)
            if wholeSquares {
                guard let other else { return nil }
                span = (other.firstPosition, other.lastPosition)
            } else {
                span = (margin, length - margin)
            }
            return span.to > span.from ? span : nil
        }

        if let y = extent(across: rows, length: height) {
            add(columns) { x in PaperSegment(x, y.from, x, y.to) }
        }
        if let x = extent(across: columns, length: width) {
            add(rows) { y in PaperSegment(x.from, y, x.to, y) }
        }

        let color = rulingColor(light: silver, dark: darkSlate)
        ink.stroke(thin, width: thinWidth, cap: .square, color: color)
        ink.stroke(bold, width: boldWidth, cap: .square, color: color)
    }
}

// MARK: - Dotted

extension PaperSheet {
    func drawDotted() {
        let radius = config.lineWidth("lw", fallback: 1.5) / 2
        guard let color = dotColor(light: silver, dark: darkSlate),
              let pitch = config.spacing(fallback: defaultSquare),
              let columns = PaperSteps(step: pitch, from: radius, through: width - radius),
              let rows = PaperSteps(step: pitch, from: radius, through: height - radius),
              !columns.isOverCap, !rows.isOverCap else { return }
        ink.fill(
            PaperDotField(
                parts: [PaperDotField.Part(columns: columns, rows: rows)],
                periodX: pitch,
                periodY: pitch,
                radius: radius,
                coveringRadius: pitch * 2.0.squareRoot() / 2,
                neighbourDistance: pitch,
                links: [PaperDotField.Links(spacing: pitch) {
                    rows.indices.map { index in
                        let y = rows.position(index)
                        return PaperSegment(columns.firstPosition, y, columns.lastPosition, y)
                    } + columns.indices.map { index in
                        let x = columns.position(index)
                        return PaperSegment(x, rows.firstPosition, x, rows.lastPosition)
                    }
                }]
            ),
            color: color
        )
    }
}

// MARK: - Music staves

extension PaperSheet {
    func drawStaves() {
        let sideMargin = 50.0
        let linesPerStaff = 5
        let lineGap = 5.0
        let staffHeight = Double(linesPerStaff - 1) * lineGap

        let lineWidth = config.lineWidth("lw", fallback: 0.5)
        // 40 pt between staves, the 20 pt staff, and five line widths.
        let period = 40 + staffHeight + Double(linesPerStaff) * lineWidth
        // Only a staff's top line has to clear the footer.
        guard let tops = PaperSteps(
            origin: headerHeight,
            step: period,
            from: headerHeight,
            through: height - footerHeight,
            minimumIndex: 0
        ), !tops.isOverCap else { return }

        let left = sideMargin
        let right = width - sideMargin
        var segments: [PaperSegment] = []
        for index in tops.indices {
            let top = tops.position(index)
            for line in 0..<linesPerStaff {
                let y = top + Double(line) * lineGap
                segments.append(PaperSegment(left, y, right, y))
            }
            segments.append(PaperSegment(left, top, left, top + staffHeight))
            segments.append(PaperSegment(right, top, right, top + staffHeight))
        }
        ink.stroke(segments, width: lineWidth, cap: .square, color: rulingColor(light: black, dark: white))
    }
}
