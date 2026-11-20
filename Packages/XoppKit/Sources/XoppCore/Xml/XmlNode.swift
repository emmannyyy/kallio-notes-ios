import Foundation

/// XML tree that keeps attribute order, text, comments, and unknown elements.
/// Elements are classes because edits splice `children` in place.
/// Text parsed from a file keeps a byte range in the source buffer until something
/// reads it, so a base64 image is not copied at parse time.

public struct XmlAttr: Hashable, Sendable {
    public var name: String
    public var value: String

    public init(name: String, value: String) {
        self.name = name
        self.value = value
    }
}

public final class XmlText {
    private var owned: String?
    private var source: Data?
    private var start = 0
    private var end = 0
    /// CDATA is stored raw. Other ranges have no `&`, so UTF-8 is the decoded text.
    private var cdata = false

    public init(_ text: String) {
        self.owned = text
    }

    init(source: Data, start: Int, end: Int, cdata: Bool) {
        self.source = source
        self.start = start
        self.end = end
        self.cdata = cdata
    }

    public var text: String {
        get {
            if let owned { return owned }
            let value = materialized()
            owned = value
            source = nil
            return value
        }
        set {
            owned = newValue
            source = nil
        }
    }

    /// True while the characters still live only in the source buffer.
    var holdsSourceRange: Bool { owned == nil && source != nil }

    var sourceByteCount: Int { holdsSourceRange ? end - start : 0 }

    /// A second node that shares the source buffer. Does not decode the bytes.
    func clone() -> XmlText {
        if let owned { return XmlText(owned) }
        if let source { return XmlText(source: source, start: start, end: end, cdata: cdata) }
        return XmlText("")
    }

    /// `escapeText`. A plain source range is copied; nothing is stored back onto this node.
    func appendSerialized(into data: inout Data) {
        if let owned {
            appendEscapedText(owned, into: &data)
            return
        }
        guard let source else { return }
        let copied: Bool = source.withUnsafeBytes { raw in
            let bytes = raw.bindMemory(to: UInt8.self)
            guard let base = bytes.baseAddress, start >= 0, end <= bytes.count, start <= end else { return false }
            if cdata { return false }
            for index in start..<end {
                let byte = bytes[index]
                if byte == UInt8(ascii: "&") || byte == UInt8(ascii: "<") || byte == UInt8(ascii: ">") {
                    return false
                }
            }
            data.append(base + start, count: end - start)
            return true
        }
        if !copied {
            appendEscapedText(materialized(), into: &data)
        }
    }

    /// Numbers from a not-yet-copied range. Nil once the text has been decoded into a `String`.
    func scanDoublesFromSource() -> [Double]? {
        guard owned == nil, let source else { return nil }
        return source.withUnsafeBytes { raw in
            let bytes = raw.bindMemory(to: UInt8.self)
            return scanDoubles(in: bytes, start: start, end: end)
        }
    }

    private func materialized() -> String {
        guard let source else { return "" }
        let raw = source.withUnsafeBytes { buffer -> String in
            let bytes = buffer.bindMemory(to: UInt8.self)
            guard start >= 0, end <= bytes.count, start <= end else { return "" }
            return String(decoding: bytes[start..<end], as: UTF8.self)
        }
        if cdata || !raw.contains("&") { return raw }
        return (try? decodeXmlEntities(raw)) ?? raw
    }
}

public final class XmlComment {
    public var text: String

    public init(_ text: String) {
        self.text = text
    }
}

public final class XmlElement {
    public let name: String
    public var attrs: [XmlAttr]
    public var children: [XmlNode]

    public init(name: String, attrs: [XmlAttr] = [], children: [XmlNode] = []) {
        self.name = name
        self.attrs = attrs
        self.children = children
    }

    public func value(forAttribute name: String) -> String? {
        attrs.first { $0.name == name }?.value
    }
}

public enum XmlNode {
    case element(XmlElement)
    case text(XmlText)
    case comment(XmlComment)

    public var element: XmlElement? {
        if case .element(let element) = self { return element }
        return nil
    }
}

public final class XmlDocument {
    public var declaration: String?
    public var root: XmlElement

    public init(declaration: String?, root: XmlElement) {
        self.declaration = declaration
        self.root = root
    }
}

func isContentNode(_ node: XmlNode) -> Bool {
    guard let element = node.element else { return false }
    return element.name != "timestamp"
}

func cloneNode(_ node: XmlNode) -> XmlNode {
    switch node {
    case .text(let text):
        return .text(text.clone())
    case .comment(let comment):
        return .comment(XmlComment(comment.text))
    case .element(let element):
        return .element(cloneElement(element))
    }
}

func cloneElement(_ element: XmlElement) -> XmlElement {
    XmlElement(
        name: element.name,
        attrs: element.attrs,
        children: element.children.map(cloneNode)
    )
}
