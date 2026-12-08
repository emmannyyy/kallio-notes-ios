// SPDX-License-Identifier: GPL-2.0-or-later
// Copyright (C) 2026 The Kallio Notes authors.
// Clean-room implementation from the behaviour spec paper.md (see CLEANROOM.md).

import CoreGraphics
import XoppCore

/// Equal round dots on a periodic lattice: one or more rectangular sub-lattices that share
/// their periods. Square dot paper has one, isometric dot paper two.
struct PaperDotField {
    struct Part {
        let columns: PaperSteps
        let rows: PaperSteps
    }

    /// Straight runs of neighbouring dots, each from its first centre to its last.
    struct Links {
        /// Distance between neighbours along these runs.
        let spacing: Double
        let lines: () -> [PaperSegment]
    }

    let parts: [Part]
    let periodX: Double
    let periodY: Double
    let radius: Double
    /// From this radius on, the discs leave no gap anywhere between the outermost centres.
    let coveringRadius: Double
    /// Distance between nearest neighbours: the pitch, or the triangle side.
    let neighbourDistance: Double
    let links: [Links]

    /// The box around all the centres. `parts` must not be empty.
    var bounds: (minX: Double, minY: Double, maxX: Double, maxY: Double) {
        (
            parts.map(\.columns.firstPosition).min() ?? 0,
            parts.map(\.rows.firstPosition).min() ?? 0,
            parts.map(\.columns.lastPosition).max() ?? 0,
            parts.map(\.rows.lastPosition).max() ?? 0
        )
    }
}

/// The picture is the union of the discs in one flat colour. The colour must be opaque (the caller
/// mixes any alpha with the paper first), so painting a spot twice changes nothing and no
/// transparency group is needed. Antialiasing is the one catch: a pixel covered by two shapes
/// only between them would come out pale. So wherever discs overlap, a solid shape is added that
/// holds every such pixel whole.
///
/// * Fused discs: two rectangles hold the whole inside; only the rims of the border discs add to it.
/// * Otherwise each disc is drawn, and overlapping neighbours get a solid "neck" between them.
extension PaperInk {
    /// Below this neighbour distance, and this many dots in view, the dots become a pattern
    /// (approximate to a pixel or so). At this distance and above every dot is placed exactly.
    private static let finestExactPitch = 0.55
    private static let mostSingleDots = 200_000
    /// Beyond this many, the pattern keeps its spacing at the price of up to a pixel of distortion.
    private static let mostExactPatternDots = 2_000_000
    /// A PDF holds more dots than this as repeated blocks.
    private static let mostInlineDots = 20_000
    /// Dots along each side of a repeated block (and in each column path), and the empty margin
    /// round a block.
    private static let blockSide = 64
    private static let blockMargin = 2.0

    private typealias Shown = (part: PaperDotField.Part, columns: ClosedRange<Int>, rows: ClosedRange<Int>)

    func fill(_ field: PaperDotField, color: Rgba) {
        guard !field.parts.isEmpty else { return }
        context.saveGState()
        defer { context.restoreGState() }
        PaperPainter.setFill(color, in: context)

        let box = field.bounds
        if field.radius >= field.coveringRadius, box.maxX > box.minX, box.maxY > box.minY {
            fillFused(field)
            return
        }
        fillNecks(field, color: color)

        let reach = field.radius + 1
        let shown: [Shown] = field.parts.compactMap { part in
            guard let columns = part.columns.indices(
                      from: Double(visible.minX) - reach, through: Double(visible.maxX) + reach
                  ),
                  let rows = part.rows.indices(
                      from: Double(visible.minY) - reach, through: Double(visible.maxY) + reach
                  ) else { return nil }
            return (part, columns, rows)
        }
        let count = shown.reduce(0) { $0 + $1.columns.count * $1.rows.count }

        if field.neighbourDistance < Self.finestExactPitch, count > Self.mostSingleDots,
           box.maxX - box.minX > 4 * field.radius, box.maxY - box.minY > 4 * field.radius {
            fillPattern(field, color: color, exact: count <= Self.mostExactPatternDots)
            fillBorderDots(field)
        } else if context.data == nil, count > Self.mostInlineDots {
            // Not a bitmap, so a PDF: there a block drawn through a layer is stored once and
            // stays vector. (In a bitmap a layer would be a resampled picture.)
            for dots in shown { stampBlocks(dots, field: field, color: color) }
        } else {
            for dots in shown { fillColumns(dots, radius: field.radius) }
        }
    }

    /// Every dot, a column at a time: a path whose dots are stacked has few shapes on any one
    /// pixel row, which Core Graphics fills far faster than a path of dots side by side.
    /// `stampBlocks` groups its dots into paths the same way, so that antialiased edges come
    /// out alike on screen and from a PDF.
    private func fillColumns(_ dots: Shown, radius: Double) {
        let perPath = Self.blockSide
        var stacks: [CGPath] = []
        var from = dots.rows.lowerBound
        while from <= dots.rows.upperBound {
            let through = min(from + perPath - 1, dots.rows.upperBound)
            let path = CGMutablePath()
            for j in from...through {
                let y = dots.part.rows.position(j)
                path.addEllipse(in: CGRect(x: -radius, y: y - radius, width: radius * 2, height: radius * 2))
            }
            stacks.append(path)
            from = through + 1
        }
        for i in dots.columns {
            context.saveGState()
            context.translateBy(x: CGFloat(dots.part.columns.position(i)), y: 0)
            for path in stacks {
                context.addPath(path)
                context.fillPath()
            }
            context.restoreGState()
        }
    }

    /// The same dots as blocks of up to 64 by 64, each shape of block stored once.
    private func stampBlocks(_ dots: Shown, field: PaperDotField, color: Rgba) {
        let radius = field.radius
        let margin = Self.blockMargin
        var blocks: [Int: CGLayer] = [:]

        func block(columns: Int, rows: Int) -> CGLayer? {
            let key = columns * (Self.blockSide + 1) + rows
            if let layer = blocks[key] { return layer }
            let size = CGSize(
                width: Double(columns - 1) * field.periodX + 2 * (radius + margin),
                height: Double(rows - 1) * field.periodY + 2 * (radius + margin)
            )
            guard let layer = CGLayer(context, size: size, auxiliaryInfo: nil), let inside = layer.context else {
                return nil
            }
            // A placed layer is clipped to what was drawn in it, and an antialiased clip would
            // shave the outer dots. An invisible rectangle keeps the clip away from them.
            inside.setFillColor(red: 0, green: 0, blue: 0, alpha: 0)
            inside.fill(CGRect(origin: .zero, size: size))
            PaperPainter.setFill(color, in: inside)
            for i in 0..<columns {
                for j in 0..<rows {
                    inside.addEllipse(in: CGRect(
                        x: margin + Double(i) * field.periodX,
                        y: margin + Double(j) * field.periodY,
                        width: radius * 2,
                        height: radius * 2
                    ))
                }
                inside.fillPath()
            }
            blocks[key] = layer
            return layer
        }

        for i in stride(from: dots.columns.lowerBound, through: dots.columns.upperBound, by: Self.blockSide) {
            let columns = min(Self.blockSide, dots.columns.upperBound - i + 1)
            for j in stride(from: dots.rows.lowerBound, through: dots.rows.upperBound, by: Self.blockSide) {
                let rows = min(Self.blockSide, dots.rows.upperBound - j + 1)
                guard let layer = block(columns: columns, rows: rows) else {
                    // No layer to be had: draw these inline rather than lose them.
                    fillColumns((dots.part, i...(i + columns - 1), j...(j + rows - 1)), radius: radius)
                    continue
                }
                context.draw(layer, at: CGPoint(
                    x: dots.part.columns.position(i) - radius - margin,
                    y: dots.part.rows.position(j) - radius - margin
                ))
            }
        }
    }

    // MARK: Necks

    /// Where neighbouring discs overlap, a bar along their centres, as wide as their overlap.
    /// It lies inside the two discs, and any pixel they cover only between them lies inside it.
    private func fillNecks(_ field: PaperDotField, color: Rgba) {
        for links in field.links where field.radius > links.spacing / 2 {
            let half = (field.radius * field.radius - links.spacing * links.spacing / 4).squareRoot()
            let lines = links.lines()
            // A few at a time, for the same reason as the dots.
            for start in stride(from: 0, to: lines.count, by: 8) {
                let some = Array(lines[start..<min(start + 8, lines.count)])
                stroke(some, width: 2 * half, cap: .butt, color: color)
            }
        }
    }

    // MARK: Fused discs

    private enum Side: CaseIterable {
        case top, bottom, left, right
    }

    /// The outermost line of dots of every part along one side: where they sit along it, and how
    /// far inside the box's side.
    private func outermost(_ field: PaperDotField, _ side: Side) -> [(along: PaperSteps, depth: Double)] {
        let box = field.bounds
        return field.parts.map { part in
            switch side {
            case .top: return (part.columns, part.rows.firstPosition - box.minY)
            case .bottom: return (part.columns, box.maxY - part.rows.lastPosition)
            case .left: return (part.rows, part.columns.firstPosition - box.minX)
            case .right: return (part.rows, box.maxX - part.columns.lastPosition)
            }
        }
    }

    /// How far outside a side the discs cover without a break: up to the height of the notches
    /// where neighbouring discs part. Above it no two border discs overlap.
    private func solidHeight(
        _ lines: [(along: PaperSteps, depth: Double)],
        radius: Double,
        period: Double
    ) -> Double {
        var height = 0.0
        // Neighbours within one line.
        for line in lines where line.along.indices.count > 1 && radius > period / 2 {
            height = max(height, (radius * radius - period * period / 4).squareRoot() - line.depth)
        }
        // Neighbours in two lines, which alternate half a period apart (isometric paper).
        if lines.count == 2 {
            let along = period / 2
            let inwards = lines[0].depth - lines[1].depth
            let distance = (along * along + inwards * inwards).squareRoot()
            if radius > distance / 2 {
                let half = (radius * radius - distance * distance / 4).squareRoot()
                height = max(height, half * along / distance - (lines[0].depth + lines[1].depth) / 2)
            }
        }
        return height
    }

    /// The union of discs that cover the whole box of centres: the box grown on each side by what
    /// is solid there, the rims of the border discs beyond that, and the discs at the corners.
    private func fillFused(_ field: PaperDotField) {
        let box = field.bounds
        let radius = field.radius
        var solid: [Side: Double] = [:]
        for side in Side.allCases {
            let alongX = side == .top || side == .bottom
            solid[side] = solidHeight(
                outermost(field, side), radius: radius, period: alongX ? field.periodX : field.periodY
            )
        }
        let top = solid[.top] ?? 0
        let bottom = solid[.bottom] ?? 0
        let left = solid[.left] ?? 0
        let right = solid[.right] ?? 0
        // One path, so where the two rectangles overlap there is no edge.
        context.addRect(CGRect(
            x: box.minX, y: box.minY - top,
            width: box.maxX - box.minX, height: box.maxY - box.minY + top + bottom
        ))
        context.addRect(CGRect(
            x: box.minX - left, y: box.minY,
            width: box.maxX - box.minX + left + right, height: box.maxY - box.minY
        ))
        context.fillPath()

        for side in Side.allCases {
            fillRims(field, side: side, solid: solid[side] ?? 0)
        }

        for firstColumn in [true, false] {
            for firstRow in [true, false] {
                // One path for the discs of a corner, which may overlap each other.
                for part in field.parts {
                    let x = firstColumn ? part.columns.firstPosition : part.columns.lastPosition
                    let y = firstRow ? part.rows.firstPosition : part.rows.lastPosition
                    context.addEllipse(in: CGRect(x: x - radius, y: y - radius, width: radius * 2, height: radius * 2))
                }
                context.fillPath()
            }
        }
    }

    /// The part of each border disc beyond the solid rectangle, reaching a little way into it so
    /// that the two meet without a seam. Cheap even for very large discs. The end discs of each
    /// line are left to the corners, so that no edge is painted twice.
    private func fillRims(_ field: PaperDotField, side: Side, solid: Double) {
        let box = field.bounds
        let radius = field.radius
        let alongX = side == .top || side == .bottom
        let outward: Double
        switch side {
        case .top: outward = -.pi / 2
        case .bottom: outward = .pi / 2
        case .left: outward = .pi
        case .right: outward = 0
        }
        let low = Double(alongX ? visible.minX : visible.minY) - radius - 1
        let high = Double(alongX ? visible.maxX : visible.maxY) + radius + 1

        var held = 0
        for line in outermost(field, side) {
            // Distance from a centre out to where the rim is cut off.
            let cut = line.depth + solid - 2
            guard cut < radius, let shown = line.along.indices(from: low, through: high) else { continue }
            let halfAngle = cut <= -radius ? Double.pi : acos(cut / radius)
            let ends = line.along.indices
            for index in shown where index != ends.lowerBound && index != ends.upperBound {
                let t = line.along.position(index)
                let centre: CGPoint
                switch side {
                case .top: centre = CGPoint(x: t, y: box.minY + line.depth)
                case .bottom: centre = CGPoint(x: t, y: box.maxY - line.depth)
                case .left: centre = CGPoint(x: box.minX + line.depth, y: t)
                case .right: centre = CGPoint(x: box.maxX - line.depth, y: t)
                }
                context.move(to: CGPoint(
                    x: Double(centre.x) + radius * cos(outward - halfAngle),
                    y: Double(centre.y) + radius * sin(outward - halfAngle)
                ))
                context.addArc(
                    center: centre,
                    radius: radius,
                    startAngle: outward - halfAngle,
                    endAngle: outward + halfAngle,
                    clockwise: false
                )
                context.closePath()
                held += 1
                if held == PaperCircles.perPath {
                    context.fillPath()
                    held = 0
                }
            }
        }
        if held > 0 { context.fillPath() }
    }

    // MARK: Pattern (finer than 0.55 pt only)

    /// The inside of a very crowded field: everything at least one radius within the box,
    /// where an endless lattice and this one look the same.
    private func fillPattern(_ field: PaperDotField, color: Rgba, exact: Bool) {
        let box = field.bounds
        // Core Graphics rounds a pattern that starts or ends between pixels. Starting on a whole
        // point avoids that for the origin, here and in a PDF.
        let anchorX = box.minX.rounded(.down)
        let anchorY = box.minY.rounded(.down)
        let (across, cellWidth) = Self.cell(period: field.periodX, wholePoints: !exact)
        let (down, cellHeight) = Self.cell(period: field.periodY, wholePoints: !exact)
        let size = CGSize(width: cellWidth, height: cellHeight)
        // The periods as they fit the cell: the true ones when `exact`, else within 0.3 %.
        let stepX = cellWidth / Double(across)
        let stepY = cellHeight / Double(down)
        let radius = field.radius

        // One cell's dots, including those that only reach in from the neighbouring cells.
        let cell = PaperPatternCell(color: color)
        var path = CGMutablePath()
        var held = 0
        for part in field.parts {
            // Every part starts at or after the anchor, so the phases are not negative.
            let phaseX = (part.columns.firstPosition - anchorX).truncatingRemainder(dividingBy: field.periodX)
            let phaseY = (part.rows.firstPosition - anchorY).truncatingRemainder(dividingBy: field.periodY)
            for j in -3...(down + 1) {
                let y = phaseY + Double(j) * stepY
                guard y > -radius, y < cellHeight + radius else { continue }
                for i in -3...(across + 1) {
                    let x = phaseX + Double(i) * stepX
                    guard x > -radius, x < cellWidth + radius else { continue }
                    path.addEllipse(in: CGRect(x: x - radius, y: y - radius, width: radius * 2, height: radius * 2))
                    held += 1
                    if held == PaperCircles.perPath {
                        cell.paths.append(path)
                        path = CGMutablePath()
                        held = 0
                    }
                }
            }
        }
        if held > 0 { cell.paths.append(path) }

        var callbacks = CGPatternCallbacks(
            version: 0,
            drawPattern: { info, context in
                guard let info else { return }
                let cell = Unmanaged<PaperPatternCell>.fromOpaque(info).takeUnretainedValue()
                PaperPainter.setFill(cell.color, in: context)
                for path in cell.paths {
                    context.addPath(path)
                    context.fillPath()
                }
            },
            releaseInfo: { info in
                if let info { Unmanaged<PaperPatternCell>.fromOpaque(info).release() }
            }
        )
        let retained = Unmanaged.passRetained(cell)
        guard let space = CGColorSpace(patternBaseSpace: nil),
              let pattern = CGPattern(
                  info: retained.toOpaque(),
                  bounds: CGRect(origin: .zero, size: size),
                  matrix: CGAffineTransform(translationX: anchorX, y: anchorY).concatenating(context.ctm),
                  xStep: size.width,
                  yStep: size.height,
                  tiling: exact ? .noDistortion : .constantSpacingMinimalDistortion,
                  isColored: true,
                  callbacks: &callbacks
              ) else {
            retained.release()
            return
        }
        context.saveGState()
        context.setFillColorSpace(space)
        var alpha: CGFloat = 1
        context.setFillPattern(pattern, colorComponents: &alpha)
        context.fill(CGRect(
            x: box.minX + radius,
            y: box.minY + radius,
            width: box.maxX - box.minX - 2 * radius,
            height: box.maxY - box.minY - 2 * radius
        ))
        context.restoreGState()
    }

    /// How many periods make one pattern cell (24 points or more), and its length. The repeats
    /// are chosen to bring the length close to a whole number of points, which Core Graphics
    /// draws fastest. `wholePoints` rounds it there: such a cell is cheap at any density and
    /// reads back from a PDF as it was, at the price of a very slightly different period.
    private static func cell(period: Double, wholePoints: Bool) -> (repeats: Int, length: Double) {
        let fewest = max(1, Int((24 / period).rounded(.up)))
        func error(_ repeats: Int) -> Double {
            let length = Double(repeats) * period
            return abs(length - length.rounded()) / length
        }
        let candidates = fewest...(4 * fewest)
        let repeats = candidates.first { error($0) < 2e-4 } ?? candidates.min { error($0) < error($1) } ?? fewest
        let length = Double(repeats) * period
        return (repeats, wholePoints ? length.rounded() : length)
    }

    /// The dots whose discs reach outside the patterned inside: centres within two radii of
    /// the box's sides.
    private func fillBorderDots(_ field: PaperDotField) {
        let box = field.bounds
        let band = 2 * field.radius
        let reach = field.radius + 1
        var circles = PaperCircles(context: context, radius: field.radius)
        for part in field.parts {
            guard let columns = part.columns.indices(
                      from: Double(visible.minX) - reach, through: Double(visible.maxX) + reach
                  ),
                  let rows = part.rows.indices(
                      from: Double(visible.minY) - reach, through: Double(visible.maxY) + reach
                  ) else { continue }
            let left = part.columns.indices(from: box.minX, through: box.minX + band)
            let right = part.columns.indices(from: box.maxX - band, through: box.maxX)
            for j in rows {
                let y = part.rows.position(j)
                if y <= box.minY + band || y >= box.maxY - band {
                    for i in columns { circles.add(part.columns.position(i), y) }
                } else {
                    for side in [left, right] {
                        guard let side else { continue }
                        for i in side where columns.contains(i) { circles.add(part.columns.position(i), y) }
                    }
                }
            }
        }
        circles.flush()
    }
}

/// Fills circles a few to a path. Core Graphics slows down badly as one path gets crowded.
private struct PaperCircles {
    static let perPath = 8

    let context: CGContext
    let radius: Double
    private var held = 0

    init(context: CGContext, radius: Double) {
        self.context = context
        self.radius = radius
    }

    mutating func add(_ x: Double, _ y: Double) {
        context.addEllipse(in: CGRect(x: x - radius, y: y - radius, width: radius * 2, height: radius * 2))
        held += 1
        if held == Self.perPath { flush() }
    }

    mutating func flush() {
        if held > 0 { context.fillPath() }
        held = 0
    }
}

/// What the pattern's drawing callback needs.
private final class PaperPatternCell {
    let color: Rgba
    var paths: [CGPath] = []

    init(color: Rgba) {
        self.color = color
    }
}
