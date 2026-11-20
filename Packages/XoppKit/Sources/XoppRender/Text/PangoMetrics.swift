import CoreText
import Foundation

struct PangoLineMetrics {
    var ascent: Double
    var lineH: Double
}

/// Typographic ascender / descender / leading as a fraction of the em.
/// Pango's Core Text backend uses these and places the first baseline at `ceil(ascender)`.
/// The table is `render/text.ts`.
enum PangoMetrics {
    private struct Vertical {
        var asc: Double
        var desc: Double
        var lead: Double
    }

    private static let helvetica = Vertical(asc: 0.77001953, desc: 0.22998047, lead: 0)
    private static let arial = Vertical(asc: 0.90527344, desc: 0.21191406, lead: 0.03271484)
    private static let verdana = Vertical(asc: 1.00537109, desc: 0.20996094, lead: 0)
    private static let bradley = Vertical(asc: 0.8500061, desc: 0.39900208, lead: 0)
    private static let times = Vertical(asc: 0.89111328, desc: 0.21630859, lead: 0.04248047)

    static func vertical(for family: String) -> (asc: Double, desc: Double, lead: Double)? {
        let key = family.lowercased()
        let row: Vertical?
        if key == "sans" || key == "sans-serif" || key == "helvetica" || key.hasPrefix("helvetica") {
            row = helvetica
        } else if key == "liberation sans" || key == "nimbus sans" {
            row = helvetica
        } else if key == "arial" || key.hasPrefix("arial") {
            row = arial
        } else if key.hasPrefix("verdana") {
            row = verdana
        } else if key.hasPrefix("bradley hand") {
            row = bradley
        } else if key == "serif" || key.hasPrefix("times") {
            row = times
        } else {
            row = nil
        }
        guard let row else { return nil }
        return (row.asc, row.desc, row.lead)
    }

    /// Baseline and line height for a known family. Nil when the family is not in the table.
    static func lineMetrics(family: String, fontPx: Double) -> PangoLineMetrics? {
        guard let vert = vertical(for: family) else { return nil }
        let ascent = vert.asc * fontPx
        let descent = vert.desc * fontPx
        let lead = vert.lead * fontPx
        return PangoLineMetrics(
            ascent: ceil(ascent - 1e-6),
            lineH: max(1, ascent + descent + lead)
        )
    }

    /// Same rule as the table: ceil the ascender, and keep the leading in the line height.
    static func fontMetrics(_ font: CTFont) -> PangoLineMetrics {
        let ascent = Double(CTFontGetAscent(font))
        let descent = Double(CTFontGetDescent(font))
        let leading = Double(CTFontGetLeading(font))
        return PangoLineMetrics(
            ascent: ceil(ascent - 1e-6),
            lineH: max(1, ascent + descent + leading)
        )
    }
}
