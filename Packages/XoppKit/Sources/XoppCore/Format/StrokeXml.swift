// SPDX-License-Identifier: GPL-2.0-or-later
// Copyright (C) 2026 The Kallio Notes authors.
// Clean-room implementation of `formatLineStyle` from the behaviour spec format-bits.md (see CLEANROOM.md). The rest of this file is the owner's existing code.

import Foundation

/// `<stroke>` nodes for `.xopp` files, in the attribute order desktop Xournal++ writes.

/// The `.xopp` `style` attribute for a dash pattern (page points), or nil for a solid stroke.
public func formatLineStyle(_ dashes: [Double]) -> String? {
    switch dashes {
    case []:
        return nil
    // Named styles need the exact numbers; a near miss is a custom pattern.
    case [6, 3]:
        return "dash"
    case [6, 3, 0.5, 3]:
        return "dashdot"
    case [0.5, 3]:
        return "dot"
    default:
        // No locale argument, so the decimal point is always "." and nothing is grouped.
        let lengths = dashes.map { String(format: "%.2f", $0) }
        return "cust: " + lengths.joined(separator: " ")
    }
}

public func formatXoppColor(_ color: Rgba, alpha: Int) -> String {
    func hex(_ n: Int) -> String {
        let byte = max(0, min(255, n))
        return String(format: "%02x", byte)
    }
    return "#\(hex(Int(color.r)))\(hex(Int(color.g)))\(hex(Int(color.b)))\(hex(alpha))"
}

public func strokeHasPressure(_ stroke: Stroke) -> Bool {
    !stroke.points.isEmpty && stroke.points[0].z != noPressure
}

/// Nominal width, then every point width except the last (which has no width).
public func formatStrokeWidth(_ stroke: Stroke) -> String {
    if !strokeHasPressure(stroke) { return formatXoppNumber(stroke.width) }
    var parts = [formatXoppNumber(stroke.width)]
    if stroke.points.count > 1 {
        for point in stroke.points.dropLast() {
            parts.append(formatXoppNumber(point.z))
        }
    }
    return parts.joined(separator: " ")
}

/// `<stroke>` in the attribute order desktop Xournal++ writes: tool, ts, fn, color, width, fill, capStyle, style
/// (then Kallio's optional `kshape` hint).
/// Highlighter alpha is forced to `0x7f`; other tools to `0xff`.
public func strokeToNode(_ stroke: Stroke) -> XmlElement {
    let alpha = stroke.tool == "highlighter" ? 0x7f : 0xff
    var attrs: [XmlAttr] = [XmlAttr(name: "tool", value: stroke.tool)]
    if let ts = stroke.ts { attrs.append(XmlAttr(name: "ts", value: ts)) }
    if let fn = stroke.fn { attrs.append(XmlAttr(name: "fn", value: fn)) }
    attrs.append(XmlAttr(name: "color", value: formatXoppColor(stroke.color, alpha: alpha)))
    attrs.append(XmlAttr(name: "width", value: formatStrokeWidth(stroke)))
    if stroke.fill != -1 { attrs.append(XmlAttr(name: "fill", value: String(stroke.fill))) }
    attrs.append(XmlAttr(name: "capStyle", value: stroke.cap.rawValue))
    if let style = formatLineStyle(stroke.dashes) {
        attrs.append(XmlAttr(name: "style", value: style))
    }
    // Shape edit hint (SHP-16): last, so Xournal++'s own attribute order is unchanged before it.
    if let kshape = stroke.kshape, !kshape.isEmpty { attrs.append(XmlAttr(name: "kshape", value: kshape)) }
    let text = stroke.points.map { "\(formatXoppNumber($0.x)) \(formatXoppNumber($0.y))" }.joined(separator: " ")
    return XmlElement(name: "stroke", attrs: attrs, children: [.text(XmlText(text))])
}

/// The `<stroke>` node as XML text, for the debug bridge.
public func strokeXML(_ stroke: Stroke) -> String {
    String(decoding: serializeElement(strokeToNode(stroke)), as: UTF8.self)
}
