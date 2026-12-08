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
    /// CDATA is raw file text. Entity decoding is skipped.
    private var cdata = false
    /// CDATA, or a range that contains `&` or `>`. The writer re-escapes these
    /// and memcpys every other range.
    var needsEscape = false

    public init(_ text: String) {
        self.owned = text
    }

    init(source: Data, start: Int, end: Int, cdata: Bool, needsEscape: Bool) {
        self.source = source
        self.start = start
        self.end = end
        self.cdata = cdata
        self.needsEscape = needsEscape
    }

    /// Decoded characters. A source range is not cached: the getter does not
    /// mutate, so a background reader and a main-thread save can share the node.
    /// Only the main thread may set `text`.
    public var text: String {
        get { copiedCharacters() }
        set {
            owned = newValue
            source = nil
            cdata = false
            needsEscape = false
        }
    }

    /// The same characters as `text`, spelled as a function so a signature walk
    /// cannot be mistaken for a store back onto a source range.
    func copiedCharacters() -> String {
        if let owned { return owned }
        return materialized()
    }

    /// True while the characters still live only in the source buffer.
    var holdsSourceRange: Bool { owned == nil && source != nil }

    var sourceByteCount: Int { holdsSourceRange ? end - start : 0 }

    /// The file bytes of a source range. Nil once the node owns a `String`.
    /// Does not decode, copy, or store anything back onto this node.
    func withSourceBytes<R>(_ body: (UnsafeBufferPointer<UInt8>) throws -> R) rethrows -> R? {
        guard owned == nil, let source else { return nil }
        return try source.withUnsafeBytes { raw -> R? in
            let bytes = raw.bindMemory(to: UInt8.self)
            guard let base = bytes.baseAddress, start >= 0, end <= bytes.count, start <= end else {
                return nil
            }
            return try body(UnsafeBufferPointer(start: base + start, count: end - start))
        }
    }

    /// A second node that shares the source buffer. Does not decode the bytes.
    func clone() -> XmlText {
        if let owned { return XmlText(owned) }
        if let source {
            return XmlText(source: source, start: start, end: end, cdata: cdata, needsEscape: needsEscape)
        }
        return XmlText("")
    }

    /// `escapeText`. A clean source range is copied. Nothing is stored back onto this node.
    func appendSerialized(into data: inout Data) {
        if let owned {
            appendEscapedText(owned, into: &data)
            return
        }
        guard let source else { return }
        if !needsEscape {
            let copied: Bool = source.withUnsafeBytes { raw in
                let bytes = raw.bindMemory(to: UInt8.self)
                guard let base = bytes.baseAddress, start >= 0, end <= bytes.count, start <= end else {
                    return false
                }
                data.append(base + start, count: end - start)
                return true
            }
            if copied { return }
        }
        appendEscapedText(materialized(), into: &data)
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
        return decodeXmlEntities(raw)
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
    private var storedAttrs: [XmlAttr]
    private var storedChildren: [XmlNode]
    /// Set only on a deferred element that nothing has read or written yet. Main thread only.
    private var pending: (() -> (attrs: [XmlAttr], children: [XmlNode]))?

    // `_modify` keeps `attrs.append` and `children.insert` in place instead of copying the array.
    public var attrs: [XmlAttr] {
        get {
            fillIfNeeded()
            return storedAttrs
        }
        set {
            fillIfNeeded()
            storedAttrs = newValue
        }
        _modify {
            fillIfNeeded()
            yield &storedAttrs
        }
    }

    public var children: [XmlNode] {
        get {
            fillIfNeeded()
            return storedChildren
        }
        set {
            fillIfNeeded()
            storedChildren = newValue
        }
        _modify {
            fillIfNeeded()
            yield &storedChildren
        }
    }

    public init(name: String, attrs: [XmlAttr] = [], children: [XmlNode] = []) {
        self.name = name
        self.storedAttrs = attrs
        self.storedChildren = children
    }

    /// An element whose attributes and children are produced by `fill` on first access to `attrs`
    /// or `children` (read or write). `fill` runs at most once, then is released.
    public init(name: String, deferred fill: @escaping () -> (attrs: [XmlAttr], children: [XmlNode])) {
        self.name = name
        self.storedAttrs = []
        self.storedChildren = []
        self.pending = fill
    }

    public var isFilled: Bool { pending == nil }

    private func fillIfNeeded() {
        guard let fill = pending else { return }
        // Cleared first, so a fill that reads its own element cannot run twice.
        pending = nil
        let result = fill()
        storedAttrs = result.attrs
        storedChildren = result.children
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

public func cloneNode(_ node: XmlNode) -> XmlNode {
    switch node {
    case .text(let text):
        return .text(text.clone())
    case .comment(let comment):
        return .comment(XmlComment(comment.text))
    case .element(let element):
        return .element(cloneElement(element))
    }
}

public func cloneElement(_ element: XmlElement) -> XmlElement {
    XmlElement(
        name: element.name,
        attrs: element.attrs,
        children: element.children.map(cloneNode)
    )
}
