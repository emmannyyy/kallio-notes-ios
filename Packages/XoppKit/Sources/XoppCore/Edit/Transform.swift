import Foundation

/// Copies, moves, scales and rotates elements. Port of `edit/transform.ts`.

public func cloneElement(_ element: Element) -> Element {
    switch element {
    case .stroke(let stroke):
        return .stroke(Stroke(
            tool: stroke.tool,
            color: stroke.color,
            width: stroke.width,
            points: stroke.points,
            fill: stroke.fill,
            cap: stroke.cap,
            dashes: stroke.dashes,
            fn: stroke.fn,
            ts: stroke.ts,
            kshape: stroke.kshape
        ))
    case .text(let box):
        return .text(TextBox(
            kind: box.kind,
            font: box.font,
            size: box.size,
            color: box.color,
            matrix: box.matrix,
            text: box.text,
            wrap: box.wrap,
            align: box.align,
            justify: box.justify,
            url: box.url,
            fn: box.fn,
            ts: box.ts
        ))
    case .image(let box):
        return .image(ImageBox(
            kind: box.kind,
            matrix: box.matrix,
            legacy: box.legacy,
            payload: box.payload,
            latex: box.latex,
            attachment: box.attachment
        ))
    case .unknown:
        return element
    }
}

public func translateElement(_ element: Element, _ dx: Double, _ dy: Double) -> Element {
    switch element {
    case .stroke(let stroke):
        return .stroke(Stroke(
            tool: stroke.tool,
            color: stroke.color,
            width: stroke.width,
            points: stroke.points.map { StrokePoint(x: $0.x + dx, y: $0.y + dy, z: $0.z) },
            fill: stroke.fill,
            cap: stroke.cap,
            dashes: stroke.dashes,
            fn: stroke.fn,
            ts: stroke.ts,
            kshape: stroke.kshape,
            id: stroke.id
        ))
    case .text(let box):
        var matrix = box.matrix
        matrix.x += dx
        matrix.y += dy
        return .text(TextBox(
            kind: box.kind,
            font: box.font,
            size: box.size,
            color: box.color,
            matrix: matrix,
            text: box.text,
            wrap: box.wrap,
            align: box.align,
            justify: box.justify,
            url: box.url,
            fn: box.fn,
            ts: box.ts,
            id: box.id
        ))
    case .image(let box):
        var matrix = box.matrix
        var legacy = box.legacy
        if matrix != nil {
            matrix!.x += dx
            matrix!.y += dy
        } else if legacy != nil {
            legacy!.left += dx
            legacy!.right += dx
            legacy!.top += dy
            legacy!.bottom += dy
        }
        return .image(ImageBox(
            kind: box.kind,
            matrix: matrix,
            legacy: legacy,
            payload: box.payload,
            latex: box.latex,
            attachment: box.attachment,
            id: box.id
        ))
    case .unknown(let name, let node):
        return .unknown(name: name, node: node)
    }
}

public func legacyImageMatrix(_ legacy: LegacyFrame, naturalW: Double, naturalH: Double) -> Matrix {
    let fw = legacy.right - legacy.left
    let fh = legacy.bottom - legacy.top
    let sx = naturalW != 0 ? fw / naturalW : 1
    let sy = naturalH != 0 ? fh / naturalH : 1
    return Matrix(xx: sx, yx: 0, xy: 0, yy: sy, x: legacy.left, y: legacy.top)
}

/// Fit an axis-aligned image or teximage into a new frame. Rotation is left alone.
public func resizeImage(_ element: Element, _ box: Box) -> Element? {
    guard case .image(let image) = element else { return nil }
    if let matrix = image.matrix, abs(matrix.yx) > 1e-6 || abs(matrix.xy) > 1e-6 { return nil }
    let natural = imagePixelSize(image)
        ?? legacyNaturalPair(image.legacy)
        ?? (w: max(1, box.maxX - box.minX), h: max(1, box.maxY - box.minY))
    return .image(ImageBox(
        kind: image.kind,
        matrix: nil,
        legacy: LegacyFrame(
            left: box.minX,
            top: box.minY,
            right: box.maxX,
            bottom: box.maxY,
            naturalWidth: natural.w,
            naturalHeight: natural.h
        ),
        payload: image.payload,
        latex: image.latex,
        attachment: image.attachment,
        id: image.id
    ))
}

public func recolorElement(_ element: Element, _ color: Rgba) -> Element? {
    switch element {
    case .stroke(let stroke):
        return .stroke(Stroke(
            tool: stroke.tool,
            color: Rgba(r: color.r, g: color.g, b: color.b, a: stroke.color.a),
            width: stroke.width,
            points: stroke.points,
            fill: stroke.fill,
            cap: stroke.cap,
            dashes: stroke.dashes,
            fn: stroke.fn,
            ts: stroke.ts,
            kshape: stroke.kshape,
            id: stroke.id
        ))
    case .text(let box):
        return .text(TextBox(
            kind: box.kind,
            font: box.font,
            size: box.size,
            color: Rgba(r: color.r, g: color.g, b: color.b, a: box.color.a),
            matrix: box.matrix,
            text: box.text,
            wrap: box.wrap,
            align: box.align,
            justify: box.justify,
            url: box.url,
            fn: box.fn,
            ts: box.ts,
            id: box.id
        ))
    default:
        return nil
    }
}

/// `outer` applied after `inner`.
public func composeMatrix(_ outer: Matrix, _ inner: Matrix) -> Matrix {
    Matrix(
        xx: outer.xx * inner.xx + outer.xy * inner.yx,
        yx: outer.yx * inner.xx + outer.yy * inner.yx,
        xy: outer.xx * inner.xy + outer.xy * inner.yy,
        yy: outer.yx * inner.xy + outer.yy * inner.yy,
        x: outer.xx * inner.x + outer.xy * inner.y + outer.x,
        y: outer.yx * inner.x + outer.yy * inner.y + outer.y
    )
}

public func rotationAbout(_ cx: Double, _ cy: Double, _ angle: Double) -> Matrix {
    let c = cos(angle)
    let s = sin(angle)
    return Matrix(
        xx: c,
        yx: s,
        xy: -s,
        yy: c,
        x: cx - c * cx + s * cy,
        y: cy - s * cx - c * cy
    )
}

public func scaleAbout(_ ax: Double, _ ay: Double, _ s: Double) -> Matrix {
    Matrix(xx: s, yx: 0, xy: 0, yy: s, x: ax - s * ax, y: ay - s * ay)
}

public func scaleMatrix(_ ax: Double, _ ay: Double, _ sx: Double, _ sy: Double) -> Matrix {
    Matrix(xx: sx, yx: 0, xy: 0, yy: sy, x: ax - sx * ax, y: ay - sy * ay)
}

private func imageMatrix(_ box: ImageBox) -> Matrix? {
    if let matrix = box.matrix { return matrix }
    guard let legacy = box.legacy, let natural = imagePixelSize(box) else { return nil }
    return legacyImageMatrix(legacy, naturalW: natural.w, naturalH: natural.h)
}

public func transformElement(_ element: Element, _ t: Matrix) -> Element? {
    switch element {
    case .unknown:
        return nil
    case .stroke(let stroke):
        return .stroke(Stroke(
            tool: stroke.tool,
            color: stroke.color,
            width: stroke.width,
            points: stroke.points.map {
                StrokePoint(
                    x: t.xx * $0.x + t.xy * $0.y + t.x,
                    y: t.yx * $0.x + t.yy * $0.y + t.y,
                    z: $0.z
                )
            },
            fill: stroke.fill,
            cap: stroke.cap,
            dashes: stroke.dashes,
            fn: stroke.fn,
            ts: stroke.ts,
            kshape: stroke.kshape,
            id: stroke.id
        ))
    case .text(let box):
        return .text(TextBox(
            kind: box.kind,
            font: box.font,
            size: box.size,
            color: box.color,
            matrix: composeMatrix(t, box.matrix),
            text: box.text,
            wrap: box.wrap,
            align: box.align,
            justify: box.justify,
            url: box.url,
            fn: box.fn,
            ts: box.ts,
            id: box.id
        ))
    case .image(let box):
        guard let matrix = imageMatrix(box) else { return nil }
        let natural = imagePixelSize(box)
        var legacy = box.legacy
        if legacy != nil, let natural {
            legacy = LegacyFrame(
                left: legacy!.left,
                top: legacy!.top,
                right: legacy!.right,
                bottom: legacy!.bottom,
                naturalWidth: natural.w,
                naturalHeight: natural.h
            )
        }
        return .image(ImageBox(
            kind: box.kind,
            matrix: composeMatrix(t, matrix),
            legacy: legacy,
            payload: box.payload,
            latex: box.latex,
            attachment: box.attachment,
            id: box.id
        ))
    }
}

public func rotateElement(_ element: Element, _ cx: Double, _ cy: Double, _ angle: Double) -> Element? {
    transformElement(element, rotationAbout(cx, cy, angle))
}

public func isRotatedImage(_ element: Element) -> Bool {
    guard case .image(let box) = element, let matrix = box.matrix else { return false }
    return abs(matrix.yx) > 1e-6 || abs(matrix.xy) > 1e-6
}

public func setStrokeWidth(_ element: Element, _ width: Double) -> Element? {
    guard case .stroke(let stroke) = element, width > 0 else { return nil }
    let factor = stroke.width > 0 ? width / stroke.width : 1
    return .stroke(Stroke(
        tool: stroke.tool,
        color: stroke.color,
        width: width,
        points: stroke.points.map { point in
            point.z > 0 ? StrokePoint(x: point.x, y: point.y, z: point.z * factor) : point
        },
        fill: stroke.fill,
        cap: stroke.cap,
        dashes: stroke.dashes,
        fn: stroke.fn,
        ts: stroke.ts,
        kshape: stroke.kshape,
        id: stroke.id
    ))
}

public func setTextSize(_ element: Element, _ size: Double) -> Element? {
    guard case .text(let box) = element, size > 0 else { return nil }
    return .text(TextBox(
        kind: box.kind,
        font: box.font,
        size: size,
        color: box.color,
        matrix: box.matrix,
        text: box.text,
        wrap: box.wrap,
        align: box.align,
        justify: box.justify,
        url: box.url,
        fn: box.fn,
        ts: box.ts,
        id: box.id
    ))
}

public struct ScaleOptions: Sendable {
    public var keepWidth: Bool

    public init(keepWidth: Bool = false) {
        self.keepWidth = keepWidth
    }
}

public func scaleElement(
    _ element: Element,
    _ sx: Double,
    _ sy: Double,
    _ ax: Double,
    _ ay: Double,
    options: ScaleOptions = ScaleOptions()
) -> Element? {
    guard sx > 0, sy > 0, sx.isFinite, sy.isFinite else { return nil }
    if case .unknown = element { return nil }
    let even = abs(sx - sy) <= 1e-9 * max(sx, sy)
    switch element {
    case .stroke(let stroke):
        let w = options.keepWidth ? 1.0 : sqrt(sx * sy)
        return .stroke(Stroke(
            tool: stroke.tool,
            color: stroke.color,
            width: stroke.width * w,
            points: stroke.points.map {
                StrokePoint(
                    x: ax + ($0.x - ax) * sx,
                    y: ay + ($0.y - ay) * sy,
                    z: $0.z > 0 ? $0.z * w : $0.z
                )
            },
            fill: stroke.fill,
            cap: stroke.cap,
            dashes: stroke.dashes,
            fn: stroke.fn,
            ts: stroke.ts,
            kshape: stroke.kshape,
            id: stroke.id
        ))
    case .text(let box):
        var matrix = box.matrix
        matrix.x = ax + (matrix.x - ax) * sx
        matrix.y = ay + (matrix.y - ay) * sy
        var size = box.size
        var wrap = box.wrap
        if even { size = size * sx }
        else if wrap != nil { wrap = wrap! * sx }
        if even, wrap != nil { wrap = wrap! * sx }
        return .text(TextBox(
            kind: box.kind,
            font: box.font,
            size: size,
            color: box.color,
            matrix: matrix,
            text: box.text,
            wrap: wrap,
            align: box.align,
            justify: box.justify,
            url: box.url,
            fn: box.fn,
            ts: box.ts,
            id: box.id
        ))
    case .image:
        if !isRotatedImage(element), case .image(let box) = element, let legacy = box.legacy, box.matrix == nil {
            return resizeImage(element, Box(
                minX: ax + (legacy.left - ax) * sx,
                minY: ay + (legacy.top - ay) * sy,
                maxX: ax + (legacy.right - ax) * sx,
                maxY: ay + (legacy.bottom - ay) * sy
            ))
        }
        return transformElement(element, scaleMatrix(ax, ay, sx, sy))
    case .unknown:
        return nil
    }
}

private func legacyNaturalPair(_ frame: LegacyFrame?) -> (w: Double, h: Double)? {
    guard let frame, let w = frame.naturalWidth, let h = frame.naturalHeight else { return nil }
    return (w, h)
}
