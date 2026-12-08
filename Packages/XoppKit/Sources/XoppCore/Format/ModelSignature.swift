import Foundation

/// JSON-shaped projection of a document. Port of `format/model.ts` `modelSignature`.
/// The root tree uses pair attributes and `{comment: …}`. An unknown element's node
/// uses `{name, value}` attributes and `{c: …}`, matching the two functions in that file.
public enum JSONValue: Equatable {
    case null
    case bool(Bool)
    case number(Double)
    case string(String)
    case array([JSONValue])
    case object([String: JSONValue])

    public init(json any: Any) {
        if any is NSNull {
            self = .null
            return
        }
        if let text = any as? String {
            self = .string(text)
            return
        }
        if let number = any as? NSNumber {
            if CFGetTypeID(number) == CFBooleanGetTypeID() {
                self = .bool(number.boolValue)
            } else {
                self = .number(number.doubleValue)
            }
            return
        }
        if let list = any as? [Any] {
            self = .array(list.map(JSONValue.init(json:)))
            return
        }
        if let fields = any as? [String: Any] {
            self = .object(fields.mapValues(JSONValue.init(json:)))
            return
        }
        self = .null
    }
}

public func modelSignature(_ document: XoppDocument) -> JSONValue {
    .object([
        "creator": .string(document.creator),
        "fileversion": .number(Double(document.fileversion)),
        "title": .string(document.title),
        "root": signatureRoot(.element(document.xml.root)),
        "pages": .array(document.pages.map(signaturePage)),
    ])
}

private func signaturePage(_ page: Page) -> JSONValue {
    .object([
        "width": .number(page.width),
        "height": .number(page.height),
        "background": signatureBackground(page.background),
        "layers": .array(page.layers.map { layer in
            .object([
                "name": layer.name.map(JSONValue.string) ?? .null,
                "elements": .array(layer.elements.map(signatureElement)),
            ])
        }),
    ])
}

private func signatureBackground(_ background: Background) -> JSONValue {
    switch background {
    case .solid(let color, let style, let config):
        return .object([
            "type": .string("solid"),
            "color": signatureColor(color),
            "style": .string(style),
            "config": .string(config),
        ])
    case .pdf(let pageIndex, let filename, let domain):
        var fields: [String: JSONValue] = [
            "type": .string("pdf"),
            "pageIndex": .number(Double(pageIndex)),
        ]
        if let filename { fields["filename"] = .string(filename) }
        if let domain { fields["domain"] = .string(domain) }
        return .object(fields)
    case .pixmap(let filename, let domain):
        var fields: [String: JSONValue] = ["type": .string("pixmap")]
        if let filename { fields["filename"] = .string(filename) }
        if let domain { fields["domain"] = .string(domain) }
        return .object(fields)
    }
}

private func signatureElement(_ element: Element) -> JSONValue {
    switch element {
    case .stroke(let stroke):
        return .object([
            "kind": .string("stroke"),
            "tool": .string(stroke.tool),
            "color": signatureColor(stroke.color),
            "width": .number(stroke.width),
            "fill": .number(Double(stroke.fill)),
            "cap": .string(stroke.cap.rawValue),
            "dashes": .array(stroke.dashes.map { .number($0) }),
            "fn": stroke.fn.map(JSONValue.string) ?? .null,
            "ts": stroke.ts.map(JSONValue.string) ?? .null,
            "points": .array(stroke.points.map { .array([.number($0.x), .number($0.y), .number($0.z)]) }),
        ])
    case .text(let box):
        return .object([
            "kind": .string(box.kind.rawValue),
            "font": .string(box.font),
            "size": .number(box.size),
            "color": signatureColor(box.color),
            "matrix": signatureMatrix(box.matrix),
            "text": .string(box.text),
            "wrap": box.wrap.map(JSONValue.number) ?? .null,
            "align": .string(box.align.rawValue),
            "justify": .bool(box.justify),
            "url": box.url.map(JSONValue.string) ?? .null,
            "fn": box.fn.map(JSONValue.string) ?? .null,
            "ts": box.ts.map(JSONValue.string) ?? .null,
        ])
    case .image(let box):
        return .object([
            "kind": .string(box.kind.rawValue),
            "matrix": box.matrix.map(signatureMatrix) ?? .null,
            "legacy": box.legacy.map(signatureLegacy) ?? .null,
            "payload": .string(payloadCharacters(box.payload)),
            "latex": box.latex.map(JSONValue.string) ?? .null,
            "attachment": box.attachment.map(JSONValue.string) ?? .null,
        ])
    case .unknown(let name, let node):
        return .object([
            "kind": .string("unknown"),
            "name": .string(name),
            "node": signatureUnknown(.element(node)),
        ])
    }
}

private func signatureColor(_ color: Rgba) -> JSONValue {
    .object([
        "r": .number(Double(color.r)),
        "g": .number(Double(color.g)),
        "b": .number(Double(color.b)),
        "a": .number(Double(color.a)),
    ])
}

private func signatureMatrix(_ matrix: Matrix) -> JSONValue {
    .object([
        "xx": .number(matrix.xx),
        "yx": .number(matrix.yx),
        "xy": .number(matrix.xy),
        "yy": .number(matrix.yy),
        "x": .number(matrix.x),
        "y": .number(matrix.y),
    ])
}

private func signatureLegacy(_ frame: LegacyFrame) -> JSONValue {
    var fields: [String: JSONValue] = [
        "left": .number(frame.left),
        "top": .number(frame.top),
        "right": .number(frame.right),
        "bottom": .number(frame.bottom),
    ]
    if let width = frame.naturalWidth, let height = frame.naturalHeight {
        fields["natural"] = .object(["w": .number(width), "h": .number(height)])
    }
    return .object(fields)
}

/// Joined payload characters. Reads source bytes into the returned string and does not
/// write them back onto a range node.
private func payloadCharacters(_ payload: PayloadRef) -> String {
    if payload.isProvided { return payload.text }
    if payload.textNodes.isEmpty { return "" }
    if payload.textNodes.count == 1 { return payload.textNodes[0].copiedCharacters() }
    return payload.textNodes.map { $0.copiedCharacters() }.joined()
}

private func signatureRoot(_ node: XmlNode) -> JSONValue {
    switch node {
    case .text(let text):
        return .string(text.copiedCharacters())
    case .comment(let comment):
        return .object(["comment": .string(comment.text)])
    case .element(let element):
        return .object([
            "name": .string(element.name),
            "attrs": .array(element.attrs.map { .array([.string($0.name), .string($0.value)]) }),
            "children": .array(element.children.map(signatureRoot)),
        ])
    }
}

private func signatureUnknown(_ node: XmlNode) -> JSONValue {
    switch node {
    case .text(let text):
        return .string(text.copiedCharacters())
    case .comment(let comment):
        return .object(["c": .string(comment.text)])
    case .element(let element):
        return .object([
            "name": .string(element.name),
            "attrs": .array(element.attrs.map {
                .object(["name": .string($0.name), "value": .string($0.value)])
            }),
            "children": .array(element.children.map(signatureUnknown)),
        ])
    }
}
