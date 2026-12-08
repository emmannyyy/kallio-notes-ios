import Foundation

/// Page point. Shared by geometry, ink tools, and edits.
public struct Pt: Equatable, Hashable, Sendable {
    public var x: Double
    public var y: Double

    public init(x: Double, y: Double) {
        self.x = x
        self.y = y
    }
}

public struct Box: Equatable, Hashable, Sendable {
    public var minX: Double
    public var minY: Double
    public var maxX: Double
    public var maxY: Double

    public init(minX: Double, minY: Double, maxX: Double, maxY: Double) {
        self.minX = minX
        self.minY = minY
        self.maxX = maxX
        self.maxY = maxY
    }
}

public struct TextSize: Equatable, Sendable {
    public var width: Double
    public var height: Double

    public init(width: Double, height: Double) {
        self.width = width
        self.height = height
    }
}

public typealias TextMeasure = (TextBox) -> TextSize
public typealias ImageMeasure = (ImageBox) -> (w: Double, h: Double)?

/// JavaScript `Math.round`: halves go towards +∞.
func jsRound(_ x: Double) -> Double {
    floor(x + 0.5)
}

public func boxContains(_ box: Box, _ x: Double, _ y: Double, slop: Double = 0) -> Bool {
    x >= box.minX - slop && x <= box.maxX + slop && y >= box.minY - slop && y <= box.maxY + slop
}

public func boxesIntersect(_ a: Box, _ b: Box) -> Bool {
    a.minX <= b.maxX && a.maxX >= b.minX && a.minY <= b.maxY && a.maxY >= b.minY
}

public func unionBox(_ boxes: [Box]) -> Box? {
    guard !boxes.isEmpty else { return nil }
    var minX = Double.infinity
    var minY = Double.infinity
    var maxX = -Double.infinity
    var maxY = -Double.infinity
    for box in boxes {
        minX = min(minX, box.minX)
        minY = min(minY, box.minY)
        maxX = max(maxX, box.maxX)
        maxY = max(maxY, box.maxY)
    }
    return Box(minX: minX, minY: minY, maxX: maxX, maxY: maxY)
}

public func expandBox(_ box: Box, _ slop: Double) -> Box {
    Box(minX: box.minX - slop, minY: box.minY - slop, maxX: box.maxX + slop, maxY: box.maxY + slop)
}

func apply(_ matrix: Matrix, _ x: Double, _ y: Double) -> Pt {
    Pt(x: matrix.xx * x + matrix.xy * y + matrix.x, y: matrix.yx * x + matrix.yy * y + matrix.y)
}

func aabbOf(_ points: [Pt]) -> Box? {
    guard let first = points.first else { return nil }
    var minX = first.x
    var minY = first.y
    var maxX = first.x
    var maxY = first.y
    for point in points.dropFirst() {
        minX = min(minX, point.x)
        minY = min(minY, point.y)
        maxX = max(maxX, point.x)
        maxY = max(maxY, point.y)
    }
    return Box(minX: minX, minY: minY, maxX: maxX, maxY: maxY)
}

/// Half the widest point. Pressure strokes can be wider than their nominal width.
/// `bounds.maxWidth` already holds `max(width, largest positive z)`, so this does not walk the points.
public func strokeHalfWidth(_ stroke: Stroke) -> Double {
    max(stroke.bounds?.maxWidth ?? stroke.width, 0.8) / 2
}

/// The stroke's box, padded by its widest point all round.
public func strokeBox(_ stroke: Stroke) -> Box? {
    guard let bounds = stroke.bounds else { return nil }
    let radius = max(0.2, strokeHalfWidth(stroke))
    return Box(
        minX: bounds.minX - radius,
        minY: bounds.minY - radius,
        maxX: bounds.maxX + radius,
        maxY: bounds.maxY + radius
    )
}

public func textBox(_ box: TextBox, measure: TextMeasure) -> Box? {
    let size = measure(box)
    let width = max(size.width, 0)
    let height = max(size.height, 0)
    return aabbOf([
        apply(box.matrix, 0, 0),
        apply(box.matrix, width, 0),
        apply(box.matrix, width, height),
        apply(box.matrix, 0, height),
    ])
}

/// PNG IHDR size. Xournal++ uses this as `natural_size` for a PNG teximage.
public func pngSize(_ bytes: Data) -> (w: Int, h: Int)? {
    guard bytes.count >= 24 else { return nil }
    guard bytes[0] == 0x89, bytes[1] == 0x50, bytes[2] == 0x4E, bytes[3] == 0x47 else { return nil }
    let w = intBE(bytes, 16)
    let h = intBE(bytes, 20)
    guard w > 0, h > 0, w <= 20_000, h <= 20_000 else { return nil }
    return (w, h)
}

/// JPEG SOF size.
public func jpegSize(_ bytes: Data) -> (w: Int, h: Int)? {
    guard bytes.count >= 10, bytes[0] == 0xFF, bytes[1] == 0xD8 else { return nil }
    var i = 2
    while i + 8 < bytes.count {
        if bytes[i] != 0xFF {
            i += 1
            continue
        }
        let marker = bytes[i + 1]
        if marker == 0xD8 || marker == 0xD9 {
            i += 2
            continue
        }
        let len = (Int(bytes[i + 2]) << 8) | Int(bytes[i + 3])
        if marker == 0xC0 || marker == 0xC1 || marker == 0xC2 {
            let h = (Int(bytes[i + 5]) << 8) | Int(bytes[i + 6])
            let w = (Int(bytes[i + 7]) << 8) | Int(bytes[i + 8])
            if w > 0, h > 0, w <= 20_000, h <= 20_000 { return (w, h) }
            return nil
        }
        if len < 2 { return nil }
        i += 2 + len
    }
    return nil
}

public func imagePixelSize(_ box: ImageBox) -> (w: Double, h: Double)? {
    if let legacy = box.legacy, let w = legacy.naturalWidth, let h = legacy.naturalHeight, w > 0, h > 0 {
        return (w, h)
    }
    // A provided payload is already bytes: no base64 round trip.
    guard box.payload.isProvided || !box.payload.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
          let bytes = box.payload.decodedData() else { return nil }
    if let png = pngSize(bytes) { return (Double(png.w), Double(png.h)) }
    if let jpeg = jpegSize(bytes) { return (Double(jpeg.w), Double(jpeg.h)) }
    return nil
}

public func imageBox(_ box: ImageBox, imageSize: ImageMeasure? = nil) -> Box? {
    if let legacy = box.legacy, box.matrix == nil {
        return Box(minX: legacy.left, minY: legacy.top, maxX: legacy.right, maxY: legacy.bottom)
    }
    guard let matrix = box.matrix else { return nil }
    let natural = legacyNatural(box.legacy) ?? imageSize?(box) ?? imagePixelSize(box)
    guard let natural, natural.w > 0, natural.h > 0 else { return nil }
    return aabbOf([
        apply(matrix, 0, 0),
        apply(matrix, natural.w, 0),
        apply(matrix, natural.w, natural.h),
        apply(matrix, 0, natural.h),
    ])
}

public func elementBox(_ element: Element, measure: TextMeasure, imageSize: ImageMeasure? = nil) -> Box? {
    switch element {
    case .stroke(let stroke):
        return strokeBox(stroke)
    case .text(let box):
        return textBox(box, measure: measure)
    case .image(let box):
        return imageBox(box, imageSize: imageSize)
    case .unknown:
        return nil
    }
}

private func legacyNatural(_ frame: LegacyFrame?) -> (w: Double, h: Double)? {
    guard let frame, let w = frame.naturalWidth, let h = frame.naturalHeight, w > 0, h > 0 else { return nil }
    return (w, h)
}

private func intBE(_ data: Data, _ offset: Int) -> Int {
    (Int(data[offset]) << 24) | (Int(data[offset + 1]) << 16) | (Int(data[offset + 2]) << 8) | Int(data[offset + 3])
}
