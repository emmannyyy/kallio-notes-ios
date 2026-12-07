// SPDX-License-Identifier: GPL-2.0-or-later
// Parts of this file were translated from Xournal++ (https://github.com/xournalpp/xournalpp)
// C++ to Swift and changed for Kallio Notes in 2026. Upstream source:
//   src/core/model/StrokeStyle.cpp
// Copyright (C) the Xournal++ authors. See NOTICE.md.

import Foundation

/// Port of `format/strokeXml.ts`. New stroke nodes use SaveHandler's attribute order.

private let namedDashes: [(String, [Double])] = [
    ("dash", [6, 3]),
    ("dashdot", [6, 3, 0.5, 3]),
    ("dot", [0.5, 3]),
]

public func formatLineStyle(_ dashes: [Double]) -> String? {
    if dashes.isEmpty { return nil }
    for (name, pattern) in namedDashes {
        if dashes.elementsEqual(pattern) { return name }
    }
    let body = dashes.map { String(format: "%.2f", $0) }.joined(separator: " ")
    return "cust: \(body)"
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

/// Nominal width, then every point width except the last (`NO_PRESSURE`).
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

/// `<stroke>` in the order SaveHandler writes: tool, ts, fn, color, width, fill, capStyle, style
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
