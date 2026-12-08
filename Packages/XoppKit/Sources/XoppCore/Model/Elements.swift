import Foundation

public struct StrokePoint: Hashable, Sendable {
    public var x: Double
    public var y: Double
    /// Width at this point. `-1` (`noPressure`) means no width: the last point of a pressure stroke, or every point of one without pressure.
    public var z: Double

    public init(x: Double, y: Double, z: Double) {
        self.x = x
        self.y = y
        self.z = z
    }
}

/// Axis-aligned box of a stroke's points, not its ink. Computed once: a committed stroke is never mutated.
/// `maxWidth` is the widest the ink gets (`width`, or the largest positive point width). Tile culling
/// grows the box by half of this.
public struct StrokeBounds: Equatable, Sendable {
    public var minX: Double
    public var minY: Double
    public var maxX: Double
    public var maxY: Double
    public var maxWidth: Double

    public init(minX: Double, minY: Double, maxX: Double, maxY: Double, maxWidth: Double) {
        self.minX = minX
        self.minY = minY
        self.maxX = maxX
        self.maxY = maxY
        self.maxWidth = maxWidth
    }
}

public enum CapStyle: String, Hashable, Sendable {
    case round
    case butt
    case square
}

public enum Align: String, Hashable, Sendable {
    case left
    case center
    case right
}

public enum TextKind: String, Hashable, Sendable {
    case text
    case link
}

public enum ImageKind: String, Hashable, Sendable {
    case image
    case teximage
}

/// Immutable once committed. `bounds` is fixed in `init` because nothing mutates the points.
public final class Stroke: Equatable, Sendable {
    public let tool: String
    public let color: Rgba
    public let width: Double
    public let points: [StrokePoint]
    /// `-1` means no fill. Otherwise `0...255`.
    public let fill: Int
    public let cap: CapStyle
    public let dashes: [Double]
    public let fn: String?
    public let ts: String?
    /// Shape edit hint (SHP-16): `line|arrow|darrow|poly|ellipse|curve`, written as the optional
    /// `kshape` attribute. Xournal++ ignores it; kept as read (unknown values too) and written back.
    public let kshape: String?
    /// Point box, computed once in `init`. Empty strokes have none.
    public let bounds: StrokeBounds?
    /// Kept when the stroke is moved or restyled, new when it is copied or cut. Not part of `==`.
    public let id: UInt64

    public init(
        tool: String,
        color: Rgba,
        width: Double,
        points: [StrokePoint],
        fill: Int = -1,
        cap: CapStyle = .round,
        dashes: [Double] = [],
        fn: String? = nil,
        ts: String? = nil,
        kshape: String? = nil,
        id: UInt64 = newElementId()
    ) {
        self.id = id
        self.tool = tool
        self.color = color
        self.width = width
        self.points = points
        self.fill = fill
        self.cap = cap
        self.dashes = dashes
        self.fn = fn
        self.ts = ts
        self.kshape = kshape
        let box: StrokeBounds?
        if let first = points.first {
            var minX = first.x
            var minY = first.y
            var maxX = first.x
            var maxY = first.y
            var widest = width.isFinite ? width : 0
            if first.z.isFinite && first.z > widest { widest = first.z }
            for point in points.dropFirst() {
                if point.x < minX { minX = point.x }
                if point.y < minY { minY = point.y }
                if point.x > maxX { maxX = point.x }
                if point.y > maxY { maxY = point.y }
                if point.z.isFinite && point.z > widest { widest = point.z }
            }
            box = StrokeBounds(minX: minX, minY: minY, maxX: maxX, maxY: maxY, maxWidth: widest)
        } else {
            box = nil
        }
        self.bounds = box
    }

    public static func == (lhs: Stroke, rhs: Stroke) -> Bool {
        lhs === rhs || (
            lhs.tool == rhs.tool
                && lhs.color == rhs.color
                && lhs.width == rhs.width
                && lhs.points == rhs.points
                && lhs.fill == rhs.fill
                && lhs.cap == rhs.cap
                && lhs.dashes == rhs.dashes
                && lhs.fn == rhs.fn
                && lhs.ts == rhs.ts
                && lhs.kshape == rhs.kshape
        )
    }
}

public final class TextBox: Sendable {
    public let kind: TextKind
    public let font: String
    public let size: Double
    public let color: Rgba
    public let matrix: Matrix
    public let text: String
    public let wrap: Double?
    public let align: Align
    public let justify: Bool
    public let url: String?
    public let fn: String?
    public let ts: String?
    public let id: UInt64

    public init(
        kind: TextKind,
        font: String,
        size: Double,
        color: Rgba,
        matrix: Matrix,
        text: String,
        wrap: Double? = nil,
        align: Align = .left,
        justify: Bool = false,
        url: String? = nil,
        fn: String? = nil,
        ts: String? = nil,
        id: UInt64 = newElementId()
    ) {
        self.id = id
        self.kind = kind
        self.font = font
        self.size = size
        self.color = color
        self.matrix = matrix
        self.text = text
        self.wrap = wrap
        self.align = align
        self.justify = justify
        self.url = url
        self.fn = fn
        self.ts = ts
    }
}

public struct LegacyFrame: Hashable, Sendable {
    public var left: Double
    public var top: Double
    public var right: Double
    public var bottom: Double
    public var naturalWidth: Double?
    public var naturalHeight: Double?

    public init(
        left: Double,
        top: Double,
        right: Double,
        bottom: Double,
        naturalWidth: Double? = nil,
        naturalHeight: Double? = nil
    ) {
        self.left = left
        self.top = top
        self.right = right
        self.bottom = bottom
        self.naturalWidth = naturalWidth
        self.naturalHeight = naturalHeight
    }
}

/// Points at the base64 text nodes. Reading bytes does not copy them into a `String`
/// and does not mutate the nodes, so this is safe to hand to a background decode.
/// `text`'s setter on those nodes is main-thread only.
public final class PayloadRef: @unchecked Sendable {
    /// Direct text children, in order. Empty when the image has no inline payload.
    public let textNodes: [XmlText]
    private let provider: (@Sendable () -> Data?)?

    public init(_ textNode: XmlText) {
        self.textNodes = [textNode]
        self.provider = nil
    }

    public init(textNodes: [XmlText]) {
        self.textNodes = textNodes
        self.provider = nil
    }

    /// A payload whose bytes come from elsewhere (a `.kallio` asset). `textNodes` is empty.
    /// The provider is called on every read; the caller caches.
    public init(provider: @escaping @Sendable () -> Data?) {
        self.textNodes = []
        self.provider = provider
    }

    /// True when made with `init(provider:)`.
    public var isProvided: Bool { provider != nil }

    public var textNode: XmlText? { textNodes.first }

    /// Joined payload, whitespace preserved. Does not cache a copy on a source range.
    public var text: String {
        if let provider { return provider()?.base64EncodedString() ?? "" }
        if textNodes.count == 1 { return textNodes[0].text }
        if textNodes.isEmpty { return "" }
        return textNodes.map(\.text).joined()
    }

    /// Base64-decoded payload. A source range is decoded from those bytes
    /// (whitespace skipped) and is not copied into a `String`.
    public func decodedData() -> Data? {
        if let provider { return provider() ?? Data() }
        if textNodes.isEmpty { return Data() }
        if textNodes.count == 1, textNodes[0].holdsSourceRange {
            return textNodes[0].withSourceBytes { buffer in
                guard let base = buffer.baseAddress, buffer.count > 0 else { return Data() }
                let view = Data(
                    bytesNoCopy: UnsafeMutableRawPointer(mutating: base),
                    count: buffer.count,
                    deallocator: .none
                )
                return decodeBase64Payload(view) ?? Data()
            }
        }
        var raw = Data()
        for node in textNodes {
            if let chunk = node.withSourceBytes({ Data($0) }) {
                raw.append(chunk)
            } else {
                raw.append(contentsOf: node.text.utf8)
            }
        }
        return decodeBase64Payload(raw)
    }
}

/// Base64, skipping ASCII whitespace. Empty input is empty output.
func decodeBase64Payload(_ data: Data) -> Data? {
    if data.isEmpty { return Data() }
    var onlySpace = true
    for byte in data {
        if byte != 32 && byte != 9 && byte != 10 && byte != 13 && byte != 12 {
            onlySpace = false
            break
        }
    }
    if onlySpace { return Data() }
    return Data(base64Encoded: data, options: .ignoreUnknownCharacters)
}

public final class ImageBox: Sendable {
    public let kind: ImageKind
    public let matrix: Matrix?
    public let legacy: LegacyFrame?
    public let payload: PayloadRef
    public let latex: String?
    public let attachment: String?
    public let id: UInt64

    public init(
        kind: ImageKind,
        matrix: Matrix?,
        legacy: LegacyFrame?,
        payload: PayloadRef,
        latex: String? = nil,
        attachment: String? = nil,
        id: UInt64 = newElementId()
    ) {
        self.id = id
        self.kind = kind
        self.matrix = matrix
        self.legacy = legacy
        self.payload = payload
        self.latex = latex
        self.attachment = attachment
    }
}

public enum Element {
    case stroke(Stroke)
    case text(TextBox)
    case image(ImageBox)
    case unknown(name: String, node: XmlElement)

    public var kind: String {
        switch self {
        case .stroke:
            return "stroke"
        case .text(let box):
            return box.kind.rawValue
        case .image(let box):
            return box.kind.rawValue
        case .unknown:
            return "unknown"
        }
    }

    public var stroke: Stroke? {
        if case .stroke(let stroke) = self { return stroke }
        return nil
    }

    /// The element's id; nil for `.unknown`.
    public var id: UInt64? {
        switch self {
        case .stroke(let stroke):
            return stroke.id
        case .text(let box):
            return box.id
        case .image(let box):
            return box.id
        case .unknown:
            return nil
        }
    }

    /// The same element with another id (a new object with every other field equal).
    /// `.unknown` is returned as is.
    public func withId(_ id: UInt64) -> Element {
        switch self {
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
                kshape: stroke.kshape,
                id: id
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
                ts: box.ts,
                id: id
            ))
        case .image(let box):
            return .image(ImageBox(
                kind: box.kind,
                matrix: box.matrix,
                legacy: box.legacy,
                payload: box.payload,
                latex: box.latex,
                attachment: box.attachment,
                id: id
            ))
        case .unknown:
            return self
        }
    }
}
