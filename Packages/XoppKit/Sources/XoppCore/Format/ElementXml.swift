// SPDX-License-Identifier: GPL-2.0-or-later
// Copyright (C) 2026 The Kallio Notes authors.
// Clean-room implementation of `isHomogeneousScaling`, `isPositiveScaling`, `textToNode` and `imageToNode` from the behaviour spec format-bits.md (see CLEANROOM.md). The rest of this file is the owner's existing code.

import Foundation

/// `.xopp` nodes for text, link and image elements. New nodes use the attribute order desktop Xournal++ writes.
/// An unchanged element is never passed through here: the tree serializer writes its original node.

/// Two matrix entries count as equal when they differ by strictly less than this.
private let matrixTolerance = 1e-8

private func nearlyEqual(_ a: Double, _ b: Double) -> Bool {
    abs(a - b) < matrixTolerance
}

/// True when the matrix is a uniform, positive scale plus a move (no rotation, shear or mirror).
func isHomogeneousScaling(_ matrix: Matrix) -> Bool {
    // The sign is taken from `xx` alone, as the format rule states it.
    nearlyEqual(matrix.yx, 0) && nearlyEqual(matrix.xy, 0)
        && nearlyEqual(matrix.xx, matrix.yy) && matrix.xx > 0
}

/// True when the matrix scales each axis by a positive factor plus a move (no rotation, shear or mirror).
func isPositiveScaling(_ matrix: Matrix) -> Bool {
    nearlyEqual(matrix.yx, 0) && nearlyEqual(matrix.xy, 0) && matrix.xx > 0 && matrix.yy > 0
}

func formatMatrix(_ matrix: Matrix) -> String {
    [matrix.xx, matrix.yx, matrix.xy, matrix.yy, matrix.x, matrix.y]
        .map(formatXoppNumber)
        .joined(separator: " ")
}

/// The `<text>` node for a text box (a link box is written as `<link>` by `linkToNode`).
public func textToNode(_ box: TextBox) -> XmlElement {
    if box.kind == .link { return linkToNode(box) }

    // A uniform scale folds into the font size. Anything else needs the full matrix.
    let foldsIntoSize = isHomogeneousScaling(box.matrix)
    let size = foldsIntoSize ? box.matrix.xx * box.size : box.size

    // `x` and `y` are always written: Xournal++ 1.2 cannot open a text without them.
    var attrs: [XmlAttr] = [
        XmlAttr(name: "font", value: box.font),
        XmlAttr(name: "size", value: formatXoppNumber(size)),
        XmlAttr(name: "x", value: formatXoppNumber(box.matrix.x)),
        XmlAttr(name: "y", value: formatXoppNumber(box.matrix.y)),
    ]
    if !foldsIntoSize {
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
    if let ts = box.ts {
        attrs.append(XmlAttr(name: "ts", value: ts))
    }
    if let fn = box.fn {
        attrs.append(XmlAttr(name: "fn", value: fn))
    }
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

/// The `<image>` or `<teximage>` node for an image box.
public func imageToNode(_ box: ImageBox) -> XmlElement {
    var attrs: [XmlAttr] = []
    if box.kind == .teximage {
        attrs.append(XmlAttr(name: "text", value: box.latex ?? ""))
    }
    attrs += imageGeometryAttrs(box)

    var children = payloadNodes(box.payload)
    if let path = box.attachment {
        children.append(.element(XmlElement(name: "attachment", attrs: [XmlAttr(name: "path", value: path)])))
    }
    return XmlElement(name: box.kind.rawValue, attrs: attrs, children: children)
}

/// Where an image sits: a frame, a matrix, both, or neither.
private func imageGeometryAttrs(_ box: ImageBox) -> [XmlAttr] {
    let stored = naturalSize(box.legacy)

    guard let matrix = box.matrix else {
        // No matrix: the old frame is copied as it is.
        guard let frame = box.legacy else { return [] }
        return boxAttrs(left: frame.left, top: frame.top, right: frame.right, bottom: frame.bottom, natural: stored)
    }

    // An upright scale of a known size is fully described by its frame.
    if isPositiveScaling(matrix), let size = stored, size.w > 0, size.h > 0 {
        return boxAttrs(
            left: matrix.x,
            top: matrix.y,
            right: matrix.x + matrix.xx * size.w,
            bottom: matrix.y + matrix.yy * size.h,
            natural: size
        )
    }

    // Otherwise the matrix places the image, and a bounding-box frame (when a size is known)
    // lets Xournal++ 1.2 open the file. A stored size wins even if unusable, so the payload
    // is only read when nothing is stored.
    var attrs: [XmlAttr] = []
    if let size = stored ?? imagePixelSize(box), size.w > 0, size.h > 0 {
        let corners = [
            apply(matrix, 0, 0),
            apply(matrix, size.w, 0),
            apply(matrix, size.w, size.h),
            apply(matrix, 0, size.h),
        ]
        if let bounds = aabbOf(corners) {
            attrs = boxAttrs(left: bounds.minX, top: bounds.minY, right: bounds.maxX, bottom: bounds.maxY, natural: size)
        }
    }
    attrs.append(XmlAttr(name: "matrix", value: formatMatrix(matrix)))
    return attrs
}

/// The payload's own text nodes, cloned. Never reads `.text`: a source range stays a range,
/// and several ranges are written one after another (the same bytes as one joined string).
/// A provided payload has no nodes, so its base64 is written.
private func payloadNodes(_ payload: PayloadRef) -> [XmlNode] {
    if payload.isProvided {
        return [.text(XmlText(payload.text))]
    }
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
