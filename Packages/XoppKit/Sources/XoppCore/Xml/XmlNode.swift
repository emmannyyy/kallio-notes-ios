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
