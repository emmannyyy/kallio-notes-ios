// SPDX-License-Identifier: GPL-2.0-or-later
// Parts of this file were translated from Xournal++ (https://github.com/xournalpp/xournalpp)
// C++ to Swift and changed for Kallio Notes in 2026. Upstream source:
//   src/core/control/xojfile/SaveHandler.cpp
// Copyright (C) the Xournal++ authors. See NOTICE.md.

import Foundation

/// Port of `format/elementXml.ts`. New nodes use the attribute order Xournal++ `SaveHandler` writes.
/// An unchanged element is never passed through here: the tree serializer writes its original node.

private let matrixEpsilon = 1e-8

private func near(_ a: Double, _ b: Double) -> Bool {
    abs(a - b) < matrixEpsilon
}

/// `SaveHandler::isMatrixHomogeneousScaling`. Fileversion 4 stores this as `x`, `y` and a scaled size.
func isHomogeneousScaling(_ matrix: Matrix) -> Bool {
    near(matrix.yx, 0) && near(matrix.xy, 0) && near(matrix.xx, matrix.yy) && matrix.xx > 0
}

/// `SaveHandler::isMatrixPositiveScaling`. An axis-aligned image can be stored as left/top/right/bottom.
func isPositiveScaling(_ matrix: Matrix) -> Bool {
    near(matrix.yx, 0) && near(matrix.xy, 0) && matrix.xx > 0 && matrix.yy > 0
}

func formatMatrix(_ matrix: Matrix) -> String {
    [matrix.xx, matrix.yx, matrix.xy, matrix.yy, matrix.x, matrix.y]
        .map(formatXoppNumber)
        .joined(separator: " ")
}

public func textToNode(_ box: TextBox) -> XmlElement {
    if box.kind == .link { return linkToNode(box) }
    var attrs: [XmlAttr] = [XmlAttr(name: "font", value: box.font)]
    if isHomogeneousScaling(box.matrix) {
        // Plain scale + move stays the web's `x`/`y` form, byte for byte.
        attrs.append(XmlAttr(name: "size", value: formatXoppNumber(box.matrix.xx * box.size)))
        attrs.append(XmlAttr(name: "x", value: formatXoppNumber(box.matrix.x)))
        attrs.append(XmlAttr(name: "y", value: formatXoppNumber(box.matrix.y)))
    } else {
        // Rotated or non-uniform: `matrix` for 1.3, plus legacy `x`/`y` so Xournal++ 1.2
        // does not abort (docs/DECISIONS.md). `size` stays the unscaled font size.
        attrs.append(XmlAttr(name: "size", value: formatXoppNumber(box.size)))
        attrs.append(XmlAttr(name: "x", value: formatXoppNumber(box.matrix.x)))
        attrs.append(XmlAttr(name: "y", value: formatXoppNumber(box.matrix.y)))
        attrs.append(XmlAttr(name: "matrix", value: formatMatrix(box.matrix)))
    }
    attrs.append(XmlAttr(name: "color", value: formatXoppColor(box.color, alpha: 0xff)))
    if let wrap = box.wrap {
        attrs.append(XmlAttr(name: "wrap", value: formatXoppNumber(wrap)))
    }
    if box.align != .left {
        attrs.append(XmlAttr(name: "align", value: box.align.rawValue))
    }
    if box.justify {
        attrs.append(XmlAttr(name: "justify", value: "true"))
    }
    if let ts = box.ts { attrs.append(XmlAttr(name: "ts", value: ts)) }
    if let fn = box.fn { attrs.append(XmlAttr(name: "fn", value: fn)) }
    return XmlElement(name: "text", attrs: attrs, children: [.text(XmlText(box.text))])
}

private func linkToNode(_ box: TextBox) -> XmlElement {
    var attrs: [XmlAttr] = [
        XmlAttr(name: "align", value: box.align.rawValue),
        XmlAttr(name: "font", value: box.font),
        XmlAttr(name: "size", value: formatXoppNumber(box.size)),
        XmlAttr(name: "matrix", value: formatMatrix(box.matrix)),
        XmlAttr(name: "color", value: formatXoppColor(box.color, alpha: 0xff)),
    ]
    if let url = box.url {
        attrs.append(XmlAttr(name: "url", value: url))
    }
    return XmlElement(name: "link", attrs: attrs, children: [.text(XmlText(box.text))])
}

private func naturalSize(_ frame: LegacyFrame?) -> (w: Double, h: Double)? {
    guard let frame, let w = frame.naturalWidth, let h = frame.naturalHeight else { return nil }
    return (w, h)
}

private func boxAttrs(
    left: Double,
    top: Double,
    right: Double,
    bottom: Double,
    natural: (w: Double, h: Double)?
) -> [XmlAttr] {
    var attrs: [XmlAttr] = [
        XmlAttr(name: "left", value: formatXoppNumber(left)),
        XmlAttr(name: "top", value: formatXoppNumber(top)),
        XmlAttr(name: "right", value: formatXoppNumber(right)),
        XmlAttr(name: "bottom", value: formatXoppNumber(bottom)),
    ]
    if let natural, natural.w > 0, natural.h > 0 {
        attrs.append(XmlAttr(
            name: "natural_size",
            value: "\(formatXoppNumber(natural.w)) \(formatXoppNumber(natural.h))"
        ))
    }
    return attrs
}

public func imageToNode(_ box: ImageBox) -> XmlElement {
    var attrs: [XmlAttr] = []
    if box.kind == .teximage {
        attrs.append(XmlAttr(name: "text", value: box.latex ?? ""))
    }
    let natural = naturalSize(box.legacy)
    if let matrix = box.matrix, isPositiveScaling(matrix), let natural, natural.w > 0, natural.h > 0 {
        let left = matrix.x
        let top = matrix.y
        attrs.append(contentsOf: boxAttrs(
            left: left,
            top: top,
            right: left + matrix.xx * natural.w,
            bottom: top + matrix.yy * natural.h,
            natural: natural
        ))
    } else if let matrix = box.matrix {
        // Rotated or mirrored: `matrix` for 1.3, plus the frame of its bounding box so 1.2 can open the file.
        // A PNG or JPEG payload supplies the pixel size when the legacy frame does not.
        let frameNatural = natural ?? imagePixelSize(box)
        if let frameNatural, frameNatural.w > 0, frameNatural.h > 0,
           let frame = aabbOf([
               apply(matrix, 0, 0), apply(matrix, frameNatural.w, 0),
               apply(matrix, frameNatural.w, frameNatural.h), apply(matrix, 0, frameNatural.h),
           ]) {
            attrs.append(contentsOf: boxAttrs(
                left: frame.minX, top: frame.minY, right: frame.maxX, bottom: frame.maxY, natural: frameNatural
            ))
        }
        attrs.append(XmlAttr(name: "matrix", value: formatMatrix(matrix)))
    } else if let legacy = box.legacy {
        attrs.append(contentsOf: boxAttrs(
            left: legacy.left,
            top: legacy.top,
            right: legacy.right,
            bottom: legacy.bottom,
            natural: natural
        ))
    }
    var children = payloadNodes(box.payload)
    if let path = box.attachment {
        children.append(.element(XmlElement(
            name: "attachment",
            attrs: [XmlAttr(name: "path", value: path)]
        )))
    }
    return XmlElement(name: box.kind.rawValue, attrs: attrs, children: children)
}

/// The payload's own text nodes, cloned. Never reads `.text`: a source range stays a range,
/// and several ranges are written one after another (the same bytes as one joined string).
private func payloadNodes(_ payload: PayloadRef) -> [XmlNode] {
    if payload.textNodes.isEmpty {
        return [.text(XmlText(""))]
    }
    return payload.textNodes.map { .text($0.clone()) }
}

public func elementToNode(_ element: Element) -> XmlElement {
    switch element {
    case .stroke(let stroke):
        return strokeToNode(stroke)
    case .text(let box):
        return textToNode(box)
    case .image(let box):
        return imageToNode(box)
    case .unknown(_, let node):
        return cloneElement(node)
    }
}
