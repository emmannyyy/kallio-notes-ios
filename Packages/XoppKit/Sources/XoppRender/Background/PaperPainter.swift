// SPDX-License-Identifier: GPL-2.0-or-later
// Copyright (C) 2026 The Kallio Notes authors.
// Clean-room implementation from the behaviour spec paper.md (see CLEANROOM.md).

import CoreGraphics
import Foundation
import XoppCore

/// Solid (non-PDF, non-image) paper backgrounds. The context is y-down, in page points.
enum PaperPainter {
    /// Paint a page of `width` × `height` points: the paper colour, then the style's lines or dots.
    /// `style` is the `.xopp` background `style` attribute ("plain", "ruled", "lined", "graph",
    /// "dotted", "staves", "isograph", "isodotted"; anything else is plain).
    /// `config` is the `.xopp` background `config` attribute (comma-separated `key=value` pairs, may be empty).
    static func draw(
        width: Double,
        height: Double,
        color: Rgba,
        style: String,
        config: String,
        in context: CGContext
    ) {
        guard width.isFinite, height.isFinite, width > 0, height > 0 else { return }

        // The current path is not part of the saved graphics state, so it is carried over by hand.
        let callersPath = context.path
        context.saveGState()
        defer {
            context.restoreGState()
            context.beginPath()
            if let callersPath { context.addPath(callersPath) }
        }
        context.beginPath()
        context.setLineDash(phase: 0, lengths: [])

        setFill(opaque(color), in: context)
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))

        guard let kind = PaperStyle(rawValue: style), kind != .plain else { return }
        let sheet = PaperSheet(
            width: width,
            height: height,
            paper: opaque(color),
            config: PaperConfig(config),
            ink: PaperInk(context: context)
        )
        switch kind {
        case .plain: break
        case .ruled: sheet.drawRuled()
        case .lined: sheet.drawLined()
        case .graph: sheet.drawGraph()
        case .dotted: sheet.drawDotted()
        case .staves: sheet.drawStaves()
        case .isograph: sheet.drawIsometricGrid()
        case .isodotted: sheet.drawIsometricDots()
        }
    }

    static func setFill(_ color: Rgba, in context: CGContext) {
        context.setFillColor(
            red: CGFloat(color.r) / 255,
            green: CGFloat(color.g) / 255,
            blue: CGFloat(color.b) / 255,
            alpha: CGFloat(color.a) / 255
        )
    }
}

/// The `style` names, matched exactly.
private enum PaperStyle: String {
    case plain, ruled, lined, graph, dotted, staves, isograph, isodotted
}

/// What every ruling needs: the page, its settings and somewhere to put the ink.
struct PaperSheet {
    let width: Double
    let height: Double
    let paper: Rgba
    let config: PaperConfig
    let ink: PaperInk

    private var isLight: Bool { XoppCore.isLight(paper) }

    /// The ruling colour: `f1` on light paper, `af1` on dark paper.
    func rulingColor(light: Rgba, dark: Rgba) -> Rgba {
        isLight ? config.color("f1", fallback: light) : config.color("af1", fallback: dark)
    }

    /// The ruling colour for dots, which alone keep its alpha. Dots only ever lie on the flat
    /// paper, so the mix with it is the picture: opaque, painted "once" however dots overlap.
    /// Nil when the dots are fully transparent.
    func dotColor(light: Rgba, dark: Rgba) -> Rgba? {
        let ruling = rulingColor(light: light, dark: dark)
        guard ruling.a > 0 else { return nil }
        let alpha = Int(ruling.a)
        func mix(_ ink: UInt8, _ under: UInt8) -> UInt8 {
            UInt8((Int(ink) * alpha + Int(under) * (255 - alpha) + 127) / 255)
        }
        return Rgba(r: mix(ruling.r, paper.r), g: mix(ruling.g, paper.g), b: mix(ruling.b, paper.b))
    }

    /// The margin-line colour: `f2` on light paper, `af2` on dark paper.
    func marginColor(light: Rgba, dark: Rgba) -> Rgba {
        isLight ? config.color("f2", fallback: light) : config.color("af2", fallback: dark)
    }
}
