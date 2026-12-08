import Foundation

// MARK: - Value types (spec §4)

/// A page entry: the layers and elements of one page.
public struct KPageContent: Equatable, Sendable {
    public var pageId: String
    public var layers: [KLayer]
    /// Raw bytes of fields this codec does not know, in the order they were read.
    public var unknown: Data

    public init(pageId: String = "", layers: [KLayer] = [], unknown: Data = Data()) {
        self.pageId = pageId
        self.layers = layers
        self.unknown = unknown
    }
}

public struct KLayer: Equatable, Sendable {
    public var id: UInt64
    public var name: String
    public var hidden: Bool
    public var elements: [KElement]
    public var unknown: Data

    public init(
        id: UInt64 = 0,
        name: String = "",
        hidden: Bool = false,
        elements: [KElement] = [],
        unknown: Data = Data()
    ) {
        self.id = id
        self.name = name
        self.hidden = hidden
        self.elements = elements
        self.unknown = unknown
    }
}

public struct KElement: Equatable, Sendable {
    public var id: UInt64
    public var body: KBody
    public var unknown: Data

    public init(id: UInt64 = 0, body: KBody = .none, unknown: Data = Data()) {
        self.id = id
        self.body = body
        self.unknown = unknown
    }
}

public enum KBody: Equatable, Sendable {
    case stroke(KStroke)
    case text(KText)
    case image(KImage)
    case foreign(KForeign)
    /// No known body field. An unknown body stays in `KElement.unknown`.
    case none
}

public struct KStroke: Equatable, Sendable {
    /// 0 pen, 1 highlighter, 2 eraser; other values are kept.
    public var tool: UInt32
    public var toolName: String
    /// 0xRRGGBBAA.
    public var color: UInt32
    /// Nominal width in millipoints.
    public var width: UInt32
    /// Absolute centipoints, `x0, y0, x1, y1, …`. The codec does the deltas.
    public var points: [Int32]
    /// Absolute millipoints, `n − 1` values. `nil` means no pressure.
    public var pressure: [Int32]?
    /// `nil` means no fill; otherwise the fill opacity 0…255.
    public var fill: UInt32?
    /// 0 round, 1 butt, 2 square.
    public var cap: UInt32
    public var dashes: [UInt32]
    public var shape: String
    public var xoppTs: String
    public var xoppFn: String
    public var unknown: Data

    public init(
        tool: UInt32 = 0,
        toolName: String = "",
        color: UInt32 = 0,
        width: UInt32 = 0,
        points: [Int32] = [],
        pressure: [Int32]? = nil,
        fill: UInt32? = nil,
        cap: UInt32 = 0,
        dashes: [UInt32] = [],
        shape: String = "",
        xoppTs: String = "",
        xoppFn: String = "",
        unknown: Data = Data()
    ) {
        self.tool = tool
        self.toolName = toolName
        self.color = color
        self.width = width
        self.points = points
        self.pressure = pressure
        self.fill = fill
        self.cap = cap
        self.dashes = dashes
        self.shape = shape
        self.xoppTs = xoppTs
        self.xoppFn = xoppFn
        self.unknown = unknown
    }
}

/// `page = M · local`; same order as `.xopp`: `xx yx xy yy x y`.
public struct KMatrix: Equatable, Sendable {
    public var xx: Double
    public var yx: Double
    public var xy: Double
    public var yy: Double
    public var x: Double
    public var y: Double

    public init(
        xx: Double = 1,
        yx: Double = 0,
        xy: Double = 0,
        yy: Double = 1,
        x: Double = 0,
        y: Double = 0
    ) {
        self.xx = xx
        self.yx = yx
        self.xy = xy
        self.yy = yy
        self.x = x
        self.y = y
    }

    public static let identity = KMatrix()
}

public struct KText: Equatable, Sendable {
    public var text: String
    public var font: String
    public var size: Double
    public var color: UInt32
    public var matrix: KMatrix
    public var wrap: Double?
    public var align: UInt32
    public var justify: Bool
    public var link: Bool
    public var url: String
    public var xoppTs: String
    public var xoppFn: String
    public var unknown: Data

    public init(
        text: String = "",
        font: String = "",
        size: Double = 0,
        color: UInt32 = 0,
        matrix: KMatrix = .identity,
        wrap: Double? = nil,
        align: UInt32 = 0,
        justify: Bool = false,
        link: Bool = false,
        url: String = "",
        xoppTs: String = "",
        xoppFn: String = "",
        unknown: Data = Data()
    ) {
        self.text = text
        self.font = font
        self.size = size
        self.color = color
        self.matrix = matrix
        self.wrap = wrap
        self.align = align
        self.justify = justify
        self.link = link
        self.url = url
        self.xoppTs = xoppTs
        self.xoppFn = xoppFn
        self.unknown = unknown
    }
}

public struct KFrame: Equatable, Sendable {
    public var left: Double
    public var top: Double
    public var right: Double
    public var bottom: Double
    public var naturalWidth: Double?
    public var naturalHeight: Double?
    public var unknown: Data

    public init(
        left: Double = 0,
        top: Double = 0,
        right: Double = 0,
        bottom: Double = 0,
        naturalWidth: Double? = nil,
        naturalHeight: Double? = nil,
        unknown: Data = Data()
    ) {
        self.left = left
        self.top = top
        self.right = right
        self.bottom = bottom
        self.naturalWidth = naturalWidth
        self.naturalHeight = naturalHeight
        self.unknown = unknown
    }
}

public struct KImage: Equatable, Sendable {
    public var asset: String
    public var matrix: KMatrix?
    public var frame: KFrame?
    public var latex: String?
    public var xoppAttachment: String
    public var unknown: Data

    public init(
        asset: String = "",
        matrix: KMatrix? = nil,
        frame: KFrame? = nil,
        latex: String? = nil,
        xoppAttachment: String = "",
        unknown: Data = Data()
    ) {
        self.asset = asset
        self.matrix = matrix
        self.frame = frame
        self.latex = latex
        self.xoppAttachment = xoppAttachment
        self.unknown = unknown
    }
}

public struct KForeign: Equatable, Sendable {
    public var format: String
    public var data: Data
    public var unknown: Data

    public init(format: String = "", data: Data = Data(), unknown: Data = Data()) {
        self.format = format
        self.data = data
        self.unknown = unknown
    }
}

// MARK: - Codec

public enum KallioPageCodec {
    /// Canonical encoding, spec §4.1.
    public static func encode(_ page: KPageContent) -> Data {
        Data(PageEncoder.pageBytes(page))
    }

    /// Decodes a page entry. Throws `KallioFormatError.corruptPage` on bad input.
    public static func decode(_ data: Data) throws -> KPageContent {
        try data.withUnsafeBytes { raw in
            var reader = KallioWireReader(raw)
            return try PageDecoder.page(&reader)
        }
    }
}

// MARK: - Encoding

@inline(__always)
private func cleanDouble(_ v: Double) -> Double {
    if !v.isFinite { return 0 }
    if v == 0 { return 0 }
    return v
}

@inline(__always)
private func clampedCoordinate(_ v: Int64) -> Int64 {
    if v > Int64(KallioQuant.limit) { return Int64(KallioQuant.limit) }
    if v < -Int64(KallioQuant.limit) { return -Int64(KallioQuant.limit) }
    return v
}

private enum PageEncoder {
    static func pageBytes(_ page: KPageContent) -> [UInt8] {
        var w = KallioWireWriter()
        if !page.pageId.isEmpty {
            w.stringField(1, page.pageId)
        }
        for layer in page.layers {
            w.messageField(2, layerBytes(layer))
        }
        w.out.append(contentsOf: page.unknown)
        return w.out
    }

    static func layerBytes(_ layer: KLayer) -> [UInt8] {
        var w = KallioWireWriter()
        if layer.id != 0 {
            w.fixed64Field(1, layer.id)
        }
        if !layer.name.isEmpty {
            w.stringField(2, layer.name)
        }
        if layer.hidden {
            w.boolField(3, true)
        }
        for element in layer.elements {
            w.messageField(4, elementBytes(element))
        }
        w.out.append(contentsOf: layer.unknown)
        return w.out
    }

    static func elementBytes(_ element: KElement) -> [UInt8] {
        var w = KallioWireWriter()
        if element.id != 0 {
            w.fixed64Field(1, element.id)
        }
        switch element.body {
        case .stroke(let stroke):
            w.messageField(2, strokeBytes(stroke))
        case .text(let text):
            w.messageField(3, textBytes(text))
        case .image(let image):
            w.messageField(4, imageBytes(image))
        case .foreign(let foreign):
            w.messageField(15, foreignBytes(foreign))
        case .none:
            break
        }
        w.out.append(contentsOf: element.unknown)
        return w.out
    }

    static func strokeBytes(_ stroke: KStroke) -> [UInt8] {
        var w = KallioWireWriter()
        if stroke.tool != 0 {
            w.uint32Field(1, stroke.tool)
        }
        if !stroke.toolName.isEmpty {
            w.stringField(2, stroke.toolName)
        }
        if stroke.color != 0 {
            w.fixed32Field(3, stroke.color)
        }
        if stroke.width != 0 {
            w.uint32Field(4, stroke.width)
        }
        w.packedField(5, packedSint32(xyDeltas(stroke.points)))
        if let pressure = stroke.pressure {
            w.packedField(6, packedSint32(pressureDeltas(pressure)))
        }
        if let fill = stroke.fill {
            w.uint32Field(7, fill)
        }
        if stroke.cap != 0 {
            w.uint32Field(8, stroke.cap)
        }
        w.packedField(9, packedUInt32(stroke.dashes))
        if !stroke.shape.isEmpty {
            w.stringField(10, stroke.shape)
        }
        if !stroke.xoppTs.isEmpty {
            w.stringField(11, stroke.xoppTs)
        }
        if !stroke.xoppFn.isEmpty {
            w.stringField(12, stroke.xoppFn)
        }
        w.out.append(contentsOf: stroke.unknown)
        return w.out
    }

    static func matrixBytes(_ matrix: KMatrix) -> [UInt8] {
        var w = KallioWireWriter()
        let values = [matrix.xx, matrix.yx, matrix.xy, matrix.yy, matrix.x, matrix.y]
        for (index, value) in values.enumerated() {
            let cleaned = cleanDouble(value)
            if cleaned != 0 {
                w.doubleField(index + 1, cleaned)
            }
        }
        return w.out
    }

    static func textBytes(_ text: KText) -> [UInt8] {
        var w = KallioWireWriter()
        if !text.text.isEmpty {
            w.stringField(1, text.text)
        }
        if !text.font.isEmpty {
            w.stringField(2, text.font)
        }
        let size = cleanDouble(text.size)
        if size != 0 {
            w.doubleField(3, size)
        }
        if text.color != 0 {
            w.fixed32Field(4, text.color)
        }
        // Always written, even as the empty identity message.
        w.messageField(5, matrixBytes(text.matrix))
        if let wrap = text.wrap {
            w.doubleField(6, cleanDouble(wrap))
        }
        if text.align != 0 {
            w.uint32Field(7, text.align)
        }
        if text.justify {
            w.boolField(8, true)
        }
        if text.link {
            w.boolField(9, true)
        }
        if !text.url.isEmpty {
            w.stringField(10, text.url)
        }
        if !text.xoppTs.isEmpty {
            w.stringField(11, text.xoppTs)
        }
        if !text.xoppFn.isEmpty {
            w.stringField(12, text.xoppFn)
        }
        w.out.append(contentsOf: text.unknown)
        return w.out
    }

    static func frameBytes(_ frame: KFrame) -> [UInt8] {
        var w = KallioWireWriter()
        let edges = [frame.left, frame.top, frame.right, frame.bottom]
        for (index, edge) in edges.enumerated() {
            let cleaned = cleanDouble(edge)
            if cleaned != 0 {
                w.doubleField(index + 1, cleaned)
            }
        }
        if let width = frame.naturalWidth {
            w.doubleField(5, cleanDouble(width))
        }
        if let height = frame.naturalHeight {
            w.doubleField(6, cleanDouble(height))
        }
        w.out.append(contentsOf: frame.unknown)
        return w.out
    }

    static func imageBytes(_ image: KImage) -> [UInt8] {
        var w = KallioWireWriter()
        if !image.asset.isEmpty {
            w.stringField(1, image.asset)
        }
        if let matrix = image.matrix {
            w.messageField(2, matrixBytes(matrix))
        }
        if let frame = image.frame {
            w.messageField(3, frameBytes(frame))
        }
        if let latex = image.latex {
            w.stringField(4, latex)
        }
        if !image.xoppAttachment.isEmpty {
            w.stringField(5, image.xoppAttachment)
        }
        w.out.append(contentsOf: image.unknown)
        return w.out
    }

    static func foreignBytes(_ foreign: KForeign) -> [UInt8] {
        var w = KallioWireWriter()
        if !foreign.format.isEmpty {
            w.stringField(1, foreign.format)
        }
        if !foreign.data.isEmpty {
            w.bytesField(2, foreign.data)
        }
        w.out.append(contentsOf: foreign.unknown)
        return w.out
    }

    // MARK: Quantisation

    /// Absolute centipoints → the `xy` deltas, clamped to ±2^30 and computed in
    /// `Int64`. An odd trailing value is dropped.
    static func xyDeltas(_ points: [Int32]) -> [Int32] {
        let count = points.count & ~1
        var out: [Int32] = []
        out.reserveCapacity(count)
        var previousX: Int64 = 0
        var previousY: Int64 = 0
        var i = 0
        while i < count {
            let x = clampedCoordinate(Int64(points[i]))
            let y = clampedCoordinate(Int64(points[i + 1]))
            if i == 0 {
                out.append(Int32(x))
                out.append(Int32(y))
            } else {
                out.append(Int32(clamping: x - previousX))
                out.append(Int32(clamping: y - previousY))
            }
            previousX = x
            previousY = y
            i += 2
        }
        return out
    }

    /// Absolute millipoints → the `pressure` deltas, clamped to `[0, 2^30]`.
    static func pressureDeltas(_ values: [Int32]) -> [Int32] {
        var out: [Int32] = []
        out.reserveCapacity(values.count)
        var previous: Int64 = 0
        for (index, value) in values.enumerated() {
            var clamped = Int64(value)
            if clamped < 0 { clamped = 0 }
            if clamped > Int64(KallioQuant.limit) { clamped = Int64(KallioQuant.limit) }
            if index == 0 {
                out.append(Int32(clamped))
            } else {
                out.append(Int32(clamping: clamped - previous))
            }
            previous = clamped
        }
        return out
    }

    static func packedSint32(_ values: [Int32]) -> [UInt8] {
        var w = KallioWireWriter()
        w.out.reserveCapacity(values.count * 3)
        for value in values {
            w.varint(kallioZigzag(value))
        }
        return w.out
    }

    static func packedUInt32(_ values: [UInt32]) -> [UInt8] {
        var w = KallioWireWriter()
        w.out.reserveCapacity(values.count * 2)
        for value in values {
            w.varint(UInt64(value))
        }
        return w.out
    }
}

// MARK: - Decoding

@inline(__always)
private func expectWire(_ wire: UInt8, _ expected: UInt8, _ name: String) throws {
    guard wire == expected else {
        throw KallioFormatError.corruptPage("\(name): wire type \(wire), expected \(expected)")
    }
}

private enum PageDecoder {
    static func page(_ reader: inout KallioWireReader) throws -> KPageContent {
        var pageId = ""
        var layers: [KLayer] = []
        var unknown: [UInt8] = []
        while !reader.isAtEnd {
            let start = reader.pos
            let (field, wire) = try reader.readKey()
            switch field {
            case 1:
                try expectWire(wire, KallioWireType.lengthDelimited.rawValue, "page_id")
                pageId = try reader.readString()
            case 2:
                try expectWire(wire, KallioWireType.lengthDelimited.rawValue, "layers")
                let range = try reader.readLengthDelimitedRange()
                var sub = KallioWireReader(bytes: reader.bytes, pos: range.lowerBound, end: range.upperBound)
                layers.append(try layer(&sub))
            default:
                try reader.skipField(wire: wire)
                unknown.append(contentsOf: reader.bytes[start..<reader.pos])
            }
        }
        return KPageContent(pageId: pageId, layers: layers, unknown: Data(unknown))
    }

    static func layer(_ reader: inout KallioWireReader) throws -> KLayer {
        var id: UInt64 = 0
        var name = ""
        var hidden = false
        var elements: [KElement] = []
        var unknown: [UInt8] = []
        while !reader.isAtEnd {
            let start = reader.pos
            let (field, wire) = try reader.readKey()
            switch field {
            case 1:
                try expectWire(wire, KallioWireType.fixed64.rawValue, "layer.id")
                id = try reader.readFixed64()
            case 2:
                try expectWire(wire, KallioWireType.lengthDelimited.rawValue, "layer.name")
                name = try reader.readString()
            case 3:
                try expectWire(wire, KallioWireType.varint.rawValue, "layer.hidden")
                hidden = try reader.readVarint() != 0
            case 4:
                try expectWire(wire, KallioWireType.lengthDelimited.rawValue, "layer.elements")
                let range = try reader.readLengthDelimitedRange()
                var sub = KallioWireReader(bytes: reader.bytes, pos: range.lowerBound, end: range.upperBound)
                elements.append(try element(&sub))
            default:
                try reader.skipField(wire: wire)
                unknown.append(contentsOf: reader.bytes[start..<reader.pos])
            }
        }
        return KLayer(id: id, name: name, hidden: hidden, elements: elements, unknown: Data(unknown))
    }

    static func element(_ reader: inout KallioWireReader) throws -> KElement {
        var id: UInt64 = 0
        var body = KBody.none
        var unknown: [UInt8] = []
        while !reader.isAtEnd {
            let start = reader.pos
            let (field, wire) = try reader.readKey()
            switch field {
            case 1:
                try expectWire(wire, KallioWireType.fixed64.rawValue, "element.id")
                id = try reader.readFixed64()
            case 2, 3, 4, 15:
                try expectWire(wire, KallioWireType.lengthDelimited.rawValue, "element.body")
                let range = try reader.readLengthDelimitedRange()
                var sub = KallioWireReader(bytes: reader.bytes, pos: range.lowerBound, end: range.upperBound)
                switch field {
                case 2: body = .stroke(try stroke(&sub))
                case 3: body = .text(try text(&sub))
                case 4: body = .image(try image(&sub))
                default: body = .foreign(try foreign(&sub))
                }
            default:
                try reader.skipField(wire: wire)
                unknown.append(contentsOf: reader.bytes[start..<reader.pos])
            }
        }
        return KElement(id: id, body: body, unknown: Data(unknown))
    }

    static func stroke(_ reader: inout KallioWireReader) throws -> KStroke {
        var tool: UInt32 = 0
        var toolName = ""
        var color: UInt32 = 0
        var width: UInt32 = 0
        var xy: [Int32] = []
        var pressure: [Int32] = []
        var pressureSeen = false
        var fill: UInt32?
        var cap: UInt32 = 0
        var dashes: [UInt32] = []
        var shape = ""
        var xoppTs = ""
        var xoppFn = ""
        var unknown: [UInt8] = []
        while !reader.isAtEnd {
            let start = reader.pos
            let (field, wire) = try reader.readKey()
            switch field {
            case 1:
                try expectWire(wire, KallioWireType.varint.rawValue, "stroke.tool")
                tool = UInt32(truncatingIfNeeded: try reader.readVarint())
            case 2:
                try expectWire(wire, KallioWireType.lengthDelimited.rawValue, "stroke.tool_name")
                toolName = try reader.readString()
            case 3:
                try expectWire(wire, KallioWireType.fixed32.rawValue, "stroke.color")
                color = try reader.readFixed32()
            case 4:
                try expectWire(wire, KallioWireType.varint.rawValue, "stroke.width")
                width = UInt32(truncatingIfNeeded: try reader.readVarint())
            case 5:
                try readSint32Run(&reader, wire: wire, name: "stroke.xy", into: &xy)
            case 6:
                pressureSeen = true
                try readSint32Run(&reader, wire: wire, name: "stroke.pressure", into: &pressure)
            case 7:
                try expectWire(wire, KallioWireType.varint.rawValue, "stroke.fill")
                fill = UInt32(truncatingIfNeeded: try reader.readVarint())
            case 8:
                try expectWire(wire, KallioWireType.varint.rawValue, "stroke.cap")
                cap = UInt32(truncatingIfNeeded: try reader.readVarint())
            case 9:
                try readUInt32Run(&reader, wire: wire, name: "stroke.dashes", into: &dashes)
            case 10:
                try expectWire(wire, KallioWireType.lengthDelimited.rawValue, "stroke.shape")
                shape = try reader.readString()
            case 11:
                try expectWire(wire, KallioWireType.lengthDelimited.rawValue, "stroke.xopp_ts")
                xoppTs = try reader.readString()
            case 12:
                try expectWire(wire, KallioWireType.lengthDelimited.rawValue, "stroke.xopp_fn")
                xoppFn = try reader.readString()
            default:
                try reader.skipField(wire: wire)
                unknown.append(contentsOf: reader.bytes[start..<reader.pos])
            }
        }
        return KStroke(
            tool: tool,
            toolName: toolName,
            color: color,
            width: width,
            points: try absolutePoints(xy, name: "stroke.xy"),
            pressure: pressureSeen ? try absoluteScalars(pressure, name: "stroke.pressure") : nil,
            fill: fill,
            cap: cap,
            dashes: dashes,
            shape: shape,
            xoppTs: xoppTs,
            xoppFn: xoppFn,
            unknown: Data(unknown)
        )
    }

    static func matrix(_ reader: inout KallioWireReader) throws -> KMatrix {
        var values: [Double] = [0, 0, 0, 0, 0, 0]
        while !reader.isAtEnd {
            let (field, wire) = try reader.readKey()
            switch field {
            case 1, 2, 3, 4, 5, 6:
                try expectWire(wire, KallioWireType.fixed64.rawValue, "matrix")
                values[field - 1] = cleanDouble(try reader.readDouble())
            default:
                try reader.skipField(wire: wire)
            }
        }
        return KMatrix(
            xx: values[0],
            yx: values[1],
            xy: values[2],
            yy: values[3],
            x: values[4],
            y: values[5]
        )
    }

    static func text(_ reader: inout KallioWireReader) throws -> KText {
        var text = ""
        var font = ""
        var size: Double = 0
        var color: UInt32 = 0
        var matrix = KMatrix.identity
        var wrap: Double?
        var align: UInt32 = 0
        var justify = false
        var link = false
        var url = ""
        var xoppTs = ""
        var xoppFn = ""
        var unknown: [UInt8] = []
        while !reader.isAtEnd {
            let start = reader.pos
            let (field, wire) = try reader.readKey()
            switch field {
            case 1:
                try expectWire(wire, KallioWireType.lengthDelimited.rawValue, "text.text")
                text = try reader.readString()
            case 2:
                try expectWire(wire, KallioWireType.lengthDelimited.rawValue, "text.font")
                font = try reader.readString()
            case 3:
                try expectWire(wire, KallioWireType.fixed64.rawValue, "text.size")
                size = cleanDouble(try reader.readDouble())
            case 4:
                try expectWire(wire, KallioWireType.fixed32.rawValue, "text.color")
                color = try reader.readFixed32()
            case 5:
                try expectWire(wire, KallioWireType.lengthDelimited.rawValue, "text.matrix")
                let range = try reader.readLengthDelimitedRange()
                var sub = KallioWireReader(bytes: reader.bytes, pos: range.lowerBound, end: range.upperBound)
                matrix = try PageDecoder.matrix(&sub)
            case 6:
                try expectWire(wire, KallioWireType.fixed64.rawValue, "text.wrap")
                wrap = cleanDouble(try reader.readDouble())
            case 7:
                try expectWire(wire, KallioWireType.varint.rawValue, "text.align")
                align = UInt32(truncatingIfNeeded: try reader.readVarint())
            case 8:
                try expectWire(wire, KallioWireType.varint.rawValue, "text.justify")
                justify = try reader.readVarint() != 0
            case 9:
                try expectWire(wire, KallioWireType.varint.rawValue, "text.link")
                link = try reader.readVarint() != 0
            case 10:
                try expectWire(wire, KallioWireType.lengthDelimited.rawValue, "text.url")
                url = try reader.readString()
            case 11:
                try expectWire(wire, KallioWireType.lengthDelimited.rawValue, "text.xopp_ts")
                xoppTs = try reader.readString()
            case 12:
                try expectWire(wire, KallioWireType.lengthDelimited.rawValue, "text.xopp_fn")
                xoppFn = try reader.readString()
            default:
                try reader.skipField(wire: wire)
                unknown.append(contentsOf: reader.bytes[start..<reader.pos])
            }
        }
        return KText(
            text: text,
            font: font,
            size: size,
            color: color,
            matrix: matrix,
            wrap: wrap,
            align: align,
            justify: justify,
            link: link,
            url: url,
            xoppTs: xoppTs,
            xoppFn: xoppFn,
            unknown: Data(unknown)
        )
    }

    static func frame(_ reader: inout KallioWireReader) throws -> KFrame {
        var left: Double = 0
        var top: Double = 0
        var right: Double = 0
        var bottom: Double = 0
        var naturalWidth: Double?
        var naturalHeight: Double?
        var unknown: [UInt8] = []
        while !reader.isAtEnd {
            let start = reader.pos
            let (field, wire) = try reader.readKey()
            switch field {
            case 1:
                try expectWire(wire, KallioWireType.fixed64.rawValue, "frame.left")
                left = cleanDouble(try reader.readDouble())
            case 2:
                try expectWire(wire, KallioWireType.fixed64.rawValue, "frame.top")
                top = cleanDouble(try reader.readDouble())
            case 3:
                try expectWire(wire, KallioWireType.fixed64.rawValue, "frame.right")
                right = cleanDouble(try reader.readDouble())
            case 4:
                try expectWire(wire, KallioWireType.fixed64.rawValue, "frame.bottom")
                bottom = cleanDouble(try reader.readDouble())
            case 5:
                try expectWire(wire, KallioWireType.fixed64.rawValue, "frame.natural_width")
                naturalWidth = cleanDouble(try reader.readDouble())
            case 6:
                try expectWire(wire, KallioWireType.fixed64.rawValue, "frame.natural_height")
                naturalHeight = cleanDouble(try reader.readDouble())
            default:
                try reader.skipField(wire: wire)
                unknown.append(contentsOf: reader.bytes[start..<reader.pos])
            }
        }
        return KFrame(
            left: left,
            top: top,
            right: right,
            bottom: bottom,
            naturalWidth: naturalWidth,
            naturalHeight: naturalHeight,
            unknown: Data(unknown)
        )
    }

    static func image(_ reader: inout KallioWireReader) throws -> KImage {
        var asset = ""
        var matrix: KMatrix?
        var frame: KFrame?
        var latex: String?
        var xoppAttachment = ""
        var unknown: [UInt8] = []
        while !reader.isAtEnd {
            let start = reader.pos
            let (field, wire) = try reader.readKey()
            switch field {
            case 1:
                try expectWire(wire, KallioWireType.lengthDelimited.rawValue, "image.asset")
                asset = try reader.readString()
            case 2:
                try expectWire(wire, KallioWireType.lengthDelimited.rawValue, "image.matrix")
                let range = try reader.readLengthDelimitedRange()
                var sub = KallioWireReader(bytes: reader.bytes, pos: range.lowerBound, end: range.upperBound)
                matrix = try PageDecoder.matrix(&sub)
            case 3:
                try expectWire(wire, KallioWireType.lengthDelimited.rawValue, "image.frame")
                let range = try reader.readLengthDelimitedRange()
                var sub = KallioWireReader(bytes: reader.bytes, pos: range.lowerBound, end: range.upperBound)
                frame = try PageDecoder.frame(&sub)
            case 4:
                try expectWire(wire, KallioWireType.lengthDelimited.rawValue, "image.latex")
                latex = try reader.readString()
            case 5:
                try expectWire(wire, KallioWireType.lengthDelimited.rawValue, "image.xopp_attachment")
                xoppAttachment = try reader.readString()
            default:
                try reader.skipField(wire: wire)
                unknown.append(contentsOf: reader.bytes[start..<reader.pos])
            }
        }
        return KImage(
            asset: asset,
            matrix: matrix,
            frame: frame,
            latex: latex,
            xoppAttachment: xoppAttachment,
            unknown: Data(unknown)
        )
    }

    static func foreign(_ reader: inout KallioWireReader) throws -> KForeign {
        var format = ""
        var data = Data()
        var unknown: [UInt8] = []
        while !reader.isAtEnd {
            let start = reader.pos
            let (field, wire) = try reader.readKey()
            switch field {
            case 1:
                try expectWire(wire, KallioWireType.lengthDelimited.rawValue, "foreign.format")
                format = try reader.readString()
            case 2:
                try expectWire(wire, KallioWireType.lengthDelimited.rawValue, "foreign.data")
                data = try reader.readBytes()
            default:
                try reader.skipField(wire: wire)
                unknown.append(contentsOf: reader.bytes[start..<reader.pos])
            }
        }
        return KForeign(format: format, data: data, unknown: Data(unknown))
    }

    // MARK: Repeated scalars

    /// Accepts one packed run, several packed runs, or unpacked values, in any order.
    static func readSint32Run(
        _ reader: inout KallioWireReader,
        wire: UInt8,
        name: String,
        into out: inout [Int32]
    ) throws {
        switch wire {
        case 0:
            out.append(kallioUnzigzag(try reader.readVarint()))
        case 2:
            let range = try reader.readLengthDelimitedRange()
            out.reserveCapacity(out.count + range.count)
            var sub = KallioWireReader(bytes: reader.bytes, pos: range.lowerBound, end: range.upperBound)
            while !sub.isAtEnd {
                out.append(kallioUnzigzag(try sub.readVarint()))
            }
        default:
            throw KallioFormatError.corruptPage("\(name): wire type \(wire) not allowed for a repeated field")
        }
    }

    static func readUInt32Run(
        _ reader: inout KallioWireReader,
        wire: UInt8,
        name: String,
        into out: inout [UInt32]
    ) throws {
        switch wire {
        case 0:
            out.append(UInt32(truncatingIfNeeded: try reader.readVarint()))
        case 2:
            let range = try reader.readLengthDelimitedRange()
            out.reserveCapacity(out.count + range.count)
            var sub = KallioWireReader(bytes: reader.bytes, pos: range.lowerBound, end: range.upperBound)
            while !sub.isAtEnd {
                out.append(UInt32(truncatingIfNeeded: try sub.readVarint()))
            }
        default:
            throw KallioFormatError.corruptPage("\(name): wire type \(wire) not allowed for a repeated field")
        }
    }

    /// `xy` deltas → absolute values by running sums in `Int64`. A sum outside
    /// `Int32` is a corrupt page. An odd trailing value is dropped.
    static func absolutePoints(_ deltas: [Int32], name: String) throws -> [Int32] {
        var out: [Int32] = []
        out.reserveCapacity(deltas.count)
        var x: Int64 = 0
        var y: Int64 = 0
        var i = 0
        while i + 1 < deltas.count {
            x += Int64(deltas[i])
            y += Int64(deltas[i + 1])
            guard x >= Int64(Int32.min), x <= Int64(Int32.max),
                  y >= Int64(Int32.min), y <= Int64(Int32.max) else {
                throw KallioFormatError.corruptPage("\(name): running sum outside the signed 32-bit range")
            }
            out.append(Int32(x))
            out.append(Int32(y))
            i += 2
        }
        return out
    }

    /// `pressure` deltas → absolute values by a running sum in `Int64`.
    static func absoluteScalars(_ deltas: [Int32], name: String) throws -> [Int32] {
        var out: [Int32] = []
        out.reserveCapacity(deltas.count)
        var value: Int64 = 0
        for delta in deltas {
            value += Int64(delta)
            guard value >= Int64(Int32.min), value <= Int64(Int32.max) else {
                throw KallioFormatError.corruptPage("\(name): running sum outside the signed 32-bit range")
            }
            out.append(Int32(value))
        }
        return out
    }
}
