import Foundation

/// XML tree that keeps attribute order, text, and unknown elements.
/// Types only: the parser and serializer are later milestones.
/// Elements are classes because edits splice `children` in place.

public struct XmlAttr: Hashable, Sendable {
    public var name: String
    public var value: String

    public init(name: String, value: String) {
        self.name = name
        self.value = value
    }
}

public final class XmlText {
    public var text: String

    public init(_ text: String) {
        self.text = text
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
