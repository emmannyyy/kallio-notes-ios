import Foundation

/// Dash patterns from a `style` attribute. Port of `format/model.ts` `parseLineStyle`.
public func parseLineStyle(_ style: String?) -> [Double] {
    guard let style, style != "plain", style != "none" else { return [] }
    switch style {
    case "dash": return [6, 3]
    case "dashdot": return [6, 3, 0.5, 3]
    case "dot": return [0.5, 3]
    default:
        if style.hasPrefix("cust:") {
            return scanDoubles(String(style.dropFirst(5)))
        }
        return []
    }
}

/// Read a `.xopp` (gzip or plain XML) into the model. Image bytes stay in the tree.
public func readXopp(_ data: Data) throws -> XoppDocument {
    let xml = try decodeXopp(data)
    guard xmlStartsWithTag(xml) else {
        throw XoppFormatError("not a Xournal++ file")
    }
    let document = try parseXml(xml)
    return try model(from: document)
}

/// True when the first non-space byte is `<` (a BOM is skipped). PDF, zip and
/// empty files are not notebooks.
func xmlStartsWithTag(_ data: Data) -> Bool {
    data.withUnsafeBytes { raw in
        let bytes = raw.bindMemory(to: UInt8.self)
        var index = 0
        if bytes.count >= 3, bytes[0] == 0xEF, bytes[1] == 0xBB, bytes[2] == 0xBF {
            index = 3
        }
        while index < bytes.count, bytes[index] <= 32 { index += 1 }
        return index < bytes.count && bytes[index] == UInt8(ascii: "<")
    }
}

/// Port of `modelFromRoot`. The document's tree is the one the pages point at.
public func model(from document: XmlDocument) throws -> XoppDocument {
    let root = document.root
    let title: String
    if let titleElement = childElements(root, name: "title").first {
        title = try textContent(titleElement)
    } else {
        title = ""
    }
    let pages = try childElements(root, name: "page").map { try parsePage($0) }
    return XoppDocument(
        creator: root.value(forAttribute: "creator") ?? "",
        fileversion: parseIntLoose(root.value(forAttribute: "fileversion") ?? "4", fallback: 4),
        title: title,
        pages: pages,
        xml: document
    )
}

public func parsePage(_ el: XmlElement) throws -> Page {
    let width = parseDoubleLoose(el.value(forAttribute: "width") ?? "595", fallback: 595)
    let height = parseDoubleLoose(el.value(forAttribute: "height") ?? "842", fallback: 842)
    let background = parseBackground(childElements(el, name: "background").first)
    var layers: [Layer] = []
    for child in el.children {
        guard let element = child.element, element.name == "layer" else { continue }
        var elements: [Element] = []
        for node in element.children {
            guard let item = node.element else { continue }
            if item.name == "timestamp" { continue }
            elements.append(try parseElement(item))
        }
        layers.append(Layer(name: element.value(forAttribute: "name"), elements: elements, node: element, visible: true))
    }
    return Page(width: width, height: height, background: background, layers: layers, node: el)
}

public func parseElement(_ el: XmlElement) throws -> Element {
    switch el.name {
    case "stroke":
        return .stroke(try parseStroke(el))
    case "text":
        return .text(try parseTextLike(el, kind: .text))
    case "link":
        return .text(try parseTextLike(el, kind: .link))
    case "image":
        return .image(parseImageLike(el, kind: .image))
    case "teximage":
        return .image(parseImageLike(el, kind: .teximage))
    default:
        return .unknown(name: el.name, node: el)
    }
}

public func parseStroke(_ el: XmlElement) throws -> Stroke {
    let widthNums = scanDoubles(el.value(forAttribute: "width") ?? "1")
    let width = widthNums.first ?? 1
    let pressures: [Double]
    if let pressureAttr = el.value(forAttribute: "pressures") {
        pressures = scanDoubles(pressureAttr)
    } else {
        pressures = Array(widthNums.dropFirst())
    }
    let coords = try coordinates(of: el)
    var points: [StrokePoint] = []
    points.reserveCapacity(coords.count / 2)
    var index = 0
    while index + 1 < coords.count {
        let z = points.count < pressures.count ? pressures[points.count] : noPressure
        points.append(StrokePoint(x: coords[index], y: coords[index + 1], z: z))
        index += 2
    }
    if !pressures.isEmpty, pressures.count + 1 < points.count {
        points.removeSubrange((pressures.count + 1)..<points.count)
    }
    if !points.isEmpty, pressures.count >= points.count {
        points[points.count - 1].z = noPressure
    }
    let fill: Int
    if let fillRaw = el.value(forAttribute: "fill") {
        fill = parseIntLoose(fillRaw, fallback: -1)
    } else {
        fill = -1
    }
    return Stroke(
        tool: el.value(forAttribute: "tool") ?? "pen",
        color: parseColor(el.value(forAttribute: "color"), fallback: black),
        width: width,
        points: points,
        fill: fill,
        cap: parseCap(el.value(forAttribute: "capStyle")),
        dashes: parseLineStyle(el.value(forAttribute: "style")),
        fn: el.value(forAttribute: "fn"),
        ts: el.value(forAttribute: "ts"),
        kshape: el.value(forAttribute: "kshape")
    )
}

private func parseTextLike(_ el: XmlElement, kind: TextKind) throws -> TextBox {
    let matrix = parseMatrixAttr(el.value(forAttribute: "matrix"))
        ?? .translation(
            x: parseDoubleLoose(el.value(forAttribute: "x") ?? "0", fallback: 0),
            y: parseDoubleLoose(el.value(forAttribute: "y") ?? "0", fallback: 0)
        )
    let wrap: Double?
    if let wrapRaw = el.value(forAttribute: "wrap") {
        wrap = parseDoubleLoose(wrapRaw, fallback: 0)
    } else {
        wrap = nil
    }
    return TextBox(
        kind: kind,
        font: el.value(forAttribute: "font") ?? "Sans",
        size: parseDoubleLoose(el.value(forAttribute: "size") ?? "12", fallback: 12),
        color: parseColor(el.value(forAttribute: "color"), fallback: black),
        matrix: matrix,
        text: try textContent(el),
        wrap: wrap,
        align: parseAlign(el.value(forAttribute: "align")),
        justify: el.value(forAttribute: "justify") == "true",
        url: el.value(forAttribute: "url"),
        fn: el.value(forAttribute: "fn"),
        ts: el.value(forAttribute: "ts")
    )
}

private func parseImageLike(_ el: XmlElement, kind: ImageKind) -> ImageBox {
    let matrix = parseMatrixAttr(el.value(forAttribute: "matrix"))
    var legacy: LegacyFrame?
    if matrix == nil {
        let natural = parseNaturalSize(el.value(forAttribute: "natural_size"))
        legacy = LegacyFrame(
            left: parseDoubleLoose(el.value(forAttribute: "left") ?? "0", fallback: 0),
            top: parseDoubleLoose(el.value(forAttribute: "top") ?? "0", fallback: 0),
            right: parseDoubleLoose(el.value(forAttribute: "right") ?? "0", fallback: 0),
            bottom: parseDoubleLoose(el.value(forAttribute: "bottom") ?? "0", fallback: 0),
            naturalWidth: natural?.w,
            naturalHeight: natural?.h
        )
    }
    var texts: [XmlText] = []
    var attachment: String?
    for child in el.children {
        switch child {
        case .text(let text):
            texts.append(text)
        case .element(let element) where element.name == "attachment" && attachment == nil:
            attachment = element.value(forAttribute: "path")
        default:
            break
        }
    }
    return ImageBox(
        kind: kind,
        matrix: matrix,
        legacy: legacy,
        payload: PayloadRef(textNodes: texts),
        latex: el.value(forAttribute: "text"),
        attachment: attachment
    )
}

private func parseBackground(_ el: XmlElement?) -> Background {
    guard let el else {
        return .solid(color: white, style: "plain", config: "")
    }
    let type = el.value(forAttribute: "type") ?? "solid"
    if type == "pdf" {
        let page = parseIntLoose(el.value(forAttribute: "pageno") ?? "1", fallback: 1)
        return .pdf(
            pageIndex: max(0, page - 1),
            filename: el.value(forAttribute: "filename"),
            domain: el.value(forAttribute: "domain")
        )
    }
    if type == "pixmap" {
        return .pixmap(
            filename: el.value(forAttribute: "filename"),
            domain: el.value(forAttribute: "domain")
        )
    }
    return .solid(
        color: parseColor(el.value(forAttribute: "color"), fallback: white),
        style: el.value(forAttribute: "style") ?? "plain",
        config: el.value(forAttribute: "config") ?? ""
    )
}

private func coordinates(of el: XmlElement) throws -> [Double] {
    var texts: [XmlText] = []
    for child in el.children {
        switch child {
        case .text(let text):
            texts.append(text)
        case .element:
            return scanDoubles(try textContent(el))
        case .comment:
            break
        }
    }
    if texts.count == 1, let raw = texts[0].scanDoublesFromSource() {
        return raw
    }
    if texts.isEmpty { return [] }
    return scanDoubles(try textContent(el))
}

func textContent(_ el: XmlElement) throws -> String {
    var parts: [String] = []
    func walk(_ node: XmlElement, _ depth: Int) throws {
        if depth > 200 {
            throw XoppFormatError("XML nesting is too deep")
        }
        for child in node.children {
            switch child {
            case .text(let text):
                parts.append(text.text)
            case .element(let nested):
                try walk(nested, depth + 1)
            case .comment:
                break
            }
        }
    }
    try walk(el, 1)
    if parts.count == 1 { return parts[0] }
    return parts.joined()
}

func childElements(_ el: XmlElement, name: String? = nil) -> [XmlElement] {
    var out: [XmlElement] = []
    for child in el.children {
        guard let element = child.element else { continue }
        if let name, element.name != name { continue }
        out.append(element)
    }
    return out
}

private func parseMatrixAttr(_ raw: String?) -> Matrix? {
    guard let raw else { return nil }
    let n = scanDoubles(raw)
    guard n.count >= 6 else { return nil }
    return Matrix(xx: n[0], yx: n[1], xy: n[2], yy: n[3], x: n[4], y: n[5])
}

private func parseNaturalSize(_ raw: String?) -> (w: Double, h: Double)? {
    guard let raw else { return nil }
    let n = scanDoubles(raw)
    guard n.count >= 2 else { return nil }
    return (n[0], n[1])
}

private func parseCap(_ raw: String?) -> CapStyle {
    switch raw {
    case "butt": return .butt
    case "square": return .square
    case "round": return .round
    default: return .round
    }
}

private func parseAlign(_ raw: String?) -> Align {
    switch raw {
    case "center": return .center
    case "right": return .right
    case "left": return .left
    default: return .left
    }
}
