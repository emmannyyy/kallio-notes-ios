import Foundation
import KallioKit
import XoppCore

/// What a page entry holds that the model has no place for, put back on save (spec §7).
struct KallioElementExtra: Sendable {
    /// Unknown fields of `Element`.
    var element = Data()
    /// Unknown fields of the body (`Stroke`, `Text`, `Image` or `Foreign`).
    var body = Data()
    /// Unknown fields of an image's `Frame`.
    var frame = Data()
    /// Enum numbers outside the schema, each with the model value it was read as.
    var tool: (raw: UInt32, name: String, readAs: String)?
    var cap: UInt32?
    var align: UInt32?

    var isEmpty: Bool {
        element.isEmpty && body.isEmpty && frame.isEmpty && tool == nil && cap == nil && align == nil
    }
}

struct KallioUnknowns: Sendable {
    var pages: [String: Data] = [:]
    var layers: [UInt64: Data] = [:]
    var elements: [UInt64: KallioElementExtra] = [:]
}

/// The XML name of the node that carries an element this app cannot represent.
let kallioPlaceholderName = "kallio-element"

struct KallioPageError: Error, CustomStringConvertible {
    var description: String
}

/// Per-notebook state shared by the page loader and the saver. Main thread only (its `source` and
/// `assets` are thread-safe). It holds no page, so the pages that keep it as their loader make no cycle.
final class KallioSession: PageContentLoader {
    let source: KallioEntrySource
    let assets = KallioAssetStore()
    var unknowns = KallioUnknowns()
    /// Every layer and element id of the loaded and written pages.
    var seenIds = Set<UInt64>()
    /// Pages repaired on load: the next save writes them.
    var forced = Set<ObjectIdentifier>()
    /// The asset keys each page's images use, for pages loaded or written.
    var pageAssets: [ObjectIdentifier: Set<String>] = [:]
    /// Pages with an element whose asset use cannot be known.
    var unsureAssetPages = Set<ObjectIdentifier>()
    /// Ids of the `.unknown` nodes, which cannot carry one themselves. The node is kept alive.
    var opaqueIds: [ObjectIdentifier: (node: XmlElement, id: UInt64)] = [:]

    init(source: KallioEntrySource) {
        self.source = source
    }

    func loadLayers(for page: Page) throws -> [Layer] {
        let name = "pages/\(page.id).kpage"
        let content = try source.takePrefetched(name) ?? KallioPageCodec.decode(source.read(name))
        guard content.pageId == page.id else {
            throw KallioPageError(description: "\(name) belongs to page \(content.pageId)")
        }
        let key = ObjectIdentifier(page)
        if !content.unknown.isEmpty { unknowns.pages[page.id] = content.unknown }

        var stored = content.layers
        if stored.isEmpty {
            stored = [KLayer(id: 0)]
            forced.insert(key)
        }
        var used = Set<String>()
        var layers: [Layer] = []
        for var layer in stored {
            layer.id = claim(layer.id, page: key)
            if !layer.unknown.isEmpty { unknowns.layers[layer.id] = layer.unknown }
            var elements: [Element] = []
            var nodes: [XmlNode] = []
            elements.reserveCapacity(layer.elements.count)
            nodes.reserveCapacity(layer.elements.count)
            for var element in layer.elements {
                element.id = claim(element.id, page: key)
                if case .image(let image) = element.body, !image.asset.isEmpty { used.insert(image.asset) }
                let decoded = decode(element)
                if decoded.model.kind == "unknown", decoded.node.name == kallioPlaceholderName {
                    unsureAssetPages.insert(key)
                }
                elements.append(decoded.model)
                nodes.append(.element(decoded.node))
            }
            let attrs = layer.name.isEmpty ? [] : [XmlAttr(name: "name", value: layer.name)]
            layers.append(Layer(
                name: layer.name.isEmpty ? nil : layer.name,
                elements: elements,
                node: XmlElement(name: "layer", attrs: attrs, children: nodes),
                visible: !layer.hidden,
                id: layer.id
            ))
        }
        pageAssets[key] = used
        return layers
    }

    /// `id`, or a new one when it is 0 or already taken (the page then counts as changed).
    private func claim(_ id: UInt64, page: ObjectIdentifier) -> UInt64 {
        if id != 0, seenIds.insert(id).inserted { return id }
        var fresh = newElementId()
        while !seenIds.insert(fresh).inserted { fresh = newElementId() }
        forced.insert(page)
        return fresh
    }

    // MARK: - Elements

    private func decode(_ element: KElement) -> (model: Element, node: XmlElement) {
        var extra = KallioElementExtra(element: element.unknown)
        defer {
            if !extra.isEmpty { unknowns.elements[element.id] = extra }
        }
        switch element.body {
        case .stroke(let stored):
            extra.body = stored.unknown
            let stroke = strokeFromKallio(stored, id: element.id)
            if stored.tool > 2 { extra.tool = (stored.tool, stored.toolName, stroke.tool) }
            if stored.cap > 2 { extra.cap = stored.cap }
            let node = XmlElement(name: "stroke", deferred: {
                let made = strokeToNode(stroke)
                return (made.attrs, made.children)
            })
            return (.stroke(stroke), node)
        case .text(let stored):
            extra.body = stored.unknown
            if stored.align > 2 { extra.align = stored.align }
            let box = textFromKallio(stored, id: element.id)
            let node = XmlElement(name: box.kind.rawValue, deferred: {
                let made = textToNode(box)
                return (made.attrs, made.children)
            })
            return (.text(box), node)
        case .image(let stored):
            extra.body = stored.unknown
            extra.frame = stored.frame?.unknown ?? Data()
            let box = imageFromKallio(stored, id: element.id)
            let node = XmlElement(name: box.kind.rawValue, deferred: {
                let made = imageToNode(box)
                return (made.attrs, made.children)
            })
            return (.image(box), node)
        case .foreign(let stored):
            if stored.format == "xopp-xml", let root = try? parseXml(stored.data).root,
               root.name != kallioPlaceholderName {
                extra.body = stored.unknown
                opaqueIds[ObjectIdentifier(root)] = (root, element.id)
                return (.unknown(name: root.name, node: root), root)
            }
            return placeholder(element, extra: &extra)
        case .none:
            return placeholder(element, extra: &extra)
        }
    }

    /// An element kept as its own bytes: the codec has no element-level entry point, so it is stored
    /// as the only element of a page.
    private func placeholder(_ element: KElement, extra: inout KallioElementExtra) -> (Element, XmlElement) {
        // Everything, unknown fields included, is in the bytes.
        extra = KallioElementExtra()
        let wrapped = KPageContent(pageId: "", layers: [KLayer(id: 1, elements: [element])])
        let data = KallioPageCodec.encode(wrapped).base64EncodedString()
        let node = XmlElement(name: kallioPlaceholderName, attrs: [XmlAttr(name: "data", value: data)])
        opaqueIds[ObjectIdentifier(node)] = (node, element.id)
        return (.unknown(name: kallioPlaceholderName, node: node), node)
    }

    private func strokeFromKallio(_ stored: KStroke, id: UInt64) -> Stroke {
        let tool: String
        switch stored.tool {
        case 1: tool = "highlighter"
        case 2: tool = "eraser"
        default:
            // A name outside the enum is written with `tool` 0 and `toolName`.
            tool = stored.toolName.isEmpty ? "pen" : stored.toolName
        }
        var count = stored.points.count / 2
        if let pressure = stored.pressure, count > 0 {
            count = min(count, pressure.count + 1)
        }
        var points: [StrokePoint] = []
        points.reserveCapacity(count)
        for index in 0..<count {
            var z = noPressure
            if let pressure = stored.pressure, index < count - 1 {
                z = max(0, KallioQuant.fromMilli(pressure[index]))
            }
            points.append(StrokePoint(
                x: KallioQuant.fromCenti(stored.points[index * 2]),
                y: KallioQuant.fromCenti(stored.points[index * 2 + 1]),
                z: z
            ))
        }
        let cap: CapStyle
        switch stored.cap {
        case 1: cap = .butt
        case 2: cap = .square
        default: cap = .round
        }
        return Stroke(
            tool: tool,
            color: kallioColor(stored.color),
            width: KallioQuant.fromMilli(Int32(clamping: stored.width)),
            points: points,
            fill: stored.fill.map { Int(min($0, 255)) } ?? -1,
            cap: cap,
            dashes: stored.dashes.map { KallioQuant.fromMilli(Int32(clamping: $0)) },
            fn: stored.xoppFn.isEmpty ? nil : stored.xoppFn,
            ts: stored.xoppTs.isEmpty ? nil : stored.xoppTs,
            kshape: stored.shape.isEmpty ? nil : stored.shape,
            id: id
        )
    }

    private func textFromKallio(_ stored: KText, id: UInt64) -> TextBox {
        let align: Align
        switch stored.align {
        case 1: align = .center
        case 2: align = .right
        default: align = .left
        }
        let m = stored.matrix
        return TextBox(
            kind: stored.link ? .link : .text,
            font: stored.font.isEmpty ? "Sans" : stored.font,
            size: stored.size,
            color: kallioColor(stored.color),
            matrix: Matrix(xx: m.xx, yx: m.yx, xy: m.xy, yy: m.yy, x: m.x, y: m.y),
            text: stored.text,
            wrap: stored.wrap,
            align: align,
            justify: stored.justify,
            url: stored.url.isEmpty ? nil : stored.url,
            fn: stored.xoppFn.isEmpty ? nil : stored.xoppFn,
            ts: stored.xoppTs.isEmpty ? nil : stored.xoppTs,
            id: id
        )
    }

    private func imageFromKallio(_ stored: KImage, id: UInt64) -> ImageBox {
        let matrix = stored.matrix.map {
            Matrix(xx: $0.xx, yx: $0.yx, xy: $0.xy, yy: $0.yy, x: $0.x, y: $0.y)
        }
        let legacy = matrix == nil ? stored.frame.map {
            LegacyFrame(
                left: $0.left,
                top: $0.top,
                right: $0.right,
                bottom: $0.bottom,
                naturalWidth: $0.naturalWidth,
                naturalHeight: $0.naturalHeight
            )
        } : nil
        let payload: PayloadRef
        if let path = assets.asset(stored.asset)?.path {
            let source = source
            payload = PayloadRef(provider: { (try? source.read(path)) ?? Data() })
        } else {
            payload = PayloadRef(provider: { Data() })
        }
        // Keeps the reference even when the asset cannot be read, and saves hashing it again.
        assets.remember(payload, key: stored.asset)
        return ImageBox(
            kind: stored.latex != nil ? .teximage : .image,
            matrix: matrix,
            legacy: legacy,
            payload: payload,
            latex: stored.latex,
            attachment: stored.xoppAttachment.isEmpty ? nil : stored.xoppAttachment,
            id: id
        )
    }
}

// MARK: - Backgrounds

func kallioColor(_ value: UInt32) -> Rgba {
    Rgba(
        r: UInt8(truncatingIfNeeded: value >> 24),
        g: UInt8(truncatingIfNeeded: value >> 16),
        b: UInt8(truncatingIfNeeded: value >> 8),
        a: UInt8(truncatingIfNeeded: value)
    )
}

/// The model background and `<background>` node for a manifest background.
func kallioBackground(_ stored: KBackground, assets: [String: KAsset]) -> (model: Background, node: XmlElement) {
    let assetName = stored.asset.flatMap { assets[$0]?.name }
    let attrs: [(String, String)]
    let model: Background
    switch stored.type {
    case "pdf":
        let filename = stored.asset != nil
            ? assetName ?? "background.pdf"
            : stored.missing ?? "background.pdf"
        model = .pdf(pageIndex: stored.page, filename: filename, domain: "absolute")
        attrs = [
            ("type", "pdf"), ("domain", "absolute"), ("filename", filename),
            ("pageno", String(stored.page &+ 1)),
        ]
    case "image":
        let filename = stored.missing ?? assetName ?? ""
        model = .pixmap(filename: filename, domain: "absolute")
        attrs = [("type", "pixmap"), ("domain", "absolute"), ("filename", filename)]
    default:
        let paper = stored.type == "paper"
        let color = paper ? kallioColor(stored.color) : white
        let style = paper ? stored.style : "plain"
        let config = paper ? stored.config : ""
        model = .solid(color: color, style: style, config: config)
        var list = [("type", "solid"), ("color", formatXoppColor(color, alpha: Int(color.a))), ("style", style)]
        if !config.isEmpty { list.append(("config", config)) }
        attrs = list
    }
    let node = XmlElement(name: "background", attrs: attrs.map { XmlAttr(name: $0.0, value: $0.1) })
    return (model, node)
}
